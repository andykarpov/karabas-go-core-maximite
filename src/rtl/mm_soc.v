`timescale 1ns / 1ps
`default_nettype none
/*
 mm_soc.v

 The Maximite machine without the board glue: VexRiscv (rv32im, 2-way caches, wishbone), the SDRAM
 (mm_sdram), the SRAM (mm_sram, the frame of mm_video), the MMIO registers, the loader. One clock (clk,
 75 MHz). After doom_soc.v (core-doom).

 Memory map of the CPU (docs/PLAN.md Ф1, src/fw/mmio.h; the offsets of the Ф0 bench kept where they mean
 the same):
   0x00000000 SRAM 4 MB (the frame: planes R / G / B from 0, 25920 bytes each)
   0x10000000 SDRAM 32 MB (the program from 0)
   0x80000000 MMIO (uncached: VexRiscv IO range = bit 31), word registers:
     00 W  UART: a byte to the console (USB serial = port 0 of kg_mcu2); wait for STAT bit 0 = 0 first
     08 W  EXIT: the code (kept as dbg_exit, bit 8 set)
     0c R  CYCLES: clocks since reset (low 32)        1c R  MS: milliseconds since reset
     24 R  UART_IN: the next byte from the console, 0xffffffff = none now (pops it)
     28 R  STAT: bit 0 the console output is full, bit 1 console input waiting, bit 2 a keyboard byte waiting
     2c R  KBD: the next PS/2 byte of the keyboard (set 2) in bits 7..0, 0xffffffff = none (pops it)
     30 W  VSCROLL: the first frame line shown (0..431, mm_video)
     34 / 38 / 3c W  VBASE red / green / blue: { bit 31 on, the plane as an SRAM halfword address } (mm_video)
     54 W  VMODE: bit 0 mode 4 (240 x 216)
     58 W  VCLINE: { bit 31 on, the SRAM byte address of the scan line colours }
     40 R  US: microseconds since reset (low 32)
     44 W  TCMP: the timer interrupt (VexRiscv timerInterrupt, level) is on while TEN and US - TCMP >= 0
     48 W  TEN: bit 0
     50 R  SW: the OSD switches (kg_mcu2 SW[31:0])
     60..84    the storage and the clock (mm_blk.v): LBA, CMD, STAT, SIZE0 / 1, MOUNTS, BK, FLUSHED, RTC_A, RTC
     88..9c    the sound (mm_pwm.v): PER, DUTY0 / 1, SMP_PER, PUSH, LEVEL
   0x80000800 the sector buffer of mm_blk (512 bytes; a read takes a clock more)
 Instruction fetch: the SDRAM only (the program). The I and D buses share the SDRAM (D first), the
 owner keeps it to the last ack of its transaction (CTI 010 = more beats).

 Loader (kg_mcu2 LD_*, while the CPU is in reset): kind 0 (the ROMs of the .kg) to the SDRAM from 0, a byte
 per SDRAM write (byte select), ld_ready low while one is pending. The CPU is held in reset while anything
 loads and until the SDRAM is up.

 SRAM_SD = 1 (boards without the SRAM: MiST, docs/PLAN.md Ф6): the SRAM range of the CPU (4 MB at 0) is the
 SDRAM from SRAM_SD_BASE (16 MB, bank 2: the program has 0..16 MB), served through the D owner; the video
 is one more owner of the SDRAM: its rows are read in line fills of 8 words (32 bytes) of the SDRAM, the
 halfwords outside the request dropped; the video and the CPU take turns when both wait. Not while the
 CPU is in reset (the loader alone then: no byte may wait long). The SRAM pins are unused (MA etc. 0 / idle).
*/
module mm_soc #(
	parameter SDRAM_INIT_CLOCKS = 15'd16000,
	parameter MS_DIV = 17'd75000,         // clocks per millisecond
	parameter US_DIV = 7'd75,             // clocks per microsecond
	parameter [31:0] RESET_VECTOR = 32'h10000000,
	parameter SRAM_SD = 0                 // 1: the SRAM range in the SDRAM (no SRAM on the board)
) (
	input wire clk,
	input wire reset,                     // the whole machine (PLL, the Reset item)

	// loader (kg_mcu2)
	input wire [1:0] ld_kind,
	input wire ld_active,
	input wire [31:0] ld_addr,
	input wire [7:0] ld_data,
	input wire ld_wr,
	output wire ld_ready,

	// keyboard (kg_mcu2 PS2_*, set 2) and switches
	input wire [7:0] ps2_code,
	input wire ps2_wr,
	input wire [31:0] sw,

	// console = port 0 of kg_mcu2: bytes in (from the host) and out
	input wire [7:0] con_in_data,
	input wire con_in_wr,
	output wire con_in_ready,
	output reg [7:0] con_out_data = 8'd0,
	output reg con_out_wr = 1'b0,
	input wire con_out_full,

	// video: the SRAM read port, the scroll
	input wire vid_req,
	input wire [20:0] vid_adr,
	input wire [8:0] vid_len,
	output wire vid_we,
	output wire [8:0] vid_wa,
	output wire [15:0] vid_wd,
	output wire vid_busy,
	output reg [8:0] vscroll = 9'd0,
	output reg [21:0] vbase_r = { 1'b1, 21'd0 },      // after a reset: the planes of Ф1 (0, 25920, 51840 bytes)
	output reg [21:0] vbase_g = { 1'b1, 21'd12960 },
	output reg [21:0] vbase_b = { 1'b1, 21'd25920 },
	output reg vmode4 = 1'b0,
	output reg [22:0] vcline = 23'd0,

	// debug
	// storage and clock: kg_mcu2 IMG / RTC (mm_blk.v)
	input wire [7:0] sdc_img_mounted,
	input wire [63:0] sdc_img_size,
	input wire [7:0] img_wp,
	output wire [7:0] sdc_rd,
	output wire [7:0] sdc_wr,
	output wire [31:0] sdc_sector,
	input wire sdc_busy,
	input wire sdc_done,
	input wire sdc_error,
	input wire sdc_byte_in_strobe,
	input wire [8:0] sdc_byte_addr,
	input wire [7:0] sdc_byte_in_data,
	output wire [7:0] sdc_byte_out_data,
	input wire [7:0] img_flush,
	output wire bk_mount,
	output wire [31:0] bk_size,
	output wire bk_flushed,
	output wire [7:0] bk_result,
	output wire [7:0] rtc_a,
	output wire [7:0] rtc_di,
	output wire rtc_cs,
	input wire [7:0] rtc_do,

	// the sound of the Maximite (mm_pwm.v): a new pair with each toggle of pcm_t (48.8 kHz)
	output wire signed [15:0] pcm_l,
	output wire signed [15:0] pcm_r,
	output wire pcm_t,

	output reg [8:0] dbg_exit = 9'd0,
	output wire cpu_run,

	// SDRAM pins (the top makes the tristate)
	output wire [12:0] sdr_a,
	output wire [1:0] sdr_ba,
	input wire [15:0] sdr_dq_i,
	output wire [15:0] sdr_dq_o,
	output wire [15:0] sdr_dq_oe_n,
	output wire [1:0] sdr_dqm,
	output wire sdr_ras_n,
	output wire sdr_cas_n,
	output wire sdr_we_n,

	// SRAM pins
	output wire [20:0] MA,
	input wire [15:0] MD_I,
	output wire [15:0] MD_O,
	output wire [15:0] MD_OE_N,
	output wire [1:0] MWR_N,
	output wire [1:0] MRD_N
);

