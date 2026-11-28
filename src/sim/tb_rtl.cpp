// Ф1 Verilator testbench of the SoC RTL (mm_tb.v = src/rtl/mm_soc.v + mm_video.v; from core-doom tb_rtl.cpp):
// the board firmware (build/hw/mmb-hw.bin) preloaded into the SDRAM model at 0 (the loader of the .kg is
// not run), console bytes from a file (--stdin) through the port 0 input, a line after each prompt "> ",
// console output printed. C++ models
// of the board memories at the pins:
//   SDRAM: commands at the rising edge (ACTIVE / READ / WRITE / PRECHARGE / REFRESH / MODE, A10 auto
//     precharge), CAS latency 2 (the data of a READ at edge k are on DQ between edges k+2 and k+3),
//     DQM on writes; checks: a READ / WRITE to a bank without its row open, tRCD < 2, tRP < 2, refresh
//     interval > 7.8 us.
//   SRAM: asynchronous: MD_I after edge k = the halfword at the MA of edge k-1, a write while /WE is low.
// Video: clk_pix = clk_sys / 3 (25 / 75 MHz); the picture of the last whole frame (640x480 de window) is
// written to --shot as a PPM; the syncs are checked (800 x 525 per frame).
//
// usage: tb_rtl <mmb-hw.bin> [--stdin file] [--ps2 "hex ..."] [--max Mcycles] [--shot f.ppm] [--frames N: stop after N
//        whole frames without console output once the input is used up]
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <algorithm>
#include "Vmm_tb.h"
#include "verilated.h"

