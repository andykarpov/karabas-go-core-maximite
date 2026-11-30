`timescale 1ns / 1ps
`default_nettype none
/*
 kg_tdpram_alt.v

 kg_tdpram (karabas-go-modules rtl/mem/kg_tdpram.v) for Quartus: the same module name and ports, an
 altsyncram in BIDIR_DUAL_PORT mode (Quartus 13 does not infer a true dual port RAM written from two
 always blocks with byte lanes). The MiST build takes this file instead of the modules one.
 One clock of read latency per port; en = 0 holds dout and blocks the write; WE_W > 1: byte (lane)
 enables of DW / WE_W bits. Read during write on a port: the new data of the written lanes (the
 Maximite never reads a word it writes in the same clock).
*/
module kg_tdpram #(
	parameter DW = 8,
	parameter AW = 10,
	parameter WE_W = 1,
	parameter WRITE_FIRST = 1,
	parameter INIT_FILE = ""
) (
	input wire clka,
	input wire ena,
	input wire [WE_W-1:0] wea,
	input wire [AW-1:0] addra,
	input wire [DW-1:0] dina,
	output wire [DW-1:0] douta,

	input wire clkb,
	input wire enb,
	input wire [WE_W-1:0] web,
	input wire [AW-1:0] addrb,
	input wire [DW-1:0] dinb,
	output wire [DW-1:0] doutb
);

altsyncram #(
	.operation_mode("BIDIR_DUAL_PORT"),
	.intended_device_family("Cyclone III"),
	.lpm_type("altsyncram"),
	.width_a(DW), .widthad_a(AW), .numwords_a(1 << AW),
	.width_b(DW), .widthad_b(AW), .numwords_b(1 << AW),
	.width_byteena_a(WE_W), .width_byteena_b(WE_W), .byte_size(DW / WE_W),
	.outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"),
	.address_reg_b("CLOCK1"), .indata_reg_b("CLOCK1"), .wrcontrol_wraddress_reg_b("CLOCK1"),
	.byteena_reg_b("CLOCK1"),
	.clock_enable_input_a("NORMAL"), .clock_enable_input_b("NORMAL"),
	.clock_enable_output_a("BYPASS"), .clock_enable_output_b("BYPASS"),
	.power_up_uninitialized("FALSE"),
	.init_file(INIT_FILE == "" ? "UNUSED" : INIT_FILE)
) ram (
	.clock0(clka), .clocken0(ena), .wren_a(|wea), .byteena_a(wea), .address_a(addra), .data_a(dina), .q_a(douta),
	.clock1(clkb), .clocken1(enb), .wren_b(|web), .byteena_b(web), .address_b(addrb), .data_b(dinb), .q_b(doutb),
	.aclr0(1'b0), .aclr1(1'b0), .addressstall_a(1'b0), .addressstall_b(1'b0), .clocken2(1'b1), .clocken3(1'b1),
	.rden_a(1'b1), .rden_b(1'b1), .eccstatus()
);

endmodule
