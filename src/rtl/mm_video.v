`timescale 1ns / 1ps
`default_nettype none
/*
 mm_video.v

 The picture of the Colour Maximite: 480x432, 8 colours, three bit planes in the SRAM as the original keeps
 them (red, green, blue; 15 words of 32 bits per line, bit 31 = the left pixel; plane p at halfword address
 FB_HW + p * PLANE_HW), shown in the middle of 640x480 at 60 Hz (clk_pix 25 MHz, 800 x 525; x 80..559,
 y 24..455; the borders black). Syncs high active (the OSD overlay wants them so; the top makes them
 negative for HDMI) and always present, de the 640x480 window. After doom_video.v (core-doom).

 Hardware scroll: screen row y shows the frame line (y + vscroll) mod 432; vscroll (clk_sys) is taken
 at the fetch of row 0, so a frame never changes its scroll half way.

 Fetch: row y (screen row 24 + y) is fetched while row 23 + y is shown: a toggle with y to clk_sys, which
 asks mm_sram for the three planes of the line one after the other (30 halfwords each, the vid_* port)
 into line buffer y & 1 (three block RAMs, one per plane). A halfword pair of a word: halfword 2w = bits
 15..0, 2w + 1 = bits 31..16, so pixel x is bit 15 - x[3:0] of halfword 2 * x[8:5] + !x[4].
 show = 0 (the CPU not running): black. Output: 3 clocks after the counters, with its syncs.
*/
module mm_video #(
	parameter [20:0] FB_HW = 21'h000000,
	parameter [20:0] PLANE_HW = 21'd12960      // 25920 bytes
) (
	input wire clk_sys,
	output reg vid_req = 1'b0,
	output reg [20:0] vid_adr = 21'd0,
	output wire [8:0] vid_len,
	input wire vid_we,
	input wire [8:0] vid_wa,
	input wire [15:0] vid_wd,
	input wire vid_busy,
	input wire [8:0] vscroll,                  // clk_sys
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

assign vid_len = 9'd30;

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
reg [1:0] plane = 2'd3;                        // the plane being fetched; 3 = idle
reg [8:0] vs_frame = 9'd0;                     // vscroll of this frame (taken at row 0)
reg wait_busy = 1'b0;
reg [20:0] line_hw = 21'd0;                    // halfword address of the frame line in plane 0
wire [8:0] vs_clamp = (vscroll >= LINES) ? 9'd0 : vscroll;
wire [8:0] vs_now = (req_row == 9'd0) ? vs_clamp : vs_frame;
wire [9:0] sum = { 1'b0, vs_now } + { 1'b0, req_row };
wire [8:0] line = (sum >= LINES) ? sum - LINES : sum[8:0];
always @(posedge clk_sys) begin
	req_p <= req_s;
	vid_req <= 1'b0;
	if (req_s != req_p) begin
		// req_row is stable: it changed with the toggle two clk_sys syncs ago
		buf_w <= req_row[0];
		vs_frame <= vs_now;
		line_hw <= FB_HW + { 12'd0, line } * 21'd30;
		plane <= 2'd0;
		wait_busy <= 1'b0;
	end else if (plane != 2'd3 && !vid_req && !vid_busy) begin
		if (wait_busy) begin
			// the plane is in: the next one
			wait_busy <= 1'b0;
			plane <= (plane == 2'd2) ? 2'd3 : plane + 2'd1;
		end else begin
			vid_req <= 1'b1;
			vid_adr <= line_hw + (plane == 2'd0 ? 21'd0 : plane == 2'd1 ? PLANE_HW : PLANE_HW + PLANE_HW);
			wait_busy <= 1'b1;
		end
	end
end

// the plane of the halfwords coming in: the request's (kept until the next one)
reg [1:0] wplane = 2'd0;
always @(posedge clk_sys) if (vid_req) wplane <= plane;

wire [15:0] lb_r, lb_g, lb_b;
reg [5:0] lb_ra = 6'd0;
kg_sdpram #(.DW(16), .AW(6)) lb_red (
	.clka(clk_sys), .wea(vid_we && wplane == 2'd0), .addra({ buf_w, vid_wa[4:0] }), .dina(vid_wd),
	.clkb(clk_pix), .enb(1'b1), .addrb(lb_ra), .doutb(lb_r));
kg_sdpram #(.DW(16), .AW(6)) lb_grn (
	.clka(clk_sys), .wea(vid_we && wplane == 2'd1), .addra({ buf_w, vid_wa[4:0] }), .dina(vid_wd),
	.clkb(clk_pix), .enb(1'b1), .addrb(lb_ra), .doutb(lb_g));
kg_sdpram #(.DW(16), .AW(6)) lb_blu (
	.clka(clk_sys), .wea(vid_we && wplane == 2'd2), .addra({ buf_w, vid_wa[4:0] }), .dina(vid_wd),
	.clkb(clk_pix), .enb(1'b1), .addrb(lb_ra), .doutb(lb_b));

wire show_p;
kg_sync #(.W(1)) sync_show (.clk(clk_pix), .d(show), .q(show_p));

// ------------------------------------------------------------------ pixels (clk_pix)

// edge n: the line buffer address of (h, v); n+1: the halfwords; n+2: out (syncs and de through 2 stages)
wire pic0 = h >= H_PIC0 && h < H_PIC1 && v >= V_PIC0 && v < V_PIC1;
wire [9:0] x = h - H_PIC0;
wire [9:0] y = v - V_PIC0;
reg [1:0] pic = 2'd0, vis = 2'd0, hsd = 2'd0, vsd = 2'd0;
reg [3:0] bit0 = 4'd0, bit1 = 4'd0;
always @(posedge clk_pix) begin
	lb_ra <= { y[0], x[8:5], ~x[4] };
	bit0 <= 4'd15 - x[3:0];
	bit1 <= bit0;
	pic <= { pic[0], pic0 };
	vis <= { vis[0], h < H_VIS && v < V_VIS };
	hsd <= { hsd[0], h >= H_SYNC0 && h < H_SYNC1 };
	vsd <= { vsd[0], v >= V_SYNC0 && v < V_SYNC1 };
	rgb <= (pic[1] && show_p) ? { {8{lb_r[bit1]}}, {8{lb_g[bit1]}}, {8{lb_b[bit1]}} } : 24'd0;
	de <= vis[1];
	hs <= hsd[1];
	vs <= vsd[1];
end

endmodule
