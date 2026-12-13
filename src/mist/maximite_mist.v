`timescale 1ns / 1ps
`default_nettype none
/*
 maximite_mist.v

 The Colour Maximite core on the MiST (Cyclone III EP3C25E144C8, SDRAM 32 MB, no SRAM), docs/PLAN.md Ф6:
 the same machine as the Karabas tops (mm_soc + mm_video, the same mmb.bin) with the glue of the MiST:
 - clocks: PLL 27 -> clk_sys 75 MHz (CPU, SDRAM, all of mm_soc), clk_pix 25 MHz (640x480 at 60 Hz), SDRAM_CLK
   75 MHz 7 ns after clk_sys (mist_pll; the commands leave the I/O registers at the rising clk_sys, the read
   data are taken at its falling edge: mm_sdram as on the Karabas, 225 degrees there);
 - mm_soc SRAM_SD = 1: the frame and the RAM of MMBasic in the SDRAM from 16 MB;
 - user_io (mist-modules): the OSD items (status), the keys (mist_kbd -> PS/2 set 2 bytes), the SD images
   (mist_blk: slot 0 = drive B:, slot 1 = drive A:), the time (mist_rtc); data_io: MAXIMITE.ROM (= mmb.bin,
   index 0, sent by the firmware of the MiST at the start) through a FIFO into the loader of mm_soc; the CPU
   waits in reset until the first ROM is in;
 - mist_video: the OSD over the 31 kHz picture of mm_video (no scandoubler: no 15 kHz RGB), YPbPr if set;
 - the console of the Maximite on UART_TX / UART_RX (OSD item, off by default), the sound of mm_pwm as
   a PWM DAC on AUDIO_L / AUDIO_R (mist_dac; OSD item: left and right swapped);
 - LED (low = on): off = PLL not locked, slow blinking (~1 Hz) = no ROM yet, fast blinking (~4 Hz) = a byte of
   the ROM was lost (the loader FIFO overflowed: a broken load), on = running, flickers on drive accesses.
*/
module maximite_mist #(
	parameter BUILD = "26121301"
) (
	input wire [1:0] CLOCK_27,
	output wire LED,

	output wire [5:0] VGA_R,
	output wire [5:0] VGA_G,
	output wire [5:0] VGA_B,
	output wire VGA_HS,
	output wire VGA_VS,

	output wire AUDIO_L,
	output wire AUDIO_R,

	output wire UART_TX,
	input wire UART_RX,

	inout wire SPI_DO,
	input wire SPI_DI,
	input wire SPI_SCK,
	input wire SPI_SS2,
	input wire SPI_SS3,
	input wire SPI_SS4,
	input wire CONF_DATA0,

	output wire [12:0] SDRAM_A,
	inout wire [15:0] SDRAM_DQ,
	output wire SDRAM_DQML,
	output wire SDRAM_DQMH,
	output wire SDRAM_nWE,
	output wire SDRAM_nCAS,
	output wire SDRAM_nRAS,
	output wire SDRAM_nCS,
	output wire [1:0] SDRAM_BA,
	output wire SDRAM_CLK,
	output wire SDRAM_CKE
);

// ------------------------------------------------------------------ clocks

