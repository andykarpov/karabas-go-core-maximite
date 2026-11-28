`timescale 1ns / 1ps
`default_nettype none
/*
 mm_pwm.v

 The sound of the Colour Maximite (docs/PLAN.md Ф4): its two PWM outputs (timer 2 + output compare 2 = right / mono,
 output compare 4 = left; SOUND, PWM, TONE, PLAYMOD of Audio.c) as PCM for the DAC of the board.
 - The PWM: a period counter (clk_sys clocks, the software scales the bus cycles of the PIC32: x 75 / 80) and a duty
   per channel; a channel is high while the counter is below its duty (and the channel is on). A new duty takes
   effect at the start of a period (as OCxRS -> OCxR).
 - The samples of timer 1 (TONE: a sine at 100 kHz, PLAYMOD: the mixer at 39 kHz): a fifo of signed sample pairs,
   one taken every SMP_PER clocks (src/mx/kg_audio.c fills it from the 500 us tick by calling T1Interrupt of Audio.c
   and turns each duty into the level the RC filter of the Maximite makes of it: (2 duty - period) / period). While
   SMP_PER is not 0 the output is the last sample taken (its PWM carrier would alias in the window below).
 - Else the PCM of the PWM (SOUND, PWM): the high clocks of each channel counted over a window of 1536 clocks
   (48.8 kHz) -> a signed value (an off channel gives 0).
 - A PWM of an inaudible carrier (above 20 kHz: TONE / PLAYMOD after they end keep it running) is given by the
   software as its level (LEVEL, LMODE): counted in the window it would alias into a hiss.
 - Both through a DC blocker (the output capacitor of the Maximite; pole ~8 Hz). pcm_t toggles with each new pair.

 Registers (MMIO word offsets of mm_soc):
   88 W  PER: the PWM period in clocks (0 = timer 2 off: both outputs low)
   8c W  DUTY0: { bit 31 on, bits 23..0 the duty in clocks } of output compare 2 (right)
   90 W  DUTY1: the same of output compare 4 (left)
   94 W  SMP_PER: the clocks between two fifo samples (0 = timer 1 off: the fifo emptied)
   98 W  PUSH: { left [31:16], right [15:0] } signed samples, into the fifo
   9c R  FIFO: the samples in the fifo
   a0 W  LEVEL: { left [31:16], right [15:0] } signed, the output while LMODE (and no timer 1)
   a4 W  LMODE: bit 0
*/
module mm_pwm (
	input wire clk,
	input wire reset,
	input wire reg_wr,
	input wire [7:0] reg_off,
	input wire [31:0] reg_wd,
	output wire [31:0] level,
	output reg signed [15:0] pcm_l = 16'sd0,
	output reg signed [15:0] pcm_r = 16'sd0,
	output reg pcm_t = 1'b0
);

localparam WIN = 1536;
localparam signed [7:0] GAIN = 8'sd10;              // 2 * 1536 * 10: about -6 dB of full scale for a full swing

reg [23:0] per = 24'd0, cnt = 24'd0;
reg [23:0] d0 = 24'd0, d1 = 24'd0, n0 = 24'd0, n1 = 24'd0;
reg signed [15:0] s0 = 16'sd0, s1 = 16'sd0;           // the last sample of the fifo: right, left
reg signed [15:0] l0 = 16'sd0, l1 = 16'sd0;           // LEVEL
reg lmode = 1'b0;
reg on0 = 1'b0, on1 = 1'b0;
reg [15:0] smp_per = 16'd0, smp_cnt = 16'd0;

