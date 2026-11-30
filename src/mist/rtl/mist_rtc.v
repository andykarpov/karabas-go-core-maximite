`timescale 1ns / 1ps
`default_nettype none
/*
 mist_rtc.v

 The clock registers of the Maximite (mm_blk.v RTC_A / RTC: the DS1307 registers 0..63 that kg_l2_rtc of the
 Karabas keeps in rtc_mode 1) on the MiST, docs/PLAN.md Ф6:
 - the time of the IO controller (user_io rtc: sec, min, hour, date, month, year, weekday 0..6, a flag byte;
   BCD; sent every second when the board has a clock) goes into registers 0..6 in the DS1307 order (sec, min,
   hour, weekday 1..7, date, month, year) whenever it changes;
 - without it: the date register reads 0 for WAIT_CLOCKS after the start (src/mx/kg_rtc.c waits while it is
   0: the first time may still come), then 1 January 2000;
 - the CPU writes go into the registers (the Maximite reads the time once, at its start; the next time of
   the IO controller replaces them). Registers 0..7 only (the Maximite uses 0..6), 8..63 read 0.
*/
module mist_rtc #(
	parameter [27:0] WAIT_CLOCKS = 28'd112500000   // 1.5 s at 75 MHz
) (
	input wire clk,
	input wire reset,                     // the start: the wait again

	input wire [63:0] rtc,                // user_io

	input wire [7:0] rtc_a,               // mm_soc
	input wire [7:0] rtc_di,
	input wire rtc_cs,
	output wire [7:0] rtc_do
);

reg [7:0] regs [0:7];
integer i;
initial begin
	for (i = 0; i < 8; i = i + 1) regs[i] = 8'h00;
	regs[3] = 8'h07;                      // Saturday 1.1.2000
	regs[4] = 8'h01;
	regs[5] = 8'h01;
end

reg [63:0] rtc_d = 64'd0;
reg [27:0] wait_cnt = 28'd0;
reg valid = 1'b0;                         // the time came, or the wait is over
always @(posedge clk) begin
	rtc_d <= rtc;
	if (reset) begin
		wait_cnt <= 28'd0;
	end else if (wait_cnt != WAIT_CLOCKS)
		wait_cnt <= wait_cnt + 28'd1;
	if (wait_cnt == WAIT_CLOCKS) valid <= 1'b1;

	if (rtc != rtc_d && rtc[63:56] != 8'h00) begin
		regs[0] <= rtc[7:0];
		regs[1] <= rtc[15:8];
		regs[2] <= rtc[23:16];
		regs[4] <= rtc[31:24];
		regs[5] <= rtc[39:32];
		regs[6] <= rtc[47:40];
		regs[3] <= { 5'd0, rtc[50:48] } + 8'd1;
		valid <= 1'b1;
	end else if (rtc_cs && rtc_a[5:3] == 3'd0)
		regs[rtc_a[2:0]] <= rtc_di;
end

assign rtc_do = (rtc_a[5:3] != 3'd0 || (rtc_a[2:0] == 3'd4 && !valid)) ? 8'h00 : regs[rtc_a[2:0]];

endmodule
