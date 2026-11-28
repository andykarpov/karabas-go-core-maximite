`timescale 1ns / 1ps
`default_nettype none
/*
 mm_video.v

 The picture of the Colour Maximite: 480x432, 8 colours from three bit planes in the SRAM, shown in the middle
 of 640x480 at 60 Hz (clk_pix 25 MHz, 800 x 525; x 80..559, y 24..455; the borders black). Syncs high active
 (the OSD overlay wants them so; the top makes them negative for HDMI) and always present, de the 640x480
 window. After doom_video.v (core-doom).

 The planes as the video of the original (Video.c of the Maximite: its T3 interrupt and SPI / DMA): per
 colour channel (red, green, blue) a buffer of 32-bit words, bit 31 = the left pixel, or none (black); two or
 three channels may share one buffer (the modes 1 and 2). vbase_* (clk_sys): { on, halfword address }.
 - Modes 1..3: 15 words per line, 432 lines; screen row y shows frame line (y + vscroll) mod 432.
 - Mode 4 (vmode4): 240x216: 9 words per line of which the first 8 are shown, the first 16 bits are the
   left border; every pixel and every line doubled (vscroll not used).
 - CLine (vcline { on, SRAM byte address }): a byte per screen row y (0..431): bits 2, 1, 0 let the red,
   green, blue channel show on that row (the scan line colours of the MODE command).
 The registers are taken at the fetch of each row; vscroll at the fetch of row 0 (a frame never changes
 its scroll half way). After a reset: the planes of Ф1 (R, G, B at 0, 25920, 51840 bytes, all on).

 Fetch: row y is fetched while row y - 1 is shown (screen row 23 + y): a toggle with y to clk_sys, which asks
 mm_sram for the CLine byte (one halfword) and the line of each channel that is on (30 halfwords, mode 4:
 16) into line buffer y & 1 (three block RAMs, one per channel); the channel enables of the row are kept
 per buffer. A halfword pair of a word: halfword 2w = bits 15..0, 2w + 1 = bits 31..16, so bit b of a line
 (b = x, mode 4: 16 + x / 2) is bit 15 - b[3:0] of halfword 2 * b[8:5] + !b[4].
 show = 0 (the CPU not running): black. Output: 3 clocks after the counters, with its syncs.
*/
module mm_video (
	input wire clk_sys,
	output reg vid_req = 1'b0,
	output reg [20:0] vid_adr = 21'd0,
	output reg [8:0] vid_len = 9'd30,
	input wire vid_we,
	input wire [8:0] vid_wa,
	input wire [15:0] vid_wd,
	input wire vid_busy,
	input wire [8:0] vscroll,                  // clk_sys
	input wire [21:0] vbase_r,                 // { on, halfword address } (clk_sys)
	input wire [21:0] vbase_g,
	input wire [21:0] vbase_b,
	input wire vmode4,
	input wire [22:0] vcline,                  // { on, SRAM byte address }
	input wire show,                           // clk_sys

	input wire clk_pix,
	output reg [23:0] rgb = 24'd0,
	output reg hs = 1'b0,
	output reg vs = 1'b0,
	output reg de = 1'b0
);

localparam H_TOTAL = 800, H_VIS = 640, H_SYNC0 = 656, H_SYNC1 = 752;
localparam V_TOTAL = 525, V_VIS = 480, V_SYNC0 = 490, V_SYNC1 = 492;
localparam H_PIC0 = 80, H_PIC1 = 560, V_PIC0 = 24, V_PIC1 = 456;
localparam LINES = 432;

// ------------------------------------------------------------------ counters (clk_pix)

