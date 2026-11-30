`timescale 1ns / 1ps
`default_nettype none
/*
 mist_pll.v

 The clocks of the Maximite on the MiST (Cyclone III altpll): 27 MHz in, clk_sys 75 MHz (x 25 / 9), clk_pix
 25 MHz (x 25 / 27), clk_sdram 75 MHz SDCLK_PHASE ps after clk_sys (docs/PLAN.md Ф6: 7000 ps, 189 degrees: the
 read and the write windows of the SDRAM about equal in Quartus STA with 1 ns of board traces; 8333 ps = 225
 degrees of the Karabas tops left the read data 1.36 ns of setup).
*/
module mist_pll #(
	parameter SDCLK_PHASE = "7000"
) (
	input wire inclk,
	output wire clk_sys,
	output wire clk_pix,
	output wire clk_sdram,
	output wire locked
);

wire [4:0] clk;
assign clk_sys = clk[0];
assign clk_pix = clk[1];
assign clk_sdram = clk[2];

altpll #(
	.intended_device_family("Cyclone III"),
	.lpm_type("altpll"),
	.operation_mode("NORMAL"),
	.pll_type("AUTO"),
	.bandwidth_type("AUTO"),
	.compensate_clock("CLK0"),
	.inclk0_input_frequency(37037),
	.clk0_multiply_by(25), .clk0_divide_by(9), .clk0_duty_cycle(50), .clk0_phase_shift("0"),
	.clk1_multiply_by(25), .clk1_divide_by(27), .clk1_duty_cycle(50), .clk1_phase_shift("0"),
	.clk2_multiply_by(25), .clk2_divide_by(9), .clk2_duty_cycle(50), .clk2_phase_shift(SDCLK_PHASE),
	.port_clk0("PORT_USED"), .port_clk1("PORT_USED"), .port_clk2("PORT_USED"),
	.port_clk3("PORT_UNUSED"), .port_clk4("PORT_UNUSED"),
	.port_locked("PORT_USED"), .port_inclk0("PORT_USED"), .port_inclk1("PORT_UNUSED"),
	.port_areset("PORT_UNUSED"),
	.self_reset_on_loss_lock("OFF"),
	.width_clock(5)
) pll (
	.inclk({ 1'b0, inclk }),
	.clk(clk),
	.locked(locked)
);

endmodule