wire clk_sys, clk_pix, pll_locked;
`ifdef VERILATOR
// src/mist/sim/tb_mist.cpp: CLOCK_27[0] = clk_sys, CLOCK_27[1] = clk_pix
assign clk_sys = CLOCK_27[0];
assign clk_pix = CLOCK_27[1];
assign SDRAM_CLK = clk_sys;
assign pll_locked = 1'b1;
`else
mist_pll pll (
	.inclk(CLOCK_27[0]),
	.clk_sys(clk_sys), .clk_pix(clk_pix), .clk_sdram(SDRAM_CLK),
	.locked(pll_locked)
);
`endif

// ------------------------------------------------------------------ user_io / data_io

// status: 0 Reset, 1 the serial console, 2 left and right swapped (the channels came out swapped on a MiST
// of a tester, not on his MiSTica: a choice of the user, default as labelled)
localparam CONF_STR = {
	"MAXIMITE;;",
	"S0U,IMGVHDHD0,SD card B:;",
	"S1U,IMGHD1,Drive A:;",
	"O1,Serial console,Off,On;",
	"O2,Audio L/R,Normal,Swapped;",
	"T0,Reset;",
	"V,", BUILD
};
localparam CONF_LEN = 10 + 25 + 20 + 25 + 28 + 9 + 2 + 8;

wire [63:0] status;
wire [1:0] buttons;
wire ypbpr;
wire [63:0] rtc;
wire key_strobe, key_pressed, key_extended;
wire [7:0] key_code;
wire [31:0] sd_lba;
wire [1:0] sd_rd, sd_wr, img_mounted;
wire sd_ack, sd_dout_strobe;
wire [8:0] sd_buff_addr;
wire [7:0] sd_dout, sd_din;
wire [63:0] img_size;
// the MISO of user_io and data_io: both on the SPI_DO pin, each high-Z while its select is high; in Verilator
// (no tristate regs there: tb Makefile copies of the two modules drive 0 instead of Z) one wire each, muxed
`ifdef VERILATOR
wire uio_miso, dio_do;
assign SPI_DO = CONF_DATA0 ? dio_do : uio_miso;
`define MIST_UIO_MISO uio_miso
`define MIST_DIO_DO dio_do
`else
`define MIST_UIO_MISO SPI_DO
`define MIST_DIO_DO SPI_DO
`endif