static const uint32_t SRAM_SIZE = 4u << 20, SDRAM_SIZE = 32u << 20;
static std::vector<uint8_t> sram(SRAM_SIZE), sdram(SDRAM_SIZE);

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s mmb-hw.bin [--stdin f] [--max Mcycles] [--shot f.ppm] [--frames N]\n", argv[0]); return 2; }
    int stop_frames = 2;
    uint64_t max_cycles = 100ull * 1000 * 1000;
    const char *in_path = 0, *shot = 0, *ps2_hex = 0;
    for (int i = 2; i < argc; i++) {
        if (!strcmp(argv[i], "--frames")) stop_frames = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--max")) max_cycles = strtoull(argv[++i], 0, 10) * 1000000ull;
        else if (!strcmp(argv[i], "--stdin")) in_path = argv[++i];
        else if (!strcmp(argv[i], "--shot")) shot = argv[++i];
        else if (!strcmp(argv[i], "--ps2")) ps2_hex = argv[++i];
    }
    // --ps2 "hex bytes": keyboard bytes (set 2) sent after the first prompt once the console input is used up, one every 20000 clocks
    std::vector<uint8_t> ps2;
    if (ps2_hex) { char *e = (char *)ps2_hex; while (*e) { long v = strtol(e, &e, 16); ps2.push_back((uint8_t)v); while (*e == ' ' || *e == ',') e++; } }
    size_t ps2_pos = 0; int ps2_wait = 0;
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror(argv[1]); return 2; }
    size_t n = fread(sdram.data(), 1, 16u << 20, f);
    fclose(f);
    std::string input;
    if (in_path) { FILE *q = fopen(in_path, "rb"); if (!q) { perror(in_path); return 2; } int c; while ((c = fgetc(q)) != EOF) input += (char)c; fclose(q); }
    size_t in_pos = 0;
    bool prompt = false; int last_out = 0;   // a prompt "> " seen: the next input line (or the keyboard) may go
    fprintf(stderr, "loaded %zu bytes, input %zu bytes\n", n, input.size());

    Verilated::commandArgs(argc, argv);
    Vmm_tb *t = new Vmm_tb;
    t->reset = 1;
    t->con_in_data = 0; t->con_in_wr = 0; t->ps2_code = 0; t->ps2_wr = 0;
    t->sdr_dq_i = 0; t->MD_I = 0;

    // SDRAM model state
    bool open[4] = {false, false, false, false};
    uint32_t row[4] = {0, 0, 0, 0};
    int64_t act_at[4] = {-100, -100, -100, -100}, pre_at[4] = {-100, -100, -100, -100};
    struct Rd { int64_t at; uint32_t addr; };
    std::vector<Rd> rd;
    int64_t last_ref = 0;
    int errors = 0, sync_err = 0;
    uint32_t prev_ma = 0;
    uint64_t cyc = 0;
    // video capture (clk_pix)
    std::vector<uint8_t> pic(640 * 480 * 3), last_pic;
    int px = 0, py = 0, hcnt = 0, vlines = 0, frames = 0, frames_after_input = 0;
    bool prev_hs = false, prev_vs = false, prev_de = false;
    auto err = [&](const char *m, int b) {
        if (errors++ < 20) fprintf(stderr, "SDRAM %s bank %d at cycle %llu\n", m, b, (unsigned long long)cyc);
    };

    for (int i = 0; i < 16; i++) { t->clk_sys = 0; t->clk_pix = 0; t->eval(); t->clk_sys = 1; t->eval(); }
    t->reset = 0;
    bool done = false;
    int input_wait = 0;
    while (!done && cyc < max_cycles) {
        t->sdr_dq_i = 0xdead;
        for (auto &r : rd) if (cyc == (uint64_t)r.at + 2) { uint16_t v; memcpy(&v, &sdram[r.addr * 2], 2); t->sdr_dq_i = v; }
        // console input: a byte every 2000 clocks while the soc takes them (as the mcu port would)
        t->con_in_wr = 0;
        // a line per prompt (the Maximite empties its input queue at the prompt)
        if (prompt && in_pos < input.size() && ++input_wait >= 2000 && t->con_in_ready) {
            input_wait = 0; t->con_in_data = (uint8_t)input[in_pos++]; t->con_in_wr = 1;
            if (t->con_in_data == '\r' || t->con_in_data == '\n') prompt = false;
        }
        t->ps2_wr = 0;
        if (prompt && in_pos >= input.size() && ps2_pos < ps2.size() && ++ps2_wait >= 20000) {
            ps2_wait = 0; t->ps2_code = ps2[ps2_pos++]; t->ps2_wr = 1; frames_after_input = 0;
        }
        bool pix_edge = (cyc % 3) == 0;
        t->clk_sys = 0; if (pix_edge) t->clk_pix = 0; t->eval();
        t->clk_sys = 1; if (pix_edge) t->clk_pix = 1; t->eval();
        cyc++;
        if (t->con_out_wr) {
            putchar(t->con_out_data); fflush(stdout); frames_after_input = 0;
            if (last_out == '>' && t->con_out_data == ' ') prompt = true;
            last_out = t->con_out_data;
        }
        // outputs after edge cyc (registered): the command the SDRAM takes at this edge
        uint8_t c = (t->sdr_ras_n << 2) | (t->sdr_cas_n << 1) | t->sdr_we_n;
        int b = t->sdr_ba;
        uint32_t a = t->sdr_a;
        int64_t k = (int64_t)cyc;
        switch (c) {
        case 3: // ACTIVE
            if (open[b]) err("ACTIVE to an open bank", b);
            if (k - pre_at[b] < 2) err("tRP", b);
            open[b] = true; row[b] = a; act_at[b] = k; break;
        case 5: case 4: { // READ / WRITE
            if (!open[b]) { err("READ/WRITE to a closed bank", b); break; }
            if (k - act_at[b] < 2) err("tRCD", b);
            uint32_t addr = ((uint32_t)b << 22) | (row[b] << 9) | (a & 0x1ff);   // halfword
            if (c == 5) rd.push_back({k, addr});
            else {
                uint16_t v = t->sdr_dq_o;
                if (t->sdr_dq_oe_n != 0) err("WRITE without DQ driven", b);
                if (!(t->sdr_dqm & 1)) sdram[addr * 2] = v & 0xff;
                if (!(t->sdr_dqm & 2)) sdram[addr * 2 + 1] = v >> 8;
            }
            if (a & 0x400) { open[b] = false; pre_at[b] = k + 1; }
            break;
        }
        case 2: // PRECHARGE
            if (a & 0x400) { for (int i = 0; i < 4; i++) { open[i] = false; pre_at[i] = k; } }
            else { open[b] = false; pre_at[b] = k; }
            break;
        case 1: // REFRESH
            for (int i = 0; i < 4; i++) if (open[i]) err("REFRESH with a bank open", i);
            if (last_ref && k - last_ref > 585 + 600) err("refresh interval", 0);
            last_ref = k; break;
        default: break;
        }
        rd.erase(std::remove_if(rd.begin(), rd.end(), [&](const Rd &r) { return k > r.at + 3; }), rd.end());

        // SRAM: a write lane while /WE is low; MD_I = the halfword at the MA of the previous edge
        uint32_t ma = t->MA & 0x1fffff;
        if (!(t->MWR_N & 1) && !(t->MD_OE_N & 0xff)) sram[ma * 2] = t->MD_O & 0xff;
        if (!(t->MWR_N & 2) && !(t->MD_OE_N & 0xff00)) sram[ma * 2 + 1] = t->MD_O >> 8;
        { uint16_t v; memcpy(&v, &sram[prev_ma * 2], 2); t->MD_I = v; }
        prev_ma = ma;

        if (pix_edge) {
            // one pixel per clk_pix: de window -> the picture; frames counted at the falling edge of vs
            bool hs = t->hs, vs = t->vs, de = t->de;
            if (de) {
                if (!prev_de) px = 0;
                if (px < 640 && py < 480) { uint32_t c = t->rgb; uint8_t *p = &pic[(py * 640 + px) * 3]; p[0] = c >> 16; p[1] = c >> 8; p[2] = c; }
                px++;
            } else if (prev_de) py++;
            hcnt++;
            if (hs && !prev_hs) {
                if (vlines > 0 && hcnt != 800 && sync_err++ < 5) fprintf(stderr, "line of %d clocks\n", hcnt);
                hcnt = 0; vlines++;
            }
            if (vs && !prev_vs) {
                if (frames > 0 && vlines != 525 && sync_err++ < 5) fprintf(stderr, "frame of %d lines\n", vlines);
                if (frames > 0 && py == 480) last_pic = pic;
                frames++; vlines = 0; py = 0;
                if (in_pos >= input.size() && ps2_pos >= ps2.size() && ++frames_after_input > stop_frames) done = true;
            }
            prev_hs = hs; prev_vs = vs; prev_de = de;
        }
        if (t->dbg_exit & 0x100) { printf("EXIT %d\n", t->dbg_exit & 0xff); done = true; }
    }
    if (shot && !last_pic.empty()) {
        FILE *pp = fopen(shot, "wb");
        fprintf(pp, "P6 640 480 255\n");
        fwrite(last_pic.data(), 1, last_pic.size(), pp);
        fclose(pp);
    }
    printf("\nEND cycles %llu frames %d sdram errors %d sync errors %d input %zu/%zu\n", (unsigned long long)cyc, frames, errors, sync_err, in_pos, input.size());
    t->final();
    delete t;
    return (errors || sync_err) ? 1 : 0;
}