// ------------------------------------------------------------------ reset / loader

wire sdram_ready;
reg cpu_reset = 1'b1;
assign cpu_run = ~cpu_reset;
always @(posedge clk)
	cpu_reset <= reset | ld_active | ~sdram_ready;

reg ld_pend = 1'b0;
reg [24:0] ld_a = 25'd0;
reg [7:0] ld_d = 8'd0;
assign ld_ready = ~ld_pend;

// ------------------------------------------------------------------ CPU

wire i_cyc, i_stb, d_cyc, d_stb, d_we;
wire [29:0] i_adr, d_adr;
wire [31:0] d_dat_o;
wire [3:0] d_sel;
wire [2:0] i_cti, d_cti;
reg [31:0] i_dat_i, d_dat_i;
reg i_ack, d_ack;
reg timer_irq = 1'b0;

VexRiscv cpu (
	.externalResetVector(RESET_VECTOR),
	.timerInterrupt(timer_irq),
	.softwareInterrupt(1'b0),
	.externalInterruptArray(32'd0),
	.iBusWishbone_CYC(i_cyc),
	.iBusWishbone_STB(i_stb),
	.iBusWishbone_ACK(i_ack),
	.iBusWishbone_WE(),
	.iBusWishbone_ADR(i_adr),
	.iBusWishbone_DAT_MISO(i_dat_i),
	.iBusWishbone_DAT_MOSI(),
	.iBusWishbone_SEL(),
	.iBusWishbone_ERR(1'b0),
	.iBusWishbone_CTI(i_cti),
	.iBusWishbone_BTE(),
	.dBusWishbone_CYC(d_cyc),
	.dBusWishbone_STB(d_stb),
	.dBusWishbone_ACK(d_ack),
	.dBusWishbone_WE(d_we),
	.dBusWishbone_ADR(d_adr),
	.dBusWishbone_DAT_MISO(d_dat_i),
	.dBusWishbone_DAT_MOSI(d_dat_o),
	.dBusWishbone_SEL(d_sel),
	.dBusWishbone_ERR(1'b0),
	.dBusWishbone_CTI(d_cti),
	.dBusWishbone_BTE(),
	.clk(clk),
	.reset(cpu_reset)
);

wire d_req = d_cyc & d_stb;
wire i_req = i_cyc & i_stb;
wire d_io = d_adr[29];                      // 0x80000000
wire d_sd = ~d_io & d_adr[26];              // 0x10000000
wire d_sr = ~d_io & ~d_adr[26];
wire d_sdr = d_sd | (SRAM_SD != 0 && d_sr);     // the D bus asks the SDRAM
// the SDRAM word address of a D access: the program range as it is, the SRAM range at 16 MB
wire [24:2] d_sd_adr = d_sd ? d_adr[22:0] : { 3'b100, d_adr[19:0] };

// ------------------------------------------------------------------ SDRAM and its owner

localparam [2:0] O_NONE = 3'd0, O_D = 3'd1, O_I = 3'd2, O_LD = 3'd3, O_V = 3'd4;
reg [2:0] own = O_NONE;
wire sd_ack;
wire [31:0] sd_dat;
reg sd_cyc, sd_we;
reg [3:0] sd_sel;
reg [24:2] sd_adr;
reg [2:0] sd_cti;
reg [31:0] sd_wdat;

always @(*) begin
	sd_cyc = 1'b0; sd_we = 1'b0; sd_sel = 4'hF; sd_adr = 23'd0; sd_cti = 3'd0; sd_wdat = 32'd0;
	case (own)
	O_D: begin sd_cyc = d_req; sd_we = d_we; sd_sel = d_sel; sd_adr = d_sd_adr; sd_cti = d_cti; sd_wdat = d_dat_o; end
	O_I: begin sd_cyc = i_req; sd_we = 1'b0; sd_sel = 4'hF; sd_adr = i_adr[22:0]; sd_cti = i_cti; end
	O_LD: begin sd_cyc = ld_pend; sd_we = 1'b1; sd_sel = 4'b0001 << ld_a[1:0]; sd_adr = ld_a[24:2]; sd_cti = 3'd0; sd_wdat = {4{ld_d}}; end
	O_V: begin sd_cyc = 1'b1; sd_adr = { 3'b100, sv_line, 3'b000 }; sd_cti = sv_beat == 3'd7 ? 3'b111 : 3'b010; end
	default: ;
	endcase
end

// the video owner (SRAM_SD): its request, the line being read, the beat of the line fill
reg sv_pend = 1'b0;                         // a request of mm_video not done
reg [20:0] sv_start = 21'd0;                // its first halfword
reg [20:0] sv_end = 21'd0;                  // the halfword after its last
reg [16:0] sv_line = 17'd0;                 // the 32-byte line being read (halfword address [20:4])
reg [2:0] sv_beat = 3'd0;                   // the word of the line acked next
reg sv_last = 1'b0;                         // the last owner was the video (the CPU next if it waits)
reg sv_hi = 1'b0;                           // the high halfword of the last word is to go out
reg [15:0] sv_hd = 16'd0;
reg [20:0] sv_ha = 21'd0;                   // its halfword address

// the owner: kept to the last ack of a transaction (an ack with CTI not 010)
wire cpu_wants = (d_req && d_sdr) || i_req;
always @(posedge clk) begin
	if (cpu_reset) begin
		own <= ld_pend ? O_LD : O_NONE;
		if (own == O_LD && sd_ack) own <= O_NONE;
		if (own == O_V && !(sd_ack && sd_cti != 3'b010)) own <= O_V;   // a line fill is never cut
	end else if (own == O_NONE) begin
		if (SRAM_SD != 0 && sv_pend && (!sv_last || !cpu_wants)) begin own <= O_V; sv_last <= 1'b1; end
		else if (d_req && d_sdr) begin own <= O_D; sv_last <= 1'b0; end
		else if (i_req) begin own <= O_I; sv_last <= 1'b0; end
	end else if (sd_ack && sd_cti != 3'b010)
		own <= O_NONE;
end

mm_sdram #(.INIT_CLOCKS(SDRAM_INIT_CLOCKS)) sdram (
	.clk(clk),
	.reset(reset),
	.ready(sdram_ready),
	.wb_cyc(sd_cyc), .wb_stb(sd_cyc), .wb_we(sd_we), .wb_sel(sd_sel), .wb_adr(sd_adr), .wb_cti(sd_cti),
	.wb_dat_i(sd_wdat), .wb_dat_o(sd_dat), .wb_ack(sd_ack),
	.sdr_a(sdr_a), .sdr_ba(sdr_ba), .sdr_dq_i(sdr_dq_i), .sdr_dq_o(sdr_dq_o), .sdr_dq_oe_n(sdr_dq_oe_n),
	.sdr_dqm(sdr_dqm), .sdr_ras_n(sdr_ras_n), .sdr_cas_n(sdr_cas_n), .sdr_we_n(sdr_we_n)
);

// ------------------------------------------------------------------ SRAM

wire sr_ack;
wire [31:0] sr_dat;
generate if (SRAM_SD != 0) begin : g_sram_sd
	// the video from the SDRAM: halfwords sv_start..sv_end-1 out as vid_we / vid_wa / vid_wd, in order (the
	// lines are read from their first word: the beats come in address order)
	reg sv_we = 1'b0;
	reg [8:0] sv_wa = 9'd0;
	reg [15:0] sv_wd = 16'd0;
	wire [20:0] h_lo = { sv_line, sv_beat, 1'b0 };   // the halfwords of the word acked now
	wire [20:0] h_hi = { sv_line, sv_beat, 1'b1 };
	wire in_lo = h_lo >= sv_start && h_lo < sv_end;
	wire in_hi = h_hi >= sv_start && h_hi < sv_end;
	always @(posedge clk) begin
		sv_we <= 1'b0;
		if (vid_req && !sv_pend && vid_len != 9'd0) begin
			sv_pend <= 1'b1;
			sv_start <= vid_adr;
			sv_end <= vid_adr + { 12'd0, vid_len };
			sv_line <= vid_adr[20:4];
			sv_beat <= 3'd0;
		end
		if (sv_hi) begin
			sv_hi <= 1'b0;
			sv_we <= 1'b1; sv_wa <= sv_ha - sv_start; sv_wd <= sv_hd;
		end
		if (own == O_V && sd_ack) begin
			sv_beat <= sv_beat + 3'd1;
			if (in_lo) begin sv_we <= 1'b1; sv_wa <= h_lo - sv_start; sv_wd <= sd_dat[15:0]; end
			if (in_hi) begin sv_hi <= 1'b1; sv_ha <= h_hi; sv_hd <= sd_dat[31:16]; end
			if (sv_beat == 3'd7) begin
				sv_line <= sv_line + 17'd1;
				if ({ sv_line + 17'd1, 4'd0 } >= sv_end) sv_pend <= 1'b0;
			end
		end
	end
	assign vid_we = sv_we;
	assign vid_wa = sv_wa;
	assign vid_wd = sv_wd;
	assign vid_busy = sv_pend | sv_hi;
	assign sr_ack = 1'b0;
	assign sr_dat = 32'd0;
	assign MA = 21'd0;
	assign MD_O = 16'd0;
	assign MD_OE_N = 16'hFFFF;
	assign MWR_N = 2'b11;
	assign MRD_N = 2'b11;
end else begin : g_sram
mm_sram sram (
	.clk(clk),
	.wb_cyc(d_req & d_sr & ~cpu_reset), .wb_stb(d_req & d_sr & ~cpu_reset), .wb_we(d_we), .wb_sel(d_sel),
	.wb_adr(d_adr[19:0]), .wb_cti(d_cti), .wb_dat_i(d_dat_o), .wb_dat_o(sr_dat), .wb_ack(sr_ack),
	.vid_req(vid_req), .vid_adr(vid_adr), .vid_len(vid_len), .vid_we(vid_we), .vid_wa(vid_wa),
	.vid_wd(vid_wd), .vid_busy(vid_busy),
	.dma_req(1'b0), .dma_src(21'd0), .dma_dst(21'd0), .dma_len(16'd0), .dma_busy(),
	.MA(MA), .MD_I(MD_I), .MD_O(MD_O), .MD_OE_N(MD_OE_N), .MWR_N(MWR_N), .MRD_N(MRD_N)
);
end endgenerate

// ------------------------------------------------------------------ console input / keyboard fifos

// console input: 256 bytes (a pasted program line by line: the mcu port fifo holds 32 only)
reg [7:0] cin_mem [0:255];
reg [7:0] cin_w = 8'd0, cin_r = 8'd0;
wire cin_empty = cin_w == cin_r;
wire cin_full = (cin_w + 8'd1) == cin_r;
assign con_in_ready = ~cin_full;
// keyboard: 16 bytes
reg [7:0] kbd_mem [0:15];
reg [3:0] kbd_w = 4'd0, kbd_r = 4'd0;
wire kbd_empty = kbd_w == kbd_r;

// ------------------------------------------------------------------ MMIO

reg [31:0] cycles = 32'd0;
reg [31:0] ms = 32'd0;
reg [16:0] ms_cnt = 17'd0;
reg io_ack = 1'b0;
reg [31:0] io_dat = 32'd0;
wire [7:0] io_off = { d_adr[5:0], 2'b00 };
reg [31:0] us = 32'd0, tcmp = 32'd0;
reg [6:0] us_div = 7'd0;
reg ten = 1'b0;
reg buf_wait = 1'b0;                        // a read of the sector buffer: its word a clock later
wire io_go = d_req && d_io && !io_ack && !buf_wait && !cpu_reset;
wire io_buf = d_adr[9];                     // 0x80000800
wire [31:0] blk_rd, buf_q;
wire [31:0] pwm_level;
mm_pwm pwm (
	.clk(clk), .reset(cpu_reset), .reg_wr(io_go && d_we && !io_buf), .reg_off(io_off), .reg_wd(d_dat_o),
	.level(pwm_level), .pcm_l(pcm_l), .pcm_r(pcm_r), .pcm_t(pcm_t)
);
mm_blk blk (
	.clk(clk),
	.reg_wr(io_go && d_we && !io_buf), .reg_off(io_off), .reg_wd(d_dat_o), .reg_rd(blk_rd),
	.buf_en(io_go && io_buf), .buf_we(d_we ? d_sel : 4'b0000), .buf_a(d_adr[6:0]), .buf_wd(d_dat_o), .buf_q(buf_q),
	.sdc_img_mounted(sdc_img_mounted), .sdc_img_size(sdc_img_size), .img_wp(img_wp), .sdc_rd(sdc_rd),
	.sdc_wr(sdc_wr), .sdc_sector(sdc_sector), .sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_error(sdc_error),
	.sdc_byte_in_strobe(sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr), .sdc_byte_in_data(sdc_byte_in_data),
	.sdc_byte_out_data(sdc_byte_out_data), .img_flush(img_flush), .bk_mount(bk_mount), .bk_size(bk_size),
	.bk_flushed(bk_flushed), .bk_result(bk_result),
	.rtc_a(rtc_a), .rtc_di(rtc_di), .rtc_cs(rtc_cs), .rtc_do(rtc_do)
);

always @(posedge clk) begin
	io_ack <= 1'b0;
	con_out_wr <= 1'b0;
	timer_irq <= ten && !cpu_reset && $signed(us - tcmp) >= 0;
	if (cpu_reset) begin
		us <= 32'd0;
		us_div <= 7'd0;
		ten <= 1'b0;
	end else if (us_div == US_DIV - 7'd1) begin
		us_div <= 7'd0;
		us <= us + 32'd1;
	end else
		us_div <= us_div + 7'd1;
	if (cpu_reset) begin
		cycles <= 32'd0;
		ms <= 32'd0;
		ms_cnt <= 17'd0;
	end else begin
		cycles <= cycles + 32'd1;
		if (ms_cnt == MS_DIV - 17'd1) begin ms_cnt <= 17'd0; ms <= ms + 32'd1; end
		else ms_cnt <= ms_cnt + 17'd1;
	end

	if (con_in_wr && !cin_full) begin
		cin_mem[cin_w] <= con_in_data;
		cin_w <= cin_w + 8'd1;
	end
	if (ps2_wr && (kbd_w + 4'd1) != kbd_r) begin
		kbd_mem[kbd_w] <= ps2_code;
		kbd_w <= kbd_w + 4'd1;
	end

	buf_wait <= 1'b0;
	if (buf_wait) begin io_ack <= 1'b1; io_dat <= buf_q; end
	if (io_go && io_buf) begin
		if (d_we) io_ack <= 1'b1;
		else buf_wait <= 1'b1;
	end else if (io_go) begin
		io_ack <= 1'b1;
		if (d_we) begin
			case (io_off)
				8'h00: if (!con_out_full) begin con_out_data <= d_dat_o[7:0]; con_out_wr <= 1'b1; end
				8'h08: dbg_exit <= { 1'b1, d_dat_o[7:0] };
				8'h30: vscroll <= d_dat_o[8:0];
				8'h34: vbase_r <= { d_dat_o[31], d_dat_o[20:0] };
				8'h38: vbase_g <= { d_dat_o[31], d_dat_o[20:0] };
				8'h3c: vbase_b <= { d_dat_o[31], d_dat_o[20:0] };
				8'h54: vmode4 <= d_dat_o[0];
				8'h58: vcline <= { d_dat_o[31], d_dat_o[21:0] };
				8'h44: tcmp <= d_dat_o;
				8'h48: ten <= d_dat_o[0];
				default: ;
			endcase
		end else begin
			case (io_off)
				8'h0c: io_dat <= cycles;
				8'h1c: io_dat <= ms;
				8'h24: if (cin_empty) io_dat <= 32'hffffffff;
				       else begin io_dat <= { 24'd0, cin_mem[cin_r] }; cin_r <= cin_r + 8'd1; end
				8'h28: io_dat <= { 29'd0, ~kbd_empty, ~cin_empty, con_out_full };
				8'h2c: if (kbd_empty) io_dat <= 32'hffffffff;
				       else begin io_dat <= { 24'd0, kbd_mem[kbd_r] }; kbd_r <= kbd_r + 4'd1; end
				8'h40: io_dat <= us;
				8'h50: io_dat <= sw;
				8'h9c: io_dat <= pwm_level;
				default: io_dat <= blk_rd;
			endcase
		end
	end

	// loader
	if (ld_wr && !ld_pend && ld_kind == 2'd0) begin
		ld_pend <= 1'b1;
		ld_d <= ld_data;
		ld_a <= ld_addr[24:0];
	end
	if (own == O_LD && sd_ack) ld_pend <= 1'b0;
end

// ------------------------------------------------------------------ CPU bus answers

always @(*) begin
	i_ack = (own == O_I) & sd_ack;
	i_dat_i = sd_dat;
	d_ack = ((own == O_D) & sd_ack) | sr_ack | io_ack;
	d_dat_i = d_io ? io_dat : d_sdr ? sd_dat : sr_dat;
end

endmodule