// the fifo of timer 1 samples
reg [7:0] f_w = 8'd0, f_r = 8'd0;
wire [7:0] f_used = f_w - f_r;                         // modulo 256: 255 = full
wire [8:0] f_level = { 1'b0, f_used };
assign level = { 23'd0, f_level };
wire [31:0] f_q;
reg f_pop = 1'b0;
kg_sdpram #(.DW(32), .AW(8)) fifo (
	.clka(clk), .wea(reg_wr && reg_off == 8'h98 && f_level != 9'd255), .addra(f_w), .dina(reg_wd),
	.clkb(clk), .enb(1'b1), .addrb(f_r), .doutb(f_q));

always @(posedge clk) begin
	f_pop <= 1'b0;
	if (reg_wr) case (reg_off)
		8'h88: per <= reg_wd[23:0];
		8'h8c: begin on0 <= reg_wd[31]; n0 <= reg_wd[23:0]; end
		8'h90: begin on1 <= reg_wd[31]; n1 <= reg_wd[23:0]; end
		8'h94: begin smp_per <= reg_wd[15:0]; smp_cnt <= 16'd0; if (reg_wd[15:0] == 16'd0) f_r <= f_w; end
		8'h98: if (f_level != 9'd255) f_w <= f_w + 8'd1;
		8'ha0: begin l0 <= reg_wd[15:0]; l1 <= reg_wd[31:16]; end
		8'ha4: lmode <= reg_wd[0];
		default: ;
	endcase
	// timer 1: a sample of the fifo each smp_per clocks (f_q: the word at f_r, a clock after f_r)
	if (smp_per != 16'd0) begin
		if (smp_cnt >= smp_per - 16'd1) begin
			smp_cnt <= 16'd0;
			if (f_level != 9'd0) begin f_pop <= 1'b1; f_r <= f_r + 8'd1; end
		end else
			smp_cnt <= smp_cnt + 16'd1;
	end
	if (f_pop) begin s0 <= f_q[15:0]; s1 <= f_q[31:16]; end
	if (smp_per == 16'd0) begin s0 <= 16'sd0; s1 <= 16'sd0; end
	// timer 2 and the output compares
	if (per == 24'd0) cnt <= 24'd0;
	else if (cnt >= per - 24'd1) begin cnt <= 24'd0; d0 <= n0; d1 <= n1; end
	else cnt <= cnt + 24'd1;
	if (reset) begin per <= 24'd0; on0 <= 1'b0; on1 <= 1'b0; smp_per <= 16'd0; f_r <= f_w; lmode <= 1'b0; end
end

wire o0 = on0 && per != 24'd0 && cnt < d0;
wire o1 = on1 && per != 24'd0 && cnt < d1;

// PCM: the high clocks per window, signed, DC blocked
reg [10:0] win = 11'd0;
reg [10:0] h0 = 11'd0, h1 = 11'd0;
reg w_on0 = 1'b0, w_on1 = 1'b0;
reg signed [31:0] x0 = 0, x1 = 0, xp0 = 0, xp1 = 0, y0 = 0, y1 = 0;
reg step = 1'b0;
function signed [15:0] sat(input signed [31:0] v);
	sat = (v > 32'sd32767) ? 16'sh7fff : (v < -32'sd32768) ? 16'sh8000 : v[15:0];
endfunction
always @(posedge clk) begin
	step <= 1'b0;
	if (win == WIN - 1) begin
		win <= 11'd0;
		x0 <= smp_per != 16'd0 ? { {16{s0[15]}}, s0 } : lmode ? { {16{l0[15]}}, l0 } : w_on0 || o0 ? ($signed({ 21'd0, h0 }) * 2 - WIN) * GAIN : 32'sd0;
		x1 <= smp_per != 16'd0 ? { {16{s1[15]}}, s1 } : lmode ? { {16{l1[15]}}, l1 } : w_on1 || o1 ? ($signed({ 21'd0, h1 }) * 2 - WIN) * GAIN : 32'sd0;
		h0 <= { 10'd0, o0 }; h1 <= { 10'd0, o1 };
		w_on0 <= on0 && per != 24'd0; w_on1 <= on1 && per != 24'd0;
		step <= 1'b1;
	end else begin
		win <= win + 11'd1;
		h0 <= h0 + { 10'd0, o0 }; h1 <= h1 + { 10'd0, o1 };
		if (on0 && per != 24'd0) w_on0 <= 1'b1;
		if (on1 && per != 24'd0) w_on1 <= 1'b1;
	end
	if (step) begin
		// y = x - x' + y' - y' / 1024, y with 8 bits of fraction (else it stops decaying below 1024)
		y0 <= ((x0 - xp0) <<< 8) + y0 - (y0 >>> 10);
		y1 <= ((x1 - xp1) <<< 8) + y1 - (y1 >>> 10);
		xp0 <= x0; xp1 <= x1;
		pcm_r <= sat((((x0 - xp0) <<< 8) + y0 - (y0 >>> 10)) >>> 8);
		pcm_l <= sat((((x1 - xp1) <<< 8) + y1 - (y1 >>> 10)) >>> 8);
		pcm_t <= ~pcm_t;
	end
end

endmodule
