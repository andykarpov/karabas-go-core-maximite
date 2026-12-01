`timescale 1ns / 1ps
`default_nettype none
/*
 mist_io.v

 Small parts of the MiST top of the Maximite (docs/PLAN.md Ф6), each its own module:
 - mist_kbd: the keys of user_io (key_strobe / key_pressed / key_extended / key_code: the PS/2 set 2 bytes of
   the IO controller without E0 / F0) back into the bytes of set 2 (E0, F0, the code) for the keyboard FIFO of
   mm_soc (Keyboard.c of the Maximite decodes them), a byte per clock; the typematic repeat of a PS/2 keyboard
   (500 ms, 12 per second: the IO controller sends a key once);
 - mist_uart: the console of the Maximite (USB serial port 0 on the Karabas) on UART_TX / UART_RX, 8N1, a
   FIFO of 256 bytes out; off: the output is taken and dropped (no waits), the input ignored (MiSTica has its
   audio in on UART_RX);
 - mist_sddac: a first order sigma-delta of a signed 16-bit sample (AUDIO_L / AUDIO_R).
*/

module mist_kbd #(
	parameter integer DELAY = 37500000,   // typematic delay: 500 ms at 75 MHz
	parameter integer RATE = 6250000      // typematic period: 83 ms (12 per second)
) (
	input wire clk,
	input wire key_strobe,
	input wire key_pressed,
	input wire key_extended,
	input wire [7:0] key_code,
	output reg [7:0] ps2_code = 8'd0,
	output reg ps2_wr = 1'b0
);
reg [1:0] n = 2'd0;                       // bytes still to send after this one
reg [7:0] b1 = 8'd0, b2 = 8'd0;
// typematic: the IO controller of the MiST sends a key once, a PS/2 keyboard repeats the make code of the last
// key pressed while it is held (Keyboard.c of the Maximite has no repeat of its own); not the modifier keys
reg held = 1'b0, held_ext = 1'b0;
reg [7:0] held_code = 8'd0;
reg [25:0] cnt = 26'd0;
// a key is taken into p_* and sent when the bytes before it are out (a key may come while a repeat sends E0 + code)
reg p_valid = 1'b0, p_pressed = 1'b0, p_ext = 1'b0;
reg [7:0] p_code = 8'd0;
wire modifier = (!p_ext && (p_code == 8'h12 || p_code == 8'h59 || p_code == 8'h14 || p_code == 8'h11 ||
                 p_code == 8'h58 || p_code == 8'h77 || p_code == 8'h7e)) ||
                (p_ext && (p_code == 8'h14 || p_code == 8'h11 || p_code == 8'h1f || p_code == 8'h27 ||
                 p_code == 8'h2f));
always @(posedge clk) begin
	ps2_wr <= 1'b0;
	if (cnt != 26'd0) cnt <= cnt - 26'd1;
	if (key_strobe) begin
		p_valid <= 1'b1; p_pressed <= key_pressed; p_ext <= key_extended; p_code <= key_code;
	end
	if (n != 2'd0) begin
		ps2_wr <= 1'b1;
		ps2_code <= b1;
		b1 <= b2;
		n <= n - 2'd1;
	end else if (p_valid) begin
		if (!key_strobe) p_valid <= 1'b0;
		ps2_wr <= 1'b1;
		if (p_pressed && !modifier) begin
			held <= 1'b1; held_ext <= p_ext; held_code <= p_code; cnt <= DELAY[25:0];
		end else if (!p_pressed && held && held_ext == p_ext && held_code == p_code)
			held <= 1'b0;
		if (p_ext) begin
			ps2_code <= 8'he0;
			if (!p_pressed) begin b1 <= 8'hf0; b2 <= p_code; n <= 2'd2; end
			else begin b1 <= p_code; n <= 2'd1; end
		end else if (!p_pressed) begin
			ps2_code <= 8'hf0; b1 <= p_code; n <= 2'd1;
		end else begin
			ps2_code <= p_code; n <= 2'd0;
		end
	end else if (held && cnt == 26'd0) begin
		ps2_wr <= 1'b1;                   // the make code again
		cnt <= RATE[25:0];
		if (held_ext) begin ps2_code <= 8'he0; b1 <= held_code; n <= 2'd1; end
		else ps2_code <= held_code;
	end
end
endmodule

module mist_uart #(
	parameter [15:0] DIV = 16'd651        // clocks per bit: 75 MHz / 115200
) (
	input wire clk,
	input wire enable,

	input wire [7:0] out_data,            // mm_soc con_out
	input wire out_wr,
	output wire out_full,
	output reg [7:0] in_data = 8'd0,      // mm_soc con_in
	output reg in_wr = 1'b0,

	output reg tx = 1'b1,
	input wire rx
);
// ---- out: FIFO + transmitter
reg [7:0] fifo [0:255];
reg [7:0] w = 8'd0, r = 8'd0;
wire empty = w == r;
wire full = (w + 8'd1) == r;
assign out_full = enable & full;
reg [7:0] q = 8'd0;
reg q_ok = 1'b0;                          // q holds fifo[r - 1]... taken
reg [15:0] t_cnt = 16'd0;
reg [3:0] t_bit = 4'd0;                   // 0 idle, 1 start, 2..9 data, 10 stop
reg [7:0] t_sh = 8'd0;
always @(posedge clk) begin
	if (out_wr && enable && !full) begin
		fifo[w] <= out_data;
		w <= w + 8'd1;
	end
	q <= fifo[r];
	q_ok <= !empty && t_bit == 4'd0 && !q_ok;
	if (!enable) begin
		r <= w;
		t_bit <= 4'd0;
		tx <= 1'b1;
		q_ok <= 1'b0;
	end else if (t_bit == 4'd0) begin
		if (q_ok) begin                   // q = fifo[r] read a clock ago (r unchanged since)
			t_sh <= q;
			r <= r + 8'd1;
			t_bit <= 4'd1;
			t_cnt <= 16'd0;
			tx <= 1'b0;
		end
	end else if (t_cnt == DIV - 16'd1) begin
		t_cnt <= 16'd0;
		t_bit <= t_bit == 4'd10 ? 4'd0 : t_bit + 4'd1;
		if (t_bit == 4'd10) tx <= 1'b1;
		else if (t_bit == 4'd9) tx <= 1'b1;            // the stop bit
		else begin tx <= t_sh[0]; t_sh <= { 1'b1, t_sh[7:1] }; end
	end else
		t_cnt <= t_cnt + 16'd1;
end

// ---- in: receiver (the middle of each bit)
reg [2:0] rx_s = 3'b111;
reg [15:0] r_cnt = 16'd0;
reg [3:0] r_bit = 4'd0;                   // 0 idle, 1 start, 2..9 data, 10 stop
reg [7:0] r_sh = 8'd0;
always @(posedge clk) begin
	rx_s <= { rx_s[1:0], rx };
	in_wr <= 1'b0;
	if (!enable)
		r_bit <= 4'd0;
	else if (r_bit == 4'd0) begin
		if (!rx_s[2]) begin r_bit <= 4'd1; r_cnt <= { 1'b0, DIV[15:1] }; end
	end else if (r_cnt == DIV - 16'd1) begin
		r_cnt <= 16'd0;
		if (r_bit == 4'd1) r_bit <= rx_s[2] ? 4'd0 : 4'd2;    // a glitch: no start bit
		else if (r_bit == 4'd10) begin
			r_bit <= 4'd0;
			if (rx_s[2]) begin in_data <= r_sh; in_wr <= 1'b1; end
		end else begin
			r_sh <= { rx_s[2], r_sh[7:1] };
			r_bit <= r_bit + 4'd1;
		end
	end else
		r_cnt <= r_cnt + 16'd1;
end
endmodule

module mist_sddac (
	input wire clk,
	input wire signed [15:0] pcm,
	output reg out = 1'b0
);
reg [16:0] acc = 17'd0;
always @(posedge clk) begin
	acc <= { 1'b0, acc[15:0] } + { 1'b0, ~pcm[15], pcm[14:0] };
	out <= acc[16];
end
endmodule
