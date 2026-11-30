`timescale 1ns / 1ps
`default_nettype none
/*
 mist_blk.v

 The drives of the Maximite (mm_blk.v: the sdc_* side of kg_l2_img) on the SD images of the MiST (user_io.v of
 mist-modules: sd_lba / sd_rd / sd_wr / sd_ack / sd_buff_addr / sd_dout / sd_din, img_mounted / img_size),
 docs/PLAN.md Ф6:
 - slot 0: drive B: (the SD card of the Maximite), slot 1: drive A: (the internal flash);
 - a request of mm_blk (sdc_rd / sdc_wr, one slot bit) is taken at once (sdc_busy) and held to the IO
   controller (sd_rd / sd_wr) until it starts the transfer (sd_ack up); its end (sd_ack down) is sdc_done.
   The IO controller has no error answer: sdc_error stays 0 (the firmware asks only for mounted slots);
 - the bytes: sd_dout_strobe / sd_buff_addr / sd_dout into the sector buffer (a read), sd_din = the byte at
   sd_buff_addr two clocks later (a write: user_io takes it a SPI byte later);
 - mounts: img_mounted / img_size as they come; bk_mount (the firmware of the Karabas makes the file of drive
   A: on it and mounts it) is answered with a new mount of slot 1 of the size it has now (0: none), as the
   Maximite waits for a mount after it (src/mx/kg_drivea.c); the MiST mounts its images before the CPU starts.
 One clock (clk_sys of the core = clk_sd of user_io).
*/
module mist_blk (
	input wire clk,

	// mm_soc (the kg_l2_img side)
	output reg [7:0] sdc_img_mounted = 8'd0,
	output reg [63:0] sdc_img_size = 64'd0,
	input wire [7:0] sdc_rd,
	input wire [7:0] sdc_wr,
	input wire [31:0] sdc_sector,
	output wire sdc_busy,
	output reg sdc_done = 1'b0,
	output wire sdc_error,
	output wire sdc_byte_in_strobe,
	output wire [8:0] sdc_byte_addr,
	output wire [7:0] sdc_byte_in_data,
	input wire [7:0] sdc_byte_out_data,
	input wire bk_mount,
	output wire active,                   // a transfer is on (the LED)

	// user_io
	output reg [31:0] sd_lba = 32'd0,
	output reg [1:0] sd_rd = 2'b00,
	output reg [1:0] sd_wr = 2'b00,
	input wire sd_ack,
	input wire [8:0] sd_buff_addr,
	input wire [7:0] sd_dout,
	input wire sd_dout_strobe,
	output wire [7:0] sd_din,
	input wire [1:0] img_mounted,
	input wire [63:0] img_size
);

reg busy = 1'b0, acked = 1'b0, ack_d = 1'b0;
reg [63:0] size1 = 64'd0;
assign sdc_busy = busy;
assign sdc_error = 1'b0;
assign sdc_byte_in_strobe = sd_dout_strobe;
assign sdc_byte_addr = sd_buff_addr;
assign sdc_byte_in_data = sd_dout;
assign sd_din = sdc_byte_out_data;
assign active = busy;

always @(posedge clk) begin
	sdc_done <= 1'b0;
	sdc_img_mounted <= 8'd0;
	ack_d <= sd_ack;

	if (!busy && (sdc_rd[1:0] != 2'b00 || sdc_wr[1:0] != 2'b00)) begin
		busy <= 1'b1;
		acked <= 1'b0;
		sd_lba <= sdc_sector;
		sd_rd <= sdc_rd[1:0];
		sd_wr <= sdc_wr[1:0];
	end
	if (busy && sd_ack && !ack_d) begin
		acked <= 1'b1;
		sd_rd <= 2'b00;
		sd_wr <= 2'b00;
	end
	if (busy && acked && !sd_ack && ack_d) begin
		busy <= 1'b0;
		sdc_done <= 1'b1;
	end

	if (img_mounted[0]) begin
		sdc_img_mounted[0] <= 1'b1;
		sdc_img_size <= img_size;
	end
	if (img_mounted[1]) begin
		sdc_img_mounted[1] <= 1'b1;
		sdc_img_size <= img_size;
		size1 <= img_size;
	end else if (bk_mount) begin
		sdc_img_mounted[1] <= 1'b1;
		sdc_img_size <= size1;
	end
end

endmodule