user_io #(.STRLEN(CONF_LEN), .SD_IMAGES(2), .PS2DIV(750)) uio (
	.conf_str(CONF_STR), .conf_addr(), .conf_chr(8'd0),
	.clk_sys(clk_sys), .clk_sd(clk_sys),
	.SPI_CLK(SPI_SCK), .SPI_SS_IO(CONF_DATA0), .SPI_MISO(`MIST_UIO_MISO), .SPI_MOSI(SPI_DI),
	.joystick_0(), .joystick_1(), .joystick_2(), .joystick_3(), .joystick_4(),
	.joystick_analog_0(), .joystick_analog_1(),
	.buttons(buttons), .switches(), .scandoubler_disable(), .ypbpr(ypbpr), .no_csync(),
	.status(status), .core_mod(), .rtc(rtc),
	.sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_ack_conf(), .sd_ack_x(),
	.sd_conf(1'b0), .sd_sdhc(1'b1), .sd_dout(sd_dout), .sd_dout_strobe(sd_dout_strobe), .sd_din(sd_din),
	.sd_din_strobe(), .sd_buff_addr(sd_buff_addr), .img_mounted(img_mounted), .img_size(img_size),
	.ps2_kbd_clk(), .ps2_kbd_data(), .ps2_kbd_clk_i(1'b1), .ps2_kbd_data_i(1'b1),
	.ps2_mouse_clk(), .ps2_mouse_data(), .ps2_mouse_clk_i(1'b1), .ps2_mouse_data_i(1'b1),
	.key_pressed(key_pressed), .key_extended(key_extended), .key_code(key_code), .key_strobe(key_strobe),
	.kbd_out_data(8'd0), .kbd_out_strobe(1'b0), .leds(8'd0),
	.mouse_x(), .mouse_y(), .mouse_z(), .mouse_flags(), .mouse_strobe(), .mouse_idx(),
	.i2c_start(), .i2c_read(), .i2c_addr(), .i2c_subaddr(), .i2c_dout(), .i2c_din(8'd0), .i2c_ack(1'b0),
	.i2c_end(1'b0), .serial_data(8'd0), .serial_strobe(1'b0)
);

wire ioctl_download, ioctl_wr;
wire [7:0] ioctl_index, ioctl_dout;
wire [26:0] ioctl_addr;
data_io dio (
	.clk_sys(clk_sys),
	.SPI_SCK(SPI_SCK), .SPI_SS2(SPI_SS2), .SPI_SS4(SPI_SS4), .SPI_DI(SPI_DI), .SPI_DO(`MIST_DIO_DO),
	.QCSn(1'b1), .QSCK(1'b1), .QDAT(4'd0),
	.clkref_n(1'b0),
	.ioctl_download(ioctl_download), .ioctl_upload(), .ioctl_index(ioctl_index), .ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr), .ioctl_dout(ioctl_dout), .ioctl_din(8'd0), .ioctl_fileext(), .ioctl_filesize(),
	.hdd_clk(1'b0), .hdd_cmd_req(1'b0), .hdd_cdda_req(1'b0), .hdd_dat_req(1'b0), .hdd_cdda_wr(),
	.hdd_status_wr(), .hdd_addr(), .hdd_wr(), .hdd_data_out(), .hdd_data_in(16'd0), .hdd_data_rd(),
	.hdd_data_wr(), .hdd0_ena(), .hdd1_ena()
);

// ------------------------------------------------------------------ the ROM: data_io -> FIFO -> loader

wire rom_dl = ioctl_download && ioctl_index == 8'd0;
// 1024 bytes: data_io has no "ready", and the IO controller may start before the SDRAM is up (its init is
// 16000 clocks); a block RAM read a clock after its address (lf_q), so a byte goes one clock after it is seen
reg [32:0] lf [0:1023];                   // { address 25, byte 8 }
reg [32:0] lf_q = 33'd0;
reg [9:0] lf_w = 10'd0, lf_r = 10'd0;
wire lf_empty = lf_w == lf_r;
reg lf_ne = 1'b0;                         // not empty a clock ago: lf_q is lf[lf_r]
reg lf_over = 1'b0;                       // a byte was lost (never seen in the testbench)
reg rom_loaded = 1'b0;
reg rom_dl_d = 1'b0;
wire ld_ready;
reg ld_wr = 1'b0, ld_gap = 1'b0;
reg [31:0] ld_addr = 32'd0;
reg [7:0] ld_data = 8'd0;
always @(posedge clk_sys) begin
	if (rom_dl && ioctl_wr && (lf_w + 10'd1) != lf_r) lf[lf_w] <= { ioctl_addr[24:0], ioctl_dout };
	lf_q <= lf[lf_r];
end
always @(posedge clk_sys) begin
	rom_dl_d <= rom_dl;
	if (rom_dl_d && !rom_dl) rom_loaded <= 1'b1;
	if (rom_dl && ioctl_wr) begin
		if ((lf_w + 10'd1) == lf_r) lf_over <= 1'b1;
		else lf_w <= lf_w + 10'd1;
	end
	lf_ne <= !lf_empty;
	// one byte to mm_soc per ld_ready (it falls the clock after ld_wr: a clock between two writes, in which
	// lf_q becomes the next byte)
	ld_wr <= 1'b0;
	ld_gap <= ld_wr;
	if (!lf_empty && lf_ne && ld_ready && !ld_wr && !ld_gap) begin
		ld_wr <= 1'b1;
		ld_addr <= { 7'd0, lf_q[32:8] };
		ld_data <= lf_q[7:0];
		lf_r <= lf_r + 10'd1;
	end
end
wire ld_active = rom_dl | ~lf_empty | ld_wr | ld_gap | ~ld_ready;

// ------------------------------------------------------------------ the SoC

// mm_soc reset = the SDRAM controller too: the PLL only (the firmware of the MiST holds status[0] while it sends
// the ROM); the CPU waits through ld_active: the Reset item, the button, no ROM yet, a load
wire cpu_hold = status[0] | buttons[1] | ~rom_loaded;

wire [15:0] sdr_dq_o, sdr_dq_oe_n;
genvar gi;
generate
	for (gi = 0; gi < 16; gi = gi + 1) begin : g_dq
		assign SDRAM_DQ[gi] = sdr_dq_oe_n[gi] ? 1'bz : sdr_dq_o[gi];
	end
endgenerate
wire [1:0] sdr_dqm;
assign SDRAM_DQML = sdr_dqm[0];
assign SDRAM_DQMH = sdr_dqm[1];
assign SDRAM_nCS = 1'b0;
assign SDRAM_CKE = 1'b1;

wire vid_req, vid_we, vid_busy, cpu_run;
wire [20:0] vid_adr;
wire [8:0] vid_len, vid_wa, vscroll;
wire [21:0] vbase_r, vbase_g, vbase_b;
wire [22:0] vcline;
wire vmode4;
wire [15:0] vid_wd;
wire signed [15:0] pcm_l, pcm_r;
wire [7:0] ps2_code;
wire ps2_wr;
wire [7:0] con_in_data, con_out_data;
wire con_in_wr, con_out_wr, con_out_full;
wire [7:0] sdc_img_mounted, sdc_rd, sdc_wr, sdc_byte_in_data, sdc_byte_out_data;
wire [63:0] sdc_img_size;
wire [31:0] sdc_sector;
wire sdc_busy, sdc_done, sdc_error, sdc_byte_in_strobe, bk_mount;
wire [8:0] sdc_byte_addr;
wire [7:0] rtc_a, rtc_di, rtc_do;
wire rtc_cs;

mm_soc #(.SRAM_SD(1)) soc (
	.clk(clk_sys),
	.reset(~pll_locked),
	.ld_kind(2'd0), .ld_active(ld_active | cpu_hold), .ld_addr(ld_addr), .ld_data(ld_data), .ld_wr(ld_wr), .ld_ready(ld_ready),
	.ps2_code(ps2_code), .ps2_wr(ps2_wr), .sw(32'd0),
	.con_in_data(con_in_data), .con_in_wr(con_in_wr), .con_in_ready(),
	.con_out_data(con_out_data), .con_out_wr(con_out_wr), .con_out_full(con_out_full),
	.vid_req(vid_req), .vid_adr(vid_adr), .vid_len(vid_len), .vid_we(vid_we), .vid_wa(vid_wa), .vid_wd(vid_wd),
	.vid_busy(vid_busy), .vscroll(vscroll), .vbase_r(vbase_r), .vbase_g(vbase_g), .vbase_b(vbase_b),
	.vmode4(vmode4), .vcline(vcline),
	.sdc_img_mounted(sdc_img_mounted), .sdc_img_size(sdc_img_size), .img_wp(8'd0), .sdc_rd(sdc_rd), .sdc_wr(sdc_wr),
	.sdc_sector(sdc_sector), .sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_error(sdc_error),
	.sdc_byte_in_strobe(sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr), .sdc_byte_in_data(sdc_byte_in_data),
	.sdc_byte_out_data(sdc_byte_out_data), .img_flush(8'd0), .bk_mount(bk_mount), .bk_size(),
	.bk_flushed(), .bk_result(), .rtc_a(rtc_a), .rtc_di(rtc_di), .rtc_cs(rtc_cs), .rtc_do(rtc_do),
	.pcm_l(pcm_l), .pcm_r(pcm_r), .pcm_t(),
	.dbg_exit(), .cpu_run(cpu_run),
	.sdr_a(SDRAM_A), .sdr_ba(SDRAM_BA), .sdr_dq_i(SDRAM_DQ), .sdr_dq_o(sdr_dq_o), .sdr_dq_oe_n(sdr_dq_oe_n),
	.sdr_dqm(sdr_dqm), .sdr_ras_n(SDRAM_nRAS), .sdr_cas_n(SDRAM_nCAS), .sdr_we_n(SDRAM_nWE),
	.MA(), .MD_I(16'd0), .MD_O(), .MD_OE_N(), .MWR_N(), .MRD_N()
);

mist_kbd kbd (
	.clk(clk_sys), .key_strobe(key_strobe), .key_pressed(key_pressed), .key_extended(key_extended),
	.key_code(key_code), .ps2_code(ps2_code), .ps2_wr(ps2_wr)
);

wire blk_active;
mist_blk blk (
	.clk(clk_sys),
	.sdc_img_mounted(sdc_img_mounted), .sdc_img_size(sdc_img_size), .sdc_rd(sdc_rd), .sdc_wr(sdc_wr),
	.sdc_sector(sdc_sector), .sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_error(sdc_error),
	.sdc_byte_in_strobe(sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr), .sdc_byte_in_data(sdc_byte_in_data),
	.sdc_byte_out_data(sdc_byte_out_data), .bk_mount(bk_mount), .active(blk_active),
	.sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr),
	.sd_dout(sd_dout), .sd_dout_strobe(sd_dout_strobe), .sd_din(sd_din),
	.img_mounted(img_mounted), .img_size(img_size)
);

mist_rtc rtc_regs (
	.clk(clk_sys), .reset(~cpu_run), .rtc(rtc),
	.rtc_a(rtc_a), .rtc_di(rtc_di), .rtc_cs(rtc_cs), .rtc_do(rtc_do)
);

mist_uart uart (
	.clk(clk_sys), .enable(status[1]),
	.out_data(con_out_data), .out_wr(con_out_wr), .out_full(con_out_full),
	.in_data(con_in_data), .in_wr(con_in_wr),
	.tx(UART_TX), .rx(UART_RX)
);

mist_dac dac_l (.clk(clk_sys), .pcm(status[2] ? pcm_r : pcm_l), .out(AUDIO_L));
mist_dac dac_r (.clk(clk_sys), .pcm(status[2] ? pcm_l : pcm_r), .out(AUDIO_R));

// ------------------------------------------------------------------ video

wire [23:0] vid_rgb;
wire vid_hs, vid_vs, vid_de;
mm_video video (
	.clk_sys(clk_sys),
	.vid_req(vid_req), .vid_adr(vid_adr), .vid_len(vid_len), .vid_we(vid_we), .vid_wa(vid_wa), .vid_wd(vid_wd),
	.vid_busy(vid_busy), .vscroll(vscroll), .vbase_r(vbase_r), .vbase_g(vbase_g), .vbase_b(vbase_b),
	.vmode4(vmode4), .vcline(vcline), .show(cpu_run),
	.clk_pix(clk_pix), .rgb(vid_rgb), .hs(vid_hs), .vs(vid_vs), .de(vid_de)
);

// 640x480: the syncs negative on the pins (mm_video gives them positive); VGA_DE for the testbench only
wire vga_de /* verilator public */;
// clocked by clk_pix: no scandoubler (bypass), the colours go through it and the OSD as logic, cofi / the cleaner /
// the output registers take every clock (blend 0, scandoubler_disable 1); COLOR_DEPTH 4 (the plane bit 4 times)
// as 6 -> 6 bits has a zero-width slice in scandoubler_scaledepth that Verilator does not take
mist_video #(.COLOR_DEPTH(4), .OUT_COLOR_DEPTH(6), .SD_HCNT_WIDTH(10)) mvideo (
	.clk_sys(clk_pix),
	.SPI_SCK(SPI_SCK), .SPI_SS3(SPI_SS3), .SPI_DI(SPI_DI),
	.scanlines(2'b00), .ce_divider(3'd1), .scandoubler_disable(1'b1), .no_csync(1'b1), .ypbpr(ypbpr),
	.rotate(2'b00), .blend(1'b0),
	.R(vid_rgb[23:20]), .G(vid_rgb[15:12]), .B(vid_rgb[7:4]),
	.HBlank(~vid_de), .VBlank(1'b0), .HSync(~vid_hs), .VSync(~vid_vs),
	.osd_enable(),
	.VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B), .VGA_VS(VGA_VS), .VGA_HS(VGA_HS),
	.VGA_HB(), .VGA_VB(), .VGA_DE(vga_de)
);

// ------------------------------------------------------------------ LED

reg [24:0] led_cnt = 25'd0;
reg [21:0] act = 22'd0;                   // ~56 ms after a drive access
always @(posedge clk_sys) begin
	led_cnt <= led_cnt + 25'd1;
	if (blk_active) act <= 22'h3fffff;
	else if (act != 22'd0) act <= act - 22'd1;
end
wire led_on = !pll_locked ? 1'b0 : lf_over ? led_cnt[23] : !rom_loaded ? led_cnt[24] : act == 22'd0 ? 1'b1 : led_cnt[21];
assign LED = ~led_on;

endmodule