reg [9:0] h = 10'd0, v = 10'd0;
reg req_t = 1'b0;                              // toggled for each row to fetch
reg [8:0] req_row = 9'd0;
always @(posedge clk_pix) begin
	if (h == H_TOTAL - 1) begin
		h <= 10'd0;
		v <= (v == V_TOTAL - 1) ? 10'd0 : v + 10'd1;
	end else
		h <= h + 10'd1;
	// the fetch of row y = v - 23 at the start of screen row 23 + y
	if (h == 10'd0 && v >= V_PIC0 - 1 && v < V_PIC1 - 1) begin
		req_row <= v - (V_PIC0 - 1);
		req_t <= ~req_t;
	end
end

// ------------------------------------------------------------------ fetch (clk_sys)

wire req_s;
kg_sync #(.W(1)) sync_req (.clk(clk_sys), .d(req_t), .q(req_s));
reg req_p = 1'b0;
reg buf_w = 1'b0;                              // the buffer of the row being fetched
// steps: 0 CLine byte, 1 red, 2 green, 3 blue, 4 idle
reg [2:0] step = 3'd4;
reg wait_busy = 1'b0;
reg [8:0] vs_frame = 9'd0;
reg [8:0] line = 9'd0;                         // the frame line of the row
reg m4 = 1'b0;
reg [21:0] vb_r = 22'd0, vb_g = 22'd0, vb_b = 22'd0;
reg [22:0] vcl = 23'd0;
reg [2:0] en_row = 3'd0;                       // channels on for the row being fetched
reg [2:0] en_buf0 = 3'd0, en_buf1 = 3'd0;      // per line buffer (read in clk_pix: stable while shown)
reg m4_buf0 = 1'b0, m4_buf1 = 1'b0;
wire [8:0] vs_clamp = (vscroll >= LINES) ? 9'd0 : vscroll;
wire [8:0] vs_now = (req_row == 9'd0) ? vs_clamp : vs_frame;
wire [9:0] sum = { 1'b0, vs_now } + { 1'b0, req_row };
wire [8:0] line_n = vmode4 ? { 1'b0, req_row[8:1] } : (sum >= LINES) ? sum - LINES : sum[8:0];
reg cl_odd = 1'b0;
reg [2:0] wstep = 3'd0;                        // the step of the halfwords coming in: the request's
// halfword address of the line of a channel: base + line * (m4 ? 18 : 30)
function [20:0] line_adr(input [21:0] vb, input [8:0] ln, input mode4);
	line_adr = vb[20:0] + (mode4 ? { 12'd0, ln } * 21'd18 : { 12'd0, ln } * 21'd30);
endfunction
always @(posedge clk_sys) begin
	req_p <= req_s;
	vid_req <= 1'b0;
	if (req_s != req_p) begin
		// req_row is stable: it changed with the toggle two clk_sys syncs ago
		buf_w <= req_row[0];
		vs_frame <= vs_now;
		line <= line_n;
		m4 <= vmode4;
		vb_r <= vbase_r; vb_g <= vbase_g; vb_b <= vbase_b;
		vcl <= vcline + { 14'd0, req_row };
		en_row <= { vbase_r[21], vbase_g[21], vbase_b[21] };
		step <= vcline[22] ? 3'd0 : 3'd1;
		wait_busy <= 1'b0;
	end else if (step != 3'd4 && !vid_req && !vid_busy) begin
		if (wait_busy) begin
			wait_busy <= 1'b0;
			step <= step + 3'd1;              // (step 0: the CLine byte went into en_row as it came, below)
		end else if (step == 3'd0) begin
			vid_req <= 1'b1; vid_len <= 9'd1; vid_adr <= vcl[21:1]; cl_odd <= vcl[0];
			wait_busy <= 1'b1;
		end else if ((step == 3'd1 && !en_row[2]) || (step == 3'd2 && !en_row[1]) || (step == 3'd3 && !en_row[0])) begin
			step <= step + 3'd1;              // the channel is off on this row: nothing to fetch
		end else begin
			vid_req <= 1'b1;
			vid_len <= m4 ? 9'd16 : 9'd30;
			vid_adr <= line_adr(step == 3'd1 ? vb_r : step == 3'd2 ? vb_g : vb_b, line, m4);
			wait_busy <= 1'b1;
		end
	end
	// the CLine byte of the row, in the clock its halfword comes (the end of the request is seen in the same
	// clock: a register of the byte would only be there a clock later, with the byte of the row before)
	if (vid_we && wstep == 3'd0)
		en_row <= en_row & (cl_odd ? vid_wd[10:8] : vid_wd[2:0]);
	if (step == 3'd4 && req_s == req_p) begin
		// the row is in: its enables and mode for the pixel side, per buffer
		if (buf_w) begin en_buf1 <= en_row; m4_buf1 <= m4; end
		else begin en_buf0 <= en_row; m4_buf0 <= m4; end
	end
end

always @(posedge clk_sys) if (vid_req) wstep <= step;

wire [15:0] lb_r, lb_g, lb_b;
reg [5:0] lb_ra = 6'd0;
kg_sdpram #(.DW(16), .AW(6)) lb_red (
	.clka(clk_sys), .wea(vid_we && wstep == 3'd1), .addra({ buf_w, vid_wa[4:0] }), .dina(vid_wd),
	.clkb(clk_pix), .enb(1'b1), .addrb(lb_ra), .doutb(lb_r));
kg_sdpram #(.DW(16), .AW(6)) lb_grn (
	.clka(clk_sys), .wea(vid_we && wstep == 3'd2), .addra({ buf_w, vid_wa[4:0] }), .dina(vid_wd),
	.clkb(clk_pix), .enb(1'b1), .addrb(lb_ra), .doutb(lb_g));
kg_sdpram #(.DW(16), .AW(6)) lb_blu (
	.clka(clk_sys), .wea(vid_we && wstep == 3'd3), .addra({ buf_w, vid_wa[4:0] }), .dina(vid_wd),
	.clkb(clk_pix), .enb(1'b1), .addrb(lb_ra), .doutb(lb_b));

wire show_p;
kg_sync #(.W(1)) sync_show (.clk(clk_pix), .d(show), .q(show_p));

// ------------------------------------------------------------------ pixels (clk_pix)

// edge n: the line buffer address of (h, v); n+1: the halfwords; n+2: out (syncs and de through 2 stages)
wire pic0 = h >= H_PIC0 && h < H_PIC1 && v >= V_PIC0 && v < V_PIC1;
wire [9:0] x = h - H_PIC0;
wire [9:0] y = v - V_PIC0;
wire m4_p = y[0] ? m4_buf1 : m4_buf0;
wire [8:0] b = m4_p ? 9'd16 + { 1'b0, x[8:1] } : x[8:0];
reg [1:0] pic = 2'd0, vis = 2'd0, hsd = 2'd0, vsd = 2'd0;
reg [3:0] bit0 = 4'd0, bit1 = 4'd0;
reg [2:0] en0 = 3'd0, en1 = 3'd0;
always @(posedge clk_pix) begin
	lb_ra <= { y[0], b[8:5], ~b[4] };
	bit0 <= 4'd15 - b[3:0];
	bit1 <= bit0;
	en0 <= y[0] ? en_buf1 : en_buf0;
	en1 <= en0;
	pic <= { pic[0], pic0 };
	vis <= { vis[0], h < H_VIS && v < V_VIS };
	hsd <= { hsd[0], h >= H_SYNC0 && h < H_SYNC1 };
	vsd <= { vsd[0], v >= V_SYNC0 && v < V_SYNC1 };
	rgb <= (pic[1] && show_p) ? { {8{en1[2] & lb_r[bit1]}}, {8{en1[1] & lb_g[bit1]}}, {8{en1[0] & lb_b[bit1]}} } : 24'd0;
	de <= vis[1];
	hs <= hsd[1];
	vs <= vsd[1];
end

endmodule
