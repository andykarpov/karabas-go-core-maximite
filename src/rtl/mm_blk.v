`timescale 1ns / 1ps
`default_nettype none
/*
 mm_blk.v

 The storage and the clock of the Maximite port (docs/PLAN.md Ф3), on the file mounter (kg_l2_img) and the
 clock registers (kg_l2_rtc) of kg_mcu2:
 - slot 0: the SD card of the Maximite (drive B:), an image file of a FAT volume chosen in the OSD;
 - slot 1: drive A: (the internal flash of the Maximite), the backup RAM file of the core
   (<core dir>/saves/drivea.sav, made by the firmware on BK_MOUNT, flushed before another core);
 - the clock: the DS1307 registers of the firmware (core.json rtc_mode 1), read and written by the CPU.
 The CPU moves the sectors (src/mx/kg_blk.c): a sector buffer of 512 bytes (a block RAM, words for the CPU,
 bytes for kg_l2_img), one request at a time.

 Registers (MMIO word offsets of mm_soc, src/fw/mmio.h):
   60 W  LBA
   64 W  CMD: bit 0 read, bit 1 write, bits 6..4 the slot (the sector: the buffer); taken when not busy
   68 R  STAT: bit 0 busy (CMD until its end), bit 1 the last request failed, bit 2 a flush asked by the mcu
         (IMG_FLUSH of slot 1: answer with FLUSHED)
   6c R  SIZE0: the sectors of the image in slot 0 (0 = none)       70 R  SIZE1: of slot 1
   74 R  MOUNTS: bits 7..0 / 15..8 a count of the mounts of slot 0 / 1, bit 16 / 17 slot 0 / 1 write protected
   78 W  BK: ask the mcu for the backup RAM file in slot 1, bits 23..0 its size in sectors
   7c W  FLUSHED: the answer to the flush, bits 7..0 (1 done, 2 a write failed)
   80 W  RTC_A: the clock register          84 R/W RTC: its value (a write goes to the mcu)
 Buffer: MMIO byte offsets 0x800..0x9ff (word i = bytes 4i..4i+3, little endian); a read takes one clock more
 (buf_q a clock after buf_a).
*/
module mm_blk (
	input wire clk,

	// the registers (mm_soc: one clock per access)
	input wire reg_wr,
	input wire [7:0] reg_off,
	input wire [31:0] reg_wd,
	output reg [31:0] reg_rd,          // combinational from reg_off

	// the sector buffer, CPU side
	input wire buf_en,
	input wire [3:0] buf_we,
	input wire [6:0] buf_a,
	input wire [31:0] buf_wd,
	output wire [31:0] buf_q,

	// kg_mcu2 IMG
	input wire [7:0] sdc_img_mounted,
	input wire [63:0] sdc_img_size,
	input wire [7:0] img_wp,
	output reg [7:0] sdc_rd = 8'd0,
	output reg [7:0] sdc_wr = 8'd0,
	output reg [31:0] sdc_sector = 32'd0,
	input wire sdc_busy,
	input wire sdc_done,
	input wire sdc_error,
	input wire sdc_byte_in_strobe,
	input wire [8:0] sdc_byte_addr,
	input wire [7:0] sdc_byte_in_data,
	output wire [7:0] sdc_byte_out_data,  // 2 clocks after sdc_byte_addr (IMG_OUT_LATENCY 2)
	input wire [7:0] img_flush,
	output reg bk_mount = 1'b0,
	output reg [31:0] bk_size = 32'd0,
	output reg bk_flushed = 1'b0,
	output reg [7:0] bk_result = 8'd0,

	// kg_mcu2 RTC
	output reg [7:0] rtc_a = 8'd0,
	output reg [7:0] rtc_di = 8'd0,
	output reg rtc_cs = 1'b0,
	input wire [7:0] rtc_do
);

reg busy = 1'b0, err = 1'b0, taken = 1'b0, flush_req = 1'b0;
reg [31:0] size0 = 32'd0, size1 = 32'd0;
reg [7:0] cnt0 = 8'd0, cnt1 = 8'd0;

always @(posedge clk) begin
	bk_mount <= 1'b0;
	bk_flushed <= 1'b0;
	rtc_cs <= 1'b0;
	if (sdc_img_mounted[0]) begin size0 <= sdc_img_size[40:9]; cnt0 <= cnt0 + 8'd1; end
	if (sdc_img_mounted[1]) begin size1 <= sdc_img_size[40:9]; cnt1 <= cnt1 + 8'd1; end
	if (img_flush[1]) flush_req <= 1'b1;
	// a request: rd / wr held until kg_l2_img takes it (busy up), the end with done
	if (busy && sdc_busy && !taken) begin taken <= 1'b1; sdc_rd <= 8'd0; sdc_wr <= 8'd0; end
	if (busy && taken && sdc_done) begin busy <= 1'b0; err <= sdc_error; end
	if (reg_wr) case (reg_off)
		8'h60: sdc_sector <= reg_wd;
		8'h64: if (!busy && reg_wd[1:0] != 2'b00) begin
			busy <= 1'b1;
			taken <= 1'b0;
			sdc_rd <= reg_wd[0] ? 8'd1 << reg_wd[6:4] : 8'd0;
			sdc_wr <= reg_wd[0] ? 8'd0 : 8'd1 << reg_wd[6:4];
		end
		8'h78: begin bk_mount <= 1'b1; bk_size <= { 8'd0, reg_wd[23:0] }; end
		8'h7c: begin bk_flushed <= 1'b1; bk_result <= reg_wd[7:0]; flush_req <= 1'b0; end
		8'h80: rtc_a <= reg_wd[7:0];
		8'h84: begin rtc_di <= reg_wd[7:0]; rtc_cs <= 1'b1; end
		default: ;
	endcase
end

always @(*) begin
	case (reg_off)
		8'h68: reg_rd = { 29'd0, flush_req, err, busy };
		8'h6c: reg_rd = size0;
		8'h70: reg_rd = size1;
		8'h74: reg_rd = { 14'd0, img_wp[1:0], cnt1, cnt0 };
		8'h84: reg_rd = { 24'd0, rtc_do };
		default: reg_rd = 32'd0;
	endcase
end

// the sector buffer: port a the CPU (words), port b kg_l2_img (a byte lane of a word)
wire [31:0] q_b;
reg [1:0] lane = 2'd0;
always @(posedge clk) lane <= sdc_byte_addr[1:0];
kg_tdpram #(.DW(32), .AW(7), .WE_W(4)) sbuf (
	.clka(clk), .ena(buf_en), .wea(buf_we), .addra(buf_a), .dina(buf_wd), .douta(buf_q),
	.clkb(clk), .enb(1'b1), .web(sdc_byte_in_strobe ? 4'b0001 << sdc_byte_addr[1:0] : 4'b0000),
	.addrb(sdc_byte_addr[8:2]), .dinb({4{sdc_byte_in_data}}), .doutb(q_b));
// doutb a clock after the address, the lane of that address: 2 clocks from sdc_byte_addr to the byte
assign sdc_byte_out_data = lane == 2'd0 ? q_b[7:0] : lane == 2'd1 ? q_b[15:8] : lane == 2'd2 ? q_b[23:16] : q_b[31:24];

endmodule
