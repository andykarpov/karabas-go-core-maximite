`timescale 1ns / 1ps
`default_nettype none
// Ф1 Verilator top of tb_rtl.cpp: mm_soc + mm_video as the board tops connect them (no kg_mcu2, no HDMI);
// the testbench drives both clocks (clk_pix = clk_sys / 3), the pins of the memories, the console bytes,
// Ф3: the file mounter (the sdc_* side of kg_l2_img) and the clock registers (kg_l2_rtc) as models.
// Ф6: SRAM_SD = 1: the SRAM range in the SDRAM (MiST), the SRAM model unused.
module mm_tb #(parameter SRAM_SD = 0) (
	input wire clk_sys,
	input wire clk_pix,
	input wire reset,
	input wire [7:0] con_in_data,
	input wire con_in_wr,
	output wire con_in_ready,
	output wire [7:0] con_out_data,
	output wire con_out_wr,
	input wire [7:0] ps2_code,
	input wire ps2_wr,
	input wire [7:0] sdc_img_mounted,
	input wire [63:0] sdc_img_size,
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
	output wire signed [15:0] pcm_l,
	output wire signed [15:0] pcm_r,
	output wire pcm_t,
	output wire [8:0] dbg_exit,
	output wire cpu_run,
	output wire [12:0] sdr_a,
	output wire [1:0] sdr_ba,
	input wire [15:0] sdr_dq_i,
	output wire [15:0] sdr_dq_o,
	output wire [15:0] sdr_dq_oe_n,
	output wire [1:0] sdr_dqm,
	output wire sdr_ras_n,
	output wire sdr_cas_n,
	output wire sdr_we_n,
	output wire [20:0] MA,
	input wire [15:0] MD_I,
	output wire [15:0] MD_O,
	output wire [15:0] MD_OE_N,
	output wire [1:0] MWR_N,
	output wire [1:0] MRD_N,
	output wire [23:0] rgb,
	output wire hs,
	output wire vs,
	output wire de
);
wire vid_req, vid_we, vid_busy;
wire [20:0] vid_adr;
wire [8:0] vid_len, vid_wa, vscroll;
wire [21:0] vbase_r, vbase_g, vbase_b;
wire [22:0] vcline;
wire vmode4;
wire [15:0] vid_wd;
mm_soc #(.SDRAM_INIT_CLOCKS(15'd100), .SRAM_SD(SRAM_SD)) soc (
	.clk(clk_sys), .reset(reset),
	.ld_kind(2'd0), .ld_active(1'b0), .ld_addr(32'd0), .ld_data(8'd0), .ld_wr(1'b0), .ld_ready(),
	.ps2_code(ps2_code), .ps2_wr(ps2_wr), .sw(32'd0),
	.con_in_data(con_in_data), .con_in_wr(con_in_wr), .con_in_ready(con_in_ready),
	.con_out_data(con_out_data), .con_out_wr(con_out_wr), .con_out_full(1'b0),
	.vid_req(vid_req), .vid_adr(vid_adr), .vid_len(vid_len), .vid_we(vid_we), .vid_wa(vid_wa), .vid_wd(vid_wd),
	.vid_busy(vid_busy), .vscroll(vscroll), .vbase_r(vbase_r), .vbase_g(vbase_g), .vbase_b(vbase_b),
	.vmode4(vmode4), .vcline(vcline),
	.sdc_img_mounted(sdc_img_mounted), .sdc_img_size(sdc_img_size), .img_wp(8'd0), .sdc_rd(sdc_rd), .sdc_wr(sdc_wr),
	.sdc_sector(sdc_sector), .sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_error(sdc_error),
	.sdc_byte_in_strobe(sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr), .sdc_byte_in_data(sdc_byte_in_data),
	.sdc_byte_out_data(sdc_byte_out_data), .img_flush(img_flush), .bk_mount(bk_mount), .bk_size(bk_size),
	.bk_flushed(bk_flushed), .bk_result(bk_result), .rtc_a(rtc_a), .rtc_di(rtc_di), .rtc_cs(rtc_cs), .rtc_do(rtc_do),
	.pcm_l(pcm_l), .pcm_r(pcm_r), .pcm_t(pcm_t),
	.dbg_exit(dbg_exit), .cpu_run(cpu_run),
	.sdr_a(sdr_a), .sdr_ba(sdr_ba), .sdr_dq_i(sdr_dq_i), .sdr_dq_o(sdr_dq_o), .sdr_dq_oe_n(sdr_dq_oe_n),
	.sdr_dqm(sdr_dqm), .sdr_ras_n(sdr_ras_n), .sdr_cas_n(sdr_cas_n), .sdr_we_n(sdr_we_n),
	.MA(MA), .MD_I(MD_I), .MD_O(MD_O), .MD_OE_N(MD_OE_N), .MWR_N(MWR_N), .MRD_N(MRD_N)
);
mm_video video (
	.clk_sys(clk_sys), .vid_req(vid_req), .vid_adr(vid_adr), .vid_len(vid_len), .vid_we(vid_we), .vid_wa(vid_wa),
	.vid_wd(vid_wd), .vid_busy(vid_busy), .vscroll(vscroll), .vbase_r(vbase_r), .vbase_g(vbase_g), .vbase_b(vbase_b),
	.vmode4(vmode4), .vcline(vcline), .show(cpu_run),
	.clk_pix(clk_pix), .rgb(rgb), .hs(hs), .vs(vs), .de(de)
);
endmodule
