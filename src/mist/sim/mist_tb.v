`timescale 1ns / 1ps
`default_nettype none
// Ф6 Verilator top of tb_mist.cpp: maximite_mist with its inout pins split for the C++ models (SDRAM DQ, the SPI
// MISO of user_io / data_io) and the DE of the VGA output.
module mist_tb (
	input wire clk_sys,
	input wire clk_pix,
	output wire led,
	output wire [5:0] vga_r,
	output wire [5:0] vga_g,
	output wire [5:0] vga_b,
	output wire vga_hs,
	output wire vga_vs,
	output wire vga_de,
	output wire audio_l,
	output wire audio_r,
	output wire uart_tx,
	input wire uart_rx,
	output wire spi_miso,
	input wire spi_mosi,
	input wire spi_sck,
	input wire spi_ss2,
	input wire spi_ss3,
	input wire spi_ss4,
	input wire conf_data0,
	output wire [12:0] sdr_a,
	output wire [1:0] sdr_ba,
	input wire [15:0] sdr_dq_i,
	output wire [15:0] sdr_dq_o,
	output wire [15:0] sdr_dq_oe_n,
	output wire [1:0] sdr_dqm,
	output wire sdr_ras_n,
	output wire sdr_cas_n,
	output wire sdr_we_n,
	// debug
	output wire dbg_run,
	output wire [1:0] dbg_status,
	output wire dbg_con_wr,
	output wire [7:0] dbg_con_data,
	output wire [31:0] dbg_iadr       // the PC (VexRiscv lastStagePc)
);
wire [15:0] dq;
wire spi_do;
genvar gi;
generate for (gi = 0; gi < 16; gi = gi + 1) begin : g_dq   // the SDRAM model drives DQ while the core does not
	assign dq[gi] = sdr_dq_oe_n[gi] ? sdr_dq_i[gi] : 1'bz;
end endgenerate
maximite_mist dut (
	.CLOCK_27({ clk_pix, clk_sys }), .LED(led),
	.VGA_R(vga_r), .VGA_G(vga_g), .VGA_B(vga_b), .VGA_HS(vga_hs), .VGA_VS(vga_vs),
	.AUDIO_L(audio_l), .AUDIO_R(audio_r), .UART_TX(uart_tx), .UART_RX(uart_rx),
	.SPI_DO(spi_do), .SPI_DI(spi_mosi), .SPI_SCK(spi_sck), .SPI_SS2(spi_ss2), .SPI_SS3(spi_ss3), .SPI_SS4(spi_ss4),
	.CONF_DATA0(conf_data0),
	.SDRAM_A(sdr_a), .SDRAM_DQ(dq), .SDRAM_DQML(sdr_dqm[0]), .SDRAM_DQMH(sdr_dqm[1]), .SDRAM_nWE(sdr_we_n),
	.SDRAM_nCAS(sdr_cas_n), .SDRAM_nRAS(sdr_ras_n), .SDRAM_nCS(), .SDRAM_BA(sdr_ba), .SDRAM_CLK(), .SDRAM_CKE()
);
assign sdr_dq_o = dut.sdr_dq_o;
assign sdr_dq_oe_n = dut.sdr_dq_oe_n;
assign spi_miso = spi_do;
assign vga_de = dut.vga_de;
assign dbg_run = dut.cpu_run;
assign dbg_status = dut.status[1:0];
assign dbg_con_wr = dut.con_out_wr;
assign dbg_con_data = dut.con_out_data;
assign dbg_iadr = dut.soc.cpu.lastStagePc;
endmodule
