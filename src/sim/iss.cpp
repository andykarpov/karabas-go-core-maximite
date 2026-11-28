// Ф0 fast RV32IM ISS for the MMBasic bench (decoder from core-doom / core-pico8 iss.cpp).
// Memory: SRAM 4 MB at 0x00000000, SDRAM 32 MB at 0x10000000, MMIO at 0x80000000 (uncached).
// Cache model as VexRiscv: direct-mapped I$ / D$, 32-byte lines, D$ write-through without allocate.
// Time model (core-doom Ф0.4, calibrated on Verilator for VexRiscv 4K/4K at the CPU clock):
//   cycles = BASE * instr + line fills * (SDRAM 28 | SRAM --sram-line) [+ --st stores * cost]
// MMIO_MS / MMIO_CYCLES return the modelled time, so TIMER in BASIC reads board time.
//
// usage: iss <mmb.bin> --org A --file prog.bas [--stdin file] [--mhz 75] [--base 1.5] [--sdram-line 28]
//            [--sram-line 34] [--icache B] [--dcache B] [--ways W] [--max Minstr] [--prof file]
//            [--shot f.ppm: the board frame (480x432, 3 planes at SRAM 0, VSCROLL) at the end]
//            [--sd img: the SD card image (slot 0 of mm_blk)] [--drivea file: the backup RAM file of slot 1, made
//            (zeros) at the size the core asks for] [--rtc YYMMDDhhmmss: the DS1307 registers, else the host time]
//            [--wav f.wav: the sound of mm_pwm (PWM + timer 1 fifo, clock by clock while it is on), 48828 Hz stereo]
// prints at the end: "END instr N cycles C ms T im_sram im_sdram dm_sram dm_sdram st_sram st_sdram"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <vector>
#include <string>
#include <ctime>

