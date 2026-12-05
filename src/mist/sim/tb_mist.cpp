// Ф6 Verilator testbench of the MiST top (mist_tb.v = src/mist/maximite_mist.v with the real user_io / data_io /
// mist_video of mist-modules). The IO controller of the MiST is a C++ SPI master that sends what the firmware
// (mist-devel/mist-firmware user_io.c / data_io.c) sends, in its byte order:
//   - at the start: status bit 0 (UIO_SET_STATUS 0x15 + UIO_SET_STATUS2 0x1e, 8 bytes LSB first: reset), the time
//     (UIO_SET_RTC 0x22: sec min hour date month year weekday flag, BCD), the ROM (data_io: DIO_FILE_INDEX 0x55 0,
//     DIO_FILE_TX 0x53 0xff, DIO_FILE_TX_DAT 0x54 + 512 bytes a transfer, DIO_FILE_TX 0x53 0x00), the images
//     (UIO_SET_SDINFO 0x1d: size 16 bytes LE, UIO_SET_SDSTAT 0x1c slot), then status 0 (or bit 1: the serial
//     console on);
//   - then the SD poll: UIO_GET_SDSTAT 0x16 (cmd, drive, lba BE), as the released firmware (250908 / 260409):
//     only the cmd signatures 0x5x / 0x6x are served (0x8x + a count byte: firmware after 2026-06, unreleased:
//     an error here), a write only with the SDHC bit (2) of cmd; a read: UIO_SD_ACK 0x23 drive,
//     UIO_SECTOR_RD 0x17 + 512 bytes; a write: UIO_SD_ACK, UIO_SECTOR_WR 0x18 + 512 bytes read;
//   - keys (--kbd text): UIO_KEYBOARD 0x05 + the set 2 bytes of one key (make, then E0 / F0 break).
//   SPI: mode 0, SCK 4 clk_sys a bit (18.75 MHz), CONF_DATA0 (user_io) / SPI_SS2 (data_io) low around a command.
// The console of the Maximite on UART_RX / UART_TX (115200 8N1) with --serial: a line per prompt as tb_rtl.
// SDRAM pin model, frame capture and checks as src/sim/tb_rtl.cpp (from the VGA pins: 6 bits a colour, DE).
// The ROM in the SDRAM model is compared with the file after the load.
//
// TB_DBG=1: the CPU start, the console bytes and the PC every 5M clocks on stderr.
// usage: tb_mist <mmb.bin> [--serial] [--stdin f] [--kbd text] [--max Mcycles] [--shot f.ppm] [--frames N]
//                [--sd img] [--drivea img]
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <deque>
#include <functional>
#include <algorithm>
#include "Vmist_tb.h"
#include "verilated.h"

static const uint32_t SDRAM_SIZE = 32u << 20;
static std::vector<uint8_t> sdram(SDRAM_SIZE);

struct Xfer {                             // one SPI command (select low around it)
    int ss;                               // 0 user_io (CONF_DATA0), 1 data_io (SPI_SS2)
    std::vector<uint8_t> out;
    std::function<void(const std::vector<uint8_t> &)> done;   // the bytes read back (one per byte out)
};