static const uint32_t SRAM_SIZE = 4u << 20, SDRAM_BASE = 0x10000000u, SDRAM_SIZE = 32u << 20, FILE_BASE = 0x00380000u;
static std::vector<uint8_t> sram(SRAM_SIZE + 8), sdram(SDRAM_SIZE + 8);
static inline uint8_t *host(uint32_t a, int &reg) {
    if (a < SRAM_SIZE) { reg = 0; return &sram[a]; }
    if (a - SDRAM_BASE < SDRAM_SIZE) { reg = 1; return &sdram[a - SDRAM_BASE]; }
    reg = -1; return nullptr;
}
struct Cache {   // ways = 1: direct-mapped (the VexRiscv variants we have); > 1: LRU set-associative (what-if)
    uint32_t sets = 0, ways = 1;
    std::vector<uint32_t> tag, age;
    uint32_t clk = 0;
    void init(uint32_t bytes, uint32_t w) { ways = w ? w : 1; sets = bytes / 32 / ways; tag.assign(sets ? sets * ways : 1, 0xffffffffu); age.assign(tag.size(), 0); }
    bool miss(uint32_t a) {
        if (!sets) return true;
        uint32_t l = a >> 5, s = (l % sets) * ways;
        clk++;
        for (uint32_t w = 0; w < ways; w++) if (tag[s + w] == l) { age[s + w] = clk; return false; }
        uint32_t v = 0;
        for (uint32_t w = 1; w < ways; w++) if (age[s + w] < age[s + v]) v = w;
        tag[s + v] = l; age[s + v] = clk;
        return true;
    }
};
struct Cnt { uint64_t instr = 0, im[2] = {0, 0}, dm[2] = {0, 0}, st[2] = {0, 0}; };

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s mmb.bin --org A --file prog.bas [--stdin f] [--mhz 75] [--base 1.5] [--icache B] [--dcache B]\n", argv[0]); return 2; }
    uint64_t max_instr = 20000ull * 1000 * 1000;
    uint32_t icb = 4096, dcb = 4096, org = SDRAM_BASE, ways = 1;
    double mhz = 75, base = 1.5, line_sd = 28, line_sr = 34, stc = 0;
    const char *file = 0, *in_path = 0, *shot = 0;
    const char *sd_path = nullptr, *da_path = nullptr, *rtc_set = nullptr, *wav_path = nullptr;
    uint32_t vscroll = 0, vbase[3] = {0, 0, 0}, vmode = 0, vcline = 0, tcmp = 0;
    bool ten = false;
    uint64_t n_irq = 0;
    FILE *prof = 0;
    for (int i = 2; i < argc; i++) {
        if (!strcmp(argv[i], "--max")) max_instr = strtoull(argv[++i], 0, 10) * 1000000ull;
        else if (!strcmp(argv[i], "--icache")) icb = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--dcache")) dcb = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--ways")) ways = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--org")) org = strtoul(argv[++i], 0, 0);
        else if (!strcmp(argv[i], "--file")) file = argv[++i];
        else if (!strcmp(argv[i], "--stdin")) in_path = argv[++i];
        else if (!strcmp(argv[i], "--mhz")) mhz = atof(argv[++i]);
        else if (!strcmp(argv[i], "--base")) base = atof(argv[++i]);
        else if (!strcmp(argv[i], "--sdram-line")) line_sd = atof(argv[++i]);
        else if (!strcmp(argv[i], "--sram-line")) line_sr = atof(argv[++i]);
        else if (!strcmp(argv[i], "--st")) stc = atof(argv[++i]);
        else if (!strcmp(argv[i], "--prof")) prof = fopen(argv[++i], "w");
        else if (!strcmp(argv[i], "--shot")) shot = argv[++i];
        else if (!strcmp(argv[i], "--sd")) sd_path = argv[++i];
        else if (!strcmp(argv[i], "--drivea")) da_path = argv[++i];
        else if (!strcmp(argv[i], "--rtc")) rtc_set = argv[++i];
        else if (!strcmp(argv[i], "--wav")) wav_path = argv[++i];
    }
    int reg;
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror(argv[1]); return 2; }
    size_t n = fread(host(org, reg), 1, 8u << 20, f);
    fclose(f);
    uint32_t file_size = 0;
    if (file) {
        FILE *q = fopen(file, "rb");
        if (!q) { perror(file); return 2; }
        file_size = fread(&sram[FILE_BASE], 1, 0x80000, q);
        fclose(q);
    }
    std::string input;
    if (in_path) { FILE *q = fopen(in_path, "rb"); if (!q) { perror(in_path); return 2; } int c; while ((c = fgetc(q)) != EOF) input += (char)c; fclose(q); }
    size_t in_pos = 0;
    // the storage of mm_blk (requests done at once) and the clock registers (DS1307, BCD)
    FILE *img[2] = { nullptr, nullptr };
    uint32_t img_size[2] = { 0, 0 }, img_cnt[2] = { 0, 0 }, blk_lba = 0, blk_err = 0;
    uint8_t blk_buf[512] = { 0 }, rtc[64] = { 0 }, rtc_a = 0;
    auto img_open = [&](int s, const char *path, uint32_t want) {
        static const uint8_t z[512] = { 0 };
        FILE *q = fopen(path, "r+b");
        if (!q && want) q = fopen(path, "w+b");
        if (!q) { img_size[s] = 0; img_cnt[s]++; return; }
        fseek(q, 0, SEEK_END); long sz = ftell(q);
        if (want && (uint32_t)(sz / 512) < want) { for (long i = sz / 512; i < (long)want; i++) fwrite(z, 1, 512, q); fflush(q); sz = (long)want * 512; }
        img[s] = q; img_size[s] = (uint32_t)(sz / 512); img_cnt[s]++;
    };
    if (sd_path) img_open(0, sd_path, 0);
    {
        int v[6];
        if (!(rtc_set && sscanf(rtc_set, "%2d%2d%2d%2d%2d%2d", &v[0], &v[1], &v[2], &v[3], &v[4], &v[5]) == 6)) {
            time_t t = time(nullptr); struct tm *tm = localtime(&t);
            v[0] = tm->tm_year % 100; v[1] = tm->tm_mon + 1; v[2] = tm->tm_mday; v[3] = tm->tm_hour; v[4] = tm->tm_min; v[5] = tm->tm_sec;
        }
        auto bcd = [](int x) { return (uint8_t)(((x / 10) << 4) | (x % 10)); };
        rtc[0] = bcd(v[5]); rtc[1] = bcd(v[4]); rtc[2] = bcd(v[3]); rtc[3] = 1; rtc[4] = bcd(v[2]); rtc[5] = bcd(v[1]); rtc[6] = bcd(v[0]);
    }
    bool prompt = false; int last_out = 0; double prompt_ms = 0;   // Ф3: the line 20 ms after the prompt (the error
                                             // return of a command, FILES: the Maximite empties its queue after "> ")   // the input is given after the first prompt "> " (Ф2: the Maximite
                                             // empties its keyboard queue at the start)
    Cache ic, dc; ic.init(icb, ways); dc.init(dcb, ways);
    uint32_t x[32] = {0}, pc = org;
    uint64_t ninstr = 0;
    Cnt tot;
    uint32_t mstatus = 0, mie = 0, mtvec = 0, mepc = 0, mcause = 0, mtval = 0;
    int exit_code = 0;
    bool done = false;
    auto cycles = [&]() -> double {
        return base * (double)ninstr + line_sr * (double)(tot.im[0] + tot.dm[0]) + line_sd * (double)(tot.im[1] + tot.dm[1])
             + stc * (double)(tot.st[0] + tot.st[1]);
    };
    // the sound (mm_pwm.v): stepped clock by clock up to the modelled time
    uint32_t pw_per = 0, pw_cnt = 0, pw_d[2] = { 0, 0 }, pw_n[2] = { 0, 0 }, pw_on[2] = { 0, 0 }, sm_per = 0, sm_cnt = 0;
    std::vector<uint32_t> fifo; size_t f_r = 0; int16_t smp[2] = { 0, 0 }, lvl[2] = { 0, 0 }; int lmode = 0;
    uint32_t win = 0, hi[2] = { 0, 0 }; int won[2] = { 0, 0 };
    double xp[2] = { 0, 0 }, yv[2] = { 0, 0 };
    uint64_t pw_t = 0;
    std::vector<int16_t> wav;
    auto pw_advance = [&]() {
        uint64_t now = (uint64_t)cycles();
        if (now <= pw_t) return;
        bool idle = !pw_per && !sm_per && !wav_path;
        if (idle || now - pw_t > 750000000ull) { pw_t = now; return; }
        for (; pw_t < now; pw_t++) {
            if (sm_per) { if (sm_cnt >= sm_per - 1) { sm_cnt = 0; if (f_r < fifo.size()) { uint32_t v = fifo[f_r++]; smp[0] = (int16_t)(v & 0xffff); smp[1] = (int16_t)(v >> 16); } } else sm_cnt++; }
            int o[2];
            for (int c = 0; c < 2; c++) o[c] = pw_on[c] && pw_per && pw_cnt < pw_d[c];
            if (!pw_per) pw_cnt = 0; else if (pw_cnt >= pw_per - 1) { pw_cnt = 0; pw_d[0] = pw_n[0]; pw_d[1] = pw_n[1]; } else pw_cnt++;
            if (!wav_path) continue;
            for (int c = 0; c < 2; c++) { hi[c] += o[c]; if (pw_on[c] && pw_per) won[c] = 1; }
            if (++win == 1536) {
                for (int c = 0; c < 2; c++) {
                    double x = sm_per ? smp[c] : lmode ? lvl[c] : won[c] ? ((double)hi[c] * 2 - 1536) * 10 : 0;
                    double y = x - xp[c] + yv[c] - yv[c] / 1024; xp[c] = x; yv[c] = y;
                    wav.push_back((int16_t)(y > 32767 ? 32767 : y < -32768 ? -32768 : y));
                    hi[c] = 0; won[c] = pw_on[c] && pw_per;
                }
                std::swap(wav[wav.size() - 1], wav[wav.size() - 2]);   // left first (channel 1 = OC4)
                win = 0;
            }
        }
        if (f_r > 4096) { fifo.erase(fifo.begin(), fifo.begin() + f_r); f_r = 0; }
    };
    auto bad = [&](const char *what, uint32_t a) {
        fprintf(stderr, "%s %08x at pc %08x ra %08x after %llu\n", what, a, pc, x[1], (unsigned long long)ninstr);
        exit(3);
    };
    auto ld = [&](uint32_t a, int sz) -> uint32_t {
        if ((a & 0x80000e00u) == 0x80000800u) { uint32_t v = 0; memcpy(&v, &blk_buf[a & 0x1fc], 4); return sz == 4 ? v : (v >> ((a & 3) * 8)) & (sz == 1 ? 0xffu : 0xffffu); }
        if (a & 0x80000000u) {
            switch (a & 0xff) {
            case 0x68: return blk_err << 1;
            case 0x6c: return img_size[0];
            case 0x70: return img_size[1];
            case 0x74: return (img_cnt[0] & 0xff) | ((img_cnt[1] & 0xff) << 8);
            case 0x84: return rtc[rtc_a & 63];
            case 0x9c: pw_advance(); return (uint32_t)(fifo.size() - f_r);
            case 0x0c: return (uint32_t)(uint64_t)cycles();
            case 0x1c: return (uint32_t)(uint64_t)(cycles() / (mhz * 1000.0));
            case 0x20: return file_size;
            case 0x24: if (prompt && in_pos < input.size() && cycles() / (mhz * 1000.0) - prompt_ms >= 20) { uint8_t c = (uint8_t)input[in_pos++]; if (c == '\r' || c == '\n') prompt = false; return c; } return 0xffffffffu;   // a line per prompt
            case 0x28: return (prompt && in_pos < input.size() && cycles() / (mhz * 1000.0) - prompt_ms >= 20) ? 2u : 0u;     // board STAT: console input waiting
            case 0x2c: return 0xffffffffu;                          // board KBD: no keyboard
            case 0x40: return (uint32_t)(uint64_t)(cycles() / mhz);  // US
            }
            return 0;
        }
        uint8_t *p = host(a, reg);
        if (!p) bad("load from", a);
        if (dc.miss(a)) tot.dm[reg]++;
        uint32_t v = 0;
        memcpy(&v, p, sz);
        return v;
    };
    auto st = [&](uint32_t a, uint32_t v, int sz) {
        if ((a & 0x80000e00u) == 0x80000800u) { memcpy(&blk_buf[a & 0x1ff], &v, sz); return; }
        if (a & 0x80000000u) {
            uint32_t o = a & 0xff;
            if (o == 0x60) blk_lba = v;
            else if (o == 0x64) {
                int s = (v >> 4) & 7;
                blk_err = 1;
                if (s < 2 && img[s] && blk_lba < img_size[s] && fseek(img[s], (long)blk_lba * 512, SEEK_SET) == 0) {
                    if (v & 1) { if (fread(blk_buf, 1, 512, img[s]) == 512) blk_err = 0; }
                    else if (v & 2) { if (fwrite(blk_buf, 1, 512, img[s]) == 512) { fflush(img[s]); blk_err = 0; } }
                }
                if (blk_err && (v & 1)) memset(blk_buf, 0, 512);
            }
            else if (o == 0x78) { if (img[1]) { fclose(img[1]); img[1] = nullptr; } if (da_path) img_open(1, da_path, v & 0xffffff); else img_cnt[1]++; }
            else if (o >= 0x88 && o <= 0xa4) {
                pw_advance();
                if (o == 0x88) pw_per = v & 0xffffff;
                else if (o == 0x8c || o == 0x90) { int c = (o - 0x8c) >> 2; pw_on[c] = v >> 31; pw_n[c] = v & 0xffffff; }
                else if (o == 0x94) { sm_per = v & 0xffff; sm_cnt = 0; if (!sm_per) { fifo.clear(); f_r = 0; smp[0] = smp[1] = 0; } }
                else if (o == 0x98 && fifo.size() - f_r < 255) fifo.push_back(v);
                else if (o == 0xa0) { lvl[0] = (int16_t)(v & 0xffff); lvl[1] = (int16_t)(v >> 16); }
                else if (o == 0xa4) lmode = v & 1;
            }
            else if (o == 0x80) rtc_a = (uint8_t)v;
            else if (o == 0x84) rtc[rtc_a & 63] = (uint8_t)v;
            if (o == 0x00) { putchar((char)v); if (last_out == '>' && (char)v == ' ') { prompt = true; prompt_ms = cycles() / (mhz * 1000.0); } last_out = (char)v; }
            else if (o == 0x04) {
                printf("\nMARK instr %llu ms %.3f\n", (unsigned long long)ninstr, cycles() / (mhz * 1000.0));
            }
            else if (o == 0x08) { exit_code = (int)v; done = true; fprintf(stderr, "EXIT %d at pc %08x ra %08x\n", (int)v, pc, x[1]); }
            else if (o == 0x30) vscroll = v % 432;
            else if (o == 0x34 || o == 0x38 || o == 0x3c) vbase[(o - 0x34) >> 2] = v;
            else if (o == 0x54) vmode = v;
            else if (o == 0x58) vcline = v;
            else if (o == 0x44) tcmp = v;
            else if (o == 0x48) ten = v & 1;
            return;
        }
        uint8_t *p = host(a, reg);
        if (!p) bad("store to", a);
        tot.st[reg]++;
        memcpy(p, &v, sz);
    };

    while (!done && ninstr < max_instr) {
        if (wav_path && (ninstr & 4095) == 0) pw_advance();
        if ((ninstr & 63) == 0 && ten && (mstatus & 8) && (mie & 0x80) && (int32_t)((uint32_t)(uint64_t)(cycles() / mhz) - tcmp) >= 0) {
            mepc = pc; mcause = 0x80000007u; mstatus = (mstatus & ~0x88u) | ((mstatus & 8) << 4); pc = mtvec & ~3u; n_irq++;
        }
        if (prof && (ninstr & 255) == 0) fprintf(prof, "%x %x\n", pc, x[1]);
        uint8_t *ip = host(pc, reg);
        if (!ip) bad("fetch from", pc);
        if (ic.miss(pc)) tot.im[reg]++;
        uint32_t in; memcpy(&in, ip, 4);
        uint32_t op = in & 0x7f, rd = (in >> 7) & 31, f3 = (in >> 12) & 7, rs1 = (in >> 15) & 31, rs2 = (in >> 20) & 31, f7 = in >> 25;
        int32_t immi = (int32_t)in >> 20;
        int32_t imms = ((int32_t)in >> 25 << 5) | ((in >> 7) & 31);
        int32_t immb = (((int32_t)in >> 31) << 12) | (((in >> 7) & 1) << 11) | (((in >> 25) & 63) << 5) | (((in >> 8) & 15) << 1);
        int32_t immj = (((int32_t)in >> 31) << 20) | (in & 0xff000) | (((in >> 20) & 1) << 11) | (((in >> 21) & 1023) << 1);
        uint32_t a = x[rs1], b = x[rs2], r = 0, npc = pc + 4;
        bool wr = true;
        switch (op) {
        case 0x37: r = in & 0xfffff000u; break;
        case 0x17: r = pc + (in & 0xfffff000u); break;
        case 0x6f: r = pc + 4; npc = pc + immj; break;
        case 0x67: r = pc + 4; npc = (a + immi) & ~1u; break;
        case 0x63: {
            bool t = false;
            switch (f3) {
            case 0: t = a == b; break; case 1: t = a != b; break;
            case 4: t = (int32_t)a < (int32_t)b; break; case 5: t = (int32_t)a >= (int32_t)b; break;
            case 6: t = a < b; break; case 7: t = a >= b; break;
            default: fprintf(stderr, "bad branch at %08x\n", pc); return 3;
            }
            if (t) npc = pc + immb;
            wr = false; break;
        }
        case 0x03: {
            uint32_t ea = a + immi;
            switch (f3) {
            case 0: r = (uint32_t)(int32_t)(int8_t)ld(ea, 1); break;
            case 1: r = (uint32_t)(int32_t)(int16_t)ld(ea, 2); break;
            case 2: r = ld(ea, 4); break;
            case 4: r = ld(ea, 1) & 0xff; break;
            case 5: r = ld(ea, 2) & 0xffff; break;
            default: fprintf(stderr, "bad load at %08x\n", pc); return 3;
            }
            break;
        }
        case 0x23: {
            uint32_t ea = a + imms;
            st(ea, b, f3 == 0 ? 1 : f3 == 1 ? 2 : 4);
            wr = false; break;
        }
        case 0x13: {
            uint32_t sh = immi & 31;
            switch (f3) {
            case 0: r = a + immi; break;
            case 2: r = (int32_t)a < immi; break;
            case 3: r = a < (uint32_t)immi; break;
            case 4: r = a ^ immi; break;
            case 6: r = a | immi; break;
            case 7: r = a & immi; break;
            case 1: r = a << sh; break;
            case 5: r = (in >> 30 & 1) ? (uint32_t)((int32_t)a >> sh) : a >> sh; break;
            }
            break;
        }
        case 0x33:
            if (f7 == 1) {
                int64_t sa = (int32_t)a, sb = (int32_t)b;
                switch (f3) {
                case 0: r = a * b; break;
                case 1: r = (uint32_t)((sa * sb) >> 32); break;
                case 2: r = (uint32_t)((sa * (int64_t)(uint64_t)b) >> 32); break;
                case 3: r = (uint32_t)(((uint64_t)a * b) >> 32); break;
                case 4: r = b == 0 ? 0xffffffffu : (a == 0x80000000u && b == 0xffffffffu) ? a : (uint32_t)((int32_t)a / (int32_t)b); break;
                case 5: r = b == 0 ? 0xffffffffu : a / b; break;
                case 6: r = b == 0 ? a : (a == 0x80000000u && b == 0xffffffffu) ? 0 : (uint32_t)((int32_t)a % (int32_t)b); break;
                case 7: r = b == 0 ? a : a % b; break;
                }
            } else {
                switch (f3) {
                case 0: r = (f7 & 0x20) ? a - b : a + b; break;
                case 1: r = a << (b & 31); break;
                case 2: r = (int32_t)a < (int32_t)b; break;
                case 3: r = a < b; break;
                case 4: r = a ^ b; break;
                case 5: r = (f7 & 0x20) ? (uint32_t)((int32_t)a >> (b & 31)) : a >> (b & 31); break;
                case 6: r = a | b; break;
                case 7: r = a & b; break;
                }
            }
            break;
        case 0x0f: wr = false; break; // fence
        case 0x73: {
            if (in == 0x30200073u) { // mret
                pc = mepc; npc = mepc; mstatus = (mstatus & ~0x8u) | ((mstatus >> 4) & 8) | 0x80; wr = false; break;
            }
            uint32_t csr = in >> 20, *cp = 0;
            switch (csr) { case 0x300: cp = &mstatus; break; case 0x304: cp = &mie; break; case 0x305: cp = &mtvec; break;
                           case 0x341: cp = &mepc; break; case 0x342: cp = &mcause; break; case 0x343: cp = &mtval; break; }
            uint32_t old = cp ? *cp : (csr == 0x344 ? ((ten && (int32_t)((uint32_t)(uint64_t)(cycles() / mhz) - tcmp) >= 0) ? 0x80u : 0u) : 0u);
            uint32_t src = (f3 & 4) ? rs1 : a;
            if (cp) { if ((f3 & 3) == 1) *cp = src; else if ((f3 & 3) == 2) *cp |= src; else if ((f3 & 3) == 3) *cp &= ~src; }
            r = old; wr = (rd != 0) && f3 != 0;
            break;
        }
        default:
            fprintf(stderr, "illegal %08x at %08x after %llu\n", in, pc, (unsigned long long)ninstr);
            return 3;
        }
        if (wr && rd) x[rd] = r;
        pc = npc;
        ninstr++;
    }
    fflush(stdout);
    if (prof) fclose(prof);
    if (wav_path) {
        pw_advance();
        FILE *w = fopen(wav_path, "wb");
        uint32_t n = (uint32_t)(wav.size() * 2), rate = 48828;
        auto u32 = [&](uint32_t x) { fwrite(&x, 4, 1, w); }; auto u16 = [&](uint16_t x) { fwrite(&x, 2, 1, w); };
        fwrite("RIFF", 1, 4, w); u32(36 + n); fwrite("WAVEfmt ", 1, 8, w); u32(16); u16(1); u16(2); u32(rate); u32(rate * 4); u16(4); u16(16);
        fwrite("data", 1, 4, w); u32(n); fwrite(wav.data(), 2, wav.size(), w); fclose(w);
    }
    if (shot) {
        // the board frame (mm_video.v): 480x432; Ф2: the planes of the VBASE registers (halfword addresses, bit 31
        // on), mode 4 (240x216 doubled, 9 words a line, 16 bits of left border), CLine (a byte per line: R G B
        // on); Ф1: planes R / G / B at SRAM 0 (25920 bytes each) with VSCROLL
        FILE *pp = fopen(shot, "wb");
        fprintf(pp, "P6 480 432 255\n");
        bool f2 = (vbase[0] | vbase[1] | vbase[2]) != 0;
        for (int y = 0; y < 432; y++) for (int x = 0; x < 480; x++) {
            int cl = 7;
            if (f2 && (vcline & 0x80000000u)) cl = sram[(vcline & 0x3fffff) + y] & 7;
            for (int p = 0; p < 3; p++) {
                int bit = 0;
                if (f2) {
                    if ((vbase[p] & 0x80000000u) && (cl & (4 >> p))) {
                        uint32_t b = (vbase[p] & 0x1fffff) * 2, w, o;
                        if (vmode & 1) { int xx = 16 + x / 2; o = (y / 2) * 36 + (xx >> 5) * 4; memcpy(&w, &sram[b + o], 4); bit = (w >> (31 - (xx & 31))) & 1; }
                        else { o = y * 60 + (x >> 5) * 4; memcpy(&w, &sram[b + o], 4); bit = (w >> (31 - (x & 31))) & 1; }
                    }
                } else {
                    uint32_t l = (y + vscroll) % 432, o = l * 60 + (x >> 5) * 4, w; memcpy(&w, &sram[p * 25920 + o], 4); bit = (w >> (31 - (x & 31))) & 1;
                }
                fputc(bit ? 255 : 0, pp);
            }
        }
        fclose(pp);
    }
    tot.instr = ninstr;
    fprintf(stderr, "END irqs %llu instr %llu cycles %.0f ms %.3f exit %d%s im %llu/%llu dm %llu/%llu st %llu/%llu (sram/sdram) I$ %u D$ %u\n",
           (unsigned long long)n_irq, (unsigned long long)ninstr, cycles(), cycles() / (mhz * 1000.0), exit_code, done ? "" : " (max)",
           (unsigned long long)tot.im[0], (unsigned long long)tot.im[1], (unsigned long long)tot.dm[0], (unsigned long long)tot.dm[1],
           (unsigned long long)tot.st[0], (unsigned long long)tot.st[1], icb, dcb);
    return done ? 0 : 1;
}