// PS/2 set 2 make codes of the keys --kbd uses (US layout); shift: 0x12
static int ps2_code(char c, bool &shift) {
    static const char *letters = "abcdefghijklmnopqrstuvwxyz";
    static const uint8_t lc[26] = { 0x1c, 0x32, 0x21, 0x23, 0x24, 0x2b, 0x34, 0x33, 0x43, 0x3b, 0x42, 0x4b, 0x3a,
                                    0x31, 0x44, 0x4d, 0x15, 0x2d, 0x1b, 0x2c, 0x3c, 0x2a, 0x1d, 0x22, 0x35, 0x1a };
    static const uint8_t dg[10] = { 0x45, 0x16, 0x1e, 0x26, 0x25, 0x2e, 0x36, 0x3d, 0x3e, 0x46 };
    shift = false;
    if (const char *p = strchr(letters, c)) return lc[p - letters];
    if (c >= '0' && c <= '9') return dg[c - '0'];
    switch (c) {
    case ' ': return 0x29; case '\r': case '\n': return 0x5a; case ',': return 0x41; case '.': return 0x49;
    case '=': return 0x55; case '-': return 0x4e;
    case '*': shift = true; return 0x3e; case '"': shift = true; return 0x52; case '(': shift = true; return 0x46;
    case ')': shift = true; return 0x45; case '+': shift = true; return 0x55; case ':': shift = true; return 0x4c;
    }
    return -1;
}

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s mmb.bin [--serial] [--stdin f] [--kbd text] [--max Mcycles] [--shot f.ppm] [--frames N] [--sd img] [--drivea img]\n", argv[0]); return 2; }
    int stop_frames = 2;
    uint64_t max_cycles = 100ull * 1000 * 1000;
    const char *in_path = 0, *shot = 0, *kbd = 0, *img_path[2] = { 0, 0 };
    bool serial = false;
    for (int i = 2; i < argc; i++) {
        if (!strcmp(argv[i], "--frames")) stop_frames = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--max")) max_cycles = strtoull(argv[++i], 0, 10) * 1000000ull;
        else if (!strcmp(argv[i], "--stdin")) in_path = argv[++i];
        else if (!strcmp(argv[i], "--shot")) shot = argv[++i];
        else if (!strcmp(argv[i], "--kbd")) kbd = argv[++i];
        else if (!strcmp(argv[i], "--serial")) serial = true;
        else if (!strcmp(argv[i], "--sd")) img_path[0] = argv[++i];
        else if (!strcmp(argv[i], "--drivea")) img_path[1] = argv[++i];
    }
    std::vector<uint8_t> rom;
    { FILE *f = fopen(argv[1], "rb"); if (!f) { perror(argv[1]); return 2; } int c; while ((c = fgetc(f)) != EOF) rom.push_back((uint8_t)c); fclose(f); }
    FILE *img[2] = { 0, 0 };
    uint64_t img_bytes[2] = { 0, 0 };
    for (int s = 0; s < 2; s++) if (img_path[s]) {
        img[s] = fopen(img_path[s], "r+b");
        if (!img[s]) { perror(img_path[s]); return 2; }
        fseek(img[s], 0, SEEK_END); img_bytes[s] = (uint64_t)ftell(img[s]);
    }
    std::string input;
    if (in_path) { FILE *q = fopen(in_path, "rb"); if (!q) { perror(in_path); return 2; } int c; while ((c = fgetc(q)) != EOF) input += (char)c; fclose(q); }
    fprintf(stderr, "rom %zu bytes, input %zu bytes\n", rom.size(), input.size());

    // ---------------------------------------------------------------- the IO controller
    std::deque<Xfer> q;
    auto uio = [&](std::vector<uint8_t> b, std::function<void(const std::vector<uint8_t> &)> d = nullptr) { q.push_back({0, b, d}); };
    auto dio = [&](std::vector<uint8_t> b) { q.push_back({1, b, nullptr}); };
    auto set_status = [&](uint64_t st) {
        uio({ 0x15, (uint8_t)st });
        std::vector<uint8_t> b = { 0x1e }; for (int i = 0; i < 8; i++) b.push_back((uint8_t)(st >> (8 * i))); uio(b);
    };
    set_status(1);
    uio({ 0x22, 0x56, 0x34, 0x12, 0x28, 0x11, 0x26, 0x00, 0x40 });     // 12:34:56 28-11-26 (as tb_rtl / iss --rtc)
    dio({ 0x55, 0x00 });
    dio({ 0x53, 0xff });
    for (size_t o = 0; o < rom.size(); o += 512) {
        std::vector<uint8_t> b = { 0x54 };
        b.insert(b.end(), rom.begin() + o, rom.begin() + std::min(rom.size(), o + 512));
        dio(b);
    }
    dio({ 0x53, 0x00 });
    for (int s = 0; s < 2; s++) if (img[s]) {
        std::vector<uint8_t> b = { 0x1d }; for (int i = 0; i < 16; i++) b.push_back(i < 8 ? (uint8_t)(img_bytes[s] >> (8 * i)) : 0); uio(b);
        uio({ 0x1c, (uint8_t)s });
    }
    bool rom_checked = false;
    set_status(serial ? 2 : 0);

    int n_rd = 0, n_wr = 0;
    auto sd_poll = [&]() {
        uio({ 0x16, 0, 0, 0, 0, 0, 0 }, [&](const std::vector<uint8_t> &r) {
            uint8_t c = r[1], drv = r[2] & 3;
            uint32_t lba = ((uint32_t)r[3] << 24) | ((uint32_t)r[4] << 16) | ((uint32_t)r[5] << 8) | r[6];
            if ((c & 0xf0) != 0x50 && (c & 0xf0) != 0x60) {   // the released firmware ignores the request
                fprintf(stderr, "SD status 0x%02x: not served by the released MiST firmware\n", c); exit(1);
            }
            if (!(c & 3) || ((c & 3) == 2 && !(c & 4))) return;
            // next (before anything queued): the ack, then the sector
            if ((c & 3) == 1) {                           // read: the sector to the core
                std::vector<uint8_t> b = { 0x17 }, s(512, 0);
                if (img[drv] && (uint64_t)lba * 512 < img_bytes[drv]) { fseek(img[drv], (long)lba * 512, SEEK_SET); if (fread(s.data(), 1, 512, img[drv]) != 512) {} }
                b.insert(b.end(), s.begin(), s.end()); n_rd++;
                q.push_front({0, b, nullptr});
            } else {                                      // write: the sector from the core
                std::vector<uint8_t> b(513, 0); b[0] = 0x18; n_wr++;
                q.push_front({0, b, [&, drv, lba](const std::vector<uint8_t> &w) {
                    if (img[drv] && (uint64_t)lba * 512 < img_bytes[drv]) { fseek(img[drv], (long)lba * 512, SEEK_SET); fwrite(&w[1], 1, 512, img[drv]); fflush(img[drv]); }
                }});
            }
            q.push_front({0, { 0x23, drv }, nullptr});
        });
    };
    // keys: one transfer per make / break
    std::deque<std::vector<uint8_t>> keys;
    if (kbd) for (const char *p = kbd; *p; p++) {
        char c = *p == '\\' && p[1] == 'r' ? (p++, '\r') : *p;
        bool sh; int k = ps2_code(c, sh);
        if (k < 0) { fprintf(stderr, "no key for '%c'\n", c); return 2; }
        if (sh) keys.push_back({ 0x05, 0x12 });
        keys.push_back({ 0x05, (uint8_t)k });
        keys.push_back({ 0x05, 0xf0, (uint8_t)k });
        if (sh) keys.push_back({ 0x05, 0xf0, 0x12 });
    }

    // SPI master state
    int sp_state = 0, sp_cnt = 0, sp_byte = 0, sp_bit = 0;
    Xfer cur; std::vector<uint8_t> rx;
    uint8_t rx_b = 0;

    Verilated::commandArgs(argc, argv);
    Vmist_tb *t = new Vmist_tb;
    t->spi_sck = 0; t->spi_mosi = 0; t->spi_ss2 = 1; t->spi_ss3 = 1; t->spi_ss4 = 1; t->conf_data0 = 1;
    t->uart_rx = 1; t->sdr_dq_i = 0;

    // SDRAM model state (tb_rtl.cpp)
    bool open[4] = {false, false, false, false};
    uint32_t row[4] = {0, 0, 0, 0};
    int64_t act_at[4] = {-100, -100, -100, -100}, pre_at[4] = {-100, -100, -100, -100};
    struct Rd { int64_t at; uint32_t addr; };
    std::vector<Rd> rd;
    int64_t last_ref = 0;
    int errors = 0, sync_err = 0;
    uint64_t cyc = 0;
    auto err = [&](const char *m, int b) { if (errors++ < 20) fprintf(stderr, "SDRAM %s bank %d at cycle %llu\n", m, b, (unsigned long long)cyc); };
    // video capture
    std::vector<uint8_t> pic(640 * 480 * 3), last_pic;
    int px = 0, py = 0, hcnt = 0, vlines = 0, frames = 0, frames_after_input = 0;
    bool prev_hs = false, prev_vs = false, prev_de = false;
    // console on the UART
    const int BIT = 651;
    size_t in_pos = 0; bool prompt = false, line_start = true; int input_wait = 0, last_out = 0;
    int tx_cnt = -1, tx_bit = 0; uint8_t tx_sh = 0;       // the testbench sending (uart_rx)
    int rx_cnt = -1, rx_bit = 0; uint8_t rx_sh = 0;       // the testbench receiving (uart_tx)
    int key_wait = 0, poll_wait = 0;
    uint64_t run_at = 0;
    bool done = false;
    int tx_edges = 0, prev_tx = 1, led_edges = 0, prev_led = -1;

    while (!done && cyc < max_cycles) {
        // ---- SPI master (changes before the edge)
        switch (sp_state) {
        case 0:
            if (!q.empty() && sp_cnt-- <= 0) {
                cur = q.front(); q.pop_front(); rx.clear(); sp_byte = 0; sp_bit = 7;
                if (cur.ss == 0) t->conf_data0 = 0; else t->spi_ss2 = 0;
                sp_state = 1; sp_cnt = 4;
            }
            break;
        case 1: if (--sp_cnt <= 0) { t->spi_mosi = (cur.out[sp_byte] >> sp_bit) & 1; t->spi_sck = 0; sp_state = 2; sp_cnt = 2; } break;
        case 2:
            if (--sp_cnt <= 0) {
                rx_b = (uint8_t)((rx_b << 1) | (t->spi_miso & 1));
                t->spi_sck = 1; sp_state = 3; sp_cnt = 2;
            }
            break;
        case 3:
            if (--sp_cnt <= 0) {
                t->spi_sck = 0;
                if (sp_bit-- == 0) {
                    rx.push_back(rx_b); sp_bit = 7;
                    if (++sp_byte == (int)cur.out.size()) { sp_state = 4; sp_cnt = 4; break; }
                }
                t->spi_mosi = (cur.out[sp_byte] >> sp_bit) & 1; sp_state = 2; sp_cnt = 2;
            }
            break;
        case 4:
            if (--sp_cnt <= 0) {
                t->conf_data0 = 1; t->spi_ss2 = 1; sp_state = 0; sp_cnt = 16;
                if (cur.done) cur.done(rx);
            }
            break;
        }
        if (q.empty() && sp_state == 0 && !run_at) run_at = cyc;     // the start sequence sent
        if (run_at && !rom_checked) {
            rom_checked = true;
            size_t bad = 0; for (size_t i = 0; i < rom.size(); i++) if (sdram[i] != rom[i]) { if (bad < 12) fprintf(stderr, "  rom %06zx: %02x, sdram %02x\n", i, rom[i], sdram[i]); bad++; }
            fprintf(stderr, "ROM in the SDRAM: %s (%zu bytes differ), loaded by cycle %llu\n", bad ? "DIFFERS" : "ok", bad, (unsigned long long)cyc);
            if (bad) errors++;
        }
        if (run_at && q.empty() && sp_state == 0 && ++poll_wait >= 3000) { poll_wait = 0; sd_poll(); }
        if (run_at && prompt && in_pos >= input.size() && !keys.empty() && q.empty() && sp_state == 0 && ++key_wait >= 20000) {
            key_wait = 0; uio(keys.front()); keys.pop_front(); frames_after_input = 0;
        }

        // ---- UART: the testbench sends a byte of the input line (a line per prompt)
        if (tx_cnt < 0 && prompt && in_pos < input.size() && ++input_wait >= (line_start ? 1500000 : 2000)) {
            line_start = false; input_wait = 0;
            tx_sh = (uint8_t)input[in_pos++]; tx_cnt = 0; tx_bit = 0;
            if (tx_sh == '\r' || tx_sh == '\n') prompt = false;
        }
        if (tx_cnt >= 0) {
            t->uart_rx = tx_bit == 0 ? 0 : tx_bit <= 8 ? (tx_sh >> (tx_bit - 1)) & 1 : 1;
            if (++tx_cnt == BIT) { tx_cnt = 0; if (++tx_bit == 10) { tx_cnt = -1; t->uart_rx = 1; } }
        }

        // ---- SDRAM read data
        t->sdr_dq_i = 0xdead;
        for (auto &r : rd) if (cyc == (uint64_t)r.at + 2) { uint16_t v; memcpy(&v, &sdram[r.addr * 2], 2); t->sdr_dq_i = v; }

        bool pix_edge = (cyc % 3) == 0;
        t->clk_sys = 0; if (pix_edge) t->clk_pix = 0; t->eval();
        t->clk_sys = 1; if (pix_edge) t->clk_pix = 1; t->eval();
        cyc++;

        if (t->uart_tx != prev_tx) { tx_edges++; prev_tx = t->uart_tx; }
        if (getenv("TB_DBG")) {
            static int con_n = 0, prev_run = -1, prev_st = -1;
            if (t->dbg_con_wr && con_n++ < 40) fprintf(stderr, "[con %02x]", t->dbg_con_data);
            if (t->dbg_run != prev_run || t->dbg_status != prev_st) { fprintf(stderr, "\n@%llu run %d status %d\n", (unsigned long long)cyc, t->dbg_run, t->dbg_status); prev_run = t->dbg_run; prev_st = t->dbg_status; }
            if (cyc % 5000000 == 0) fprintf(stderr, "@%llu pc %08x\n", (unsigned long long)cyc, t->dbg_iadr);
        }
        if (t->led != prev_led) { led_edges++; prev_led = t->led; }
        // ---- UART: the testbench receives (uart_tx)
        if (rx_cnt < 0) { if (!t->uart_tx) { rx_cnt = BIT / 2; rx_bit = 0; rx_sh = 0; } }
        else if (--rx_cnt == 0) {
            rx_cnt = BIT;
            if (rx_bit >= 1 && rx_bit <= 8) rx_sh = (uint8_t)((rx_sh >> 1) | ((t->uart_tx & 1) << 7));
            if (++rx_bit == 10) {
                rx_cnt = -1;
                putchar(rx_sh); fflush(stdout); frames_after_input = 0;
                if (last_out == '>' && rx_sh == ' ') { prompt = true; line_start = true; input_wait = 0; }
                last_out = rx_sh;
            }
        }
        if (!serial && !prompt && run_at && cyc - run_at > 30000000) prompt = true;   // no console: keys after 0.4 s

        // ---- SDRAM commands (the outputs after this edge)
        uint8_t c = (t->sdr_ras_n << 2) | (t->sdr_cas_n << 1) | t->sdr_we_n;
        int b = t->sdr_ba;
        uint32_t a = t->sdr_a;
        int64_t k = (int64_t)cyc;
        switch (c) {
        case 3:
            if (open[b]) err("ACTIVE to an open bank", b);
            if (k - pre_at[b] < 2) err("tRP", b);
            open[b] = true; row[b] = a; act_at[b] = k; break;
        case 5: case 4: {
            if (!open[b]) { err("READ/WRITE to a closed bank", b); break; }
            if (k - act_at[b] < 2) err("tRCD", b);
            uint32_t addr = ((uint32_t)b << 22) | (row[b] << 9) | (a & 0x1ff);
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
        case 2:
            if (a & 0x400) { for (int i = 0; i < 4; i++) { open[i] = false; pre_at[i] = k; } }
            else { open[b] = false; pre_at[b] = k; }
            break;
        case 1:
            for (int i = 0; i < 4; i++) if (open[i]) err("REFRESH with a bank open", i);
            if (last_ref && k - last_ref > 585 + 600) err("refresh interval", 0);
            last_ref = k; break;
        default: break;
        }
        rd.erase(std::remove_if(rd.begin(), rd.end(), [&](const Rd &r) { return k > r.at + 3; }), rd.end());

        // ---- video (VGA pins: syncs negative, DE)
        if (pix_edge) {
            bool hs = !t->vga_hs, vs = !t->vga_vs, de = t->vga_de;
            if (de) {
                if (!prev_de) px = 0;
                if (px < 640 && py < 480) {
                    uint8_t *p = &pic[(py * 640 + px) * 3];
                    p[0] = (uint8_t)((t->vga_r << 2) | (t->vga_r >> 4)); p[1] = (uint8_t)((t->vga_g << 2) | (t->vga_g >> 4)); p[2] = (uint8_t)((t->vga_b << 2) | (t->vga_b >> 4));
                }
                px++;
            } else if (prev_de) py++;
            hcnt++;
            if (hs && !prev_hs) {
                if (vlines > 0 && hcnt != 800 && sync_err++ < 5) fprintf(stderr, "line of %d clocks\n", hcnt);
                hcnt = 0; vlines++;
            }
            if (vs && !prev_vs) {
                // the first frame is counted from the power-up value of the mist_video registers (VS low = a false edge)
                if (frames > 1 && vlines != 525 && sync_err++ < 5) fprintf(stderr, "frame of %d lines (frame %d, cycle %llu)\n", vlines, frames, (unsigned long long)cyc);
                if (frames > 0 && py == 480) last_pic = pic;
                frames++; vlines = 0; py = 0;
                if (run_at && in_pos >= input.size() && keys.empty() && q.empty() && ++frames_after_input > stop_frames) done = true;
            }
            prev_hs = hs; prev_vs = vs; prev_de = de;
        }
    }
    if (shot && !last_pic.empty()) {
        FILE *pp = fopen(shot, "wb");
        fprintf(pp, "P6 640 480 255\n");
        fwrite(last_pic.data(), 1, last_pic.size(), pp);
        fclose(pp);
    }
    printf("\nEND cycles %llu frames %d sdram errors %d sync errors %d input %zu/%zu sectors read %d written %d\n",
           (unsigned long long)cyc, frames, errors, sync_err, in_pos, input.size(), n_rd, n_wr);
    fprintf(stderr, "uart_tx edges %d, led edges %d (led now %d)\n", tx_edges, led_edges, t->led);
    t->final();
    delete t;
    return (errors || sync_err || !rom_checked) ? 1 : 0;
}
