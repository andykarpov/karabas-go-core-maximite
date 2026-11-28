/* Ф0.3 graphics bench (own code, not MMBasic): the drawing primitives of a Colour Maximite video layer on a
   480x432 frame of 3 bit planes (red / green / blue, 32-bit words, MSB = left pixel, 15 words per line) as the
   original keeps it, in the board SRAM. Each test prints "G <name> <ops> <cycles>" (cycles from MMIO_CYCLES:
   the modelled clock in the ISS, the real clock in Verilator). */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "../fw/mmio.h"

#define HRES 480
#define VRES 432
#define WPL  (HRES / 32)                     /* 15 words per line and plane */
#define PLANE (WPL * VRES)                   /* 6480 words = 25920 bytes */
static uint32_t *const fb[3] = { (uint32_t *)0x00200000u, (uint32_t *)0x00200000u + PLANE, (uint32_t *)0x00200000u + 2 * PLANE };

static inline void plot(int x, int y, int c) {
    if ((unsigned)x >= HRES || (unsigned)y >= VRES) return;
    uint32_t m = 0x80000000u >> (x & 31);
    int o = y * WPL + (x >> 5);
    for (int p = 0; p < 3; p++) { if (c & (4 >> p)) fb[p][o] |= m; else fb[p][o] &= ~m; }
}
static void line(int x1, int y1, int x2, int y2, int c) {
    int dx = x2 > x1 ? x2 - x1 : x1 - x2, sx = x1 < x2 ? 1 : -1;
    int dy = y2 > y1 ? y1 - y2 : y2 - y1, sy = y1 < y2 ? 1 : -1, e = dx + dy;
    for (;;) {
        plot(x1, y1, c);
        if (x1 == x2 && y1 == y2) break;
        int e2 = 2 * e;
        if (e2 >= dy) { e += dy; x1 += sx; }
        if (e2 <= dx) { e += dx; y1 += sy; }
    }
}
static void box_fill(int x1, int y1, int x2, int y2, int c) {   /* word-wise spans */
    for (int y = y1; y <= y2; y++)
        for (int p = 0; p < 3; p++) {
            uint32_t *r = fb[p] + y * WPL;
            for (int x = x1; x <= x2;) {
                int w = x >> 5, b = x & 31, n = 32 - b;
                if (x + n - 1 > x2) n = x2 - x + 1;
                uint32_t m = (n == 32 ? 0xffffffffu : ((1u << n) - 1) << (32 - b - n));
                if (c & (4 >> p)) r[w] |= m; else r[w] &= ~m;
                x += n;
            }
        }
}
static void scroll(int rows) {                                   /* the original ScrollUp: copy all planes up */
    for (int p = 0; p < 3; p++) {
        uint32_t *d = fb[p], *s = fb[p] + rows * WPL;
        for (int i = 0; i < (VRES - rows) * WPL; i++) *d++ = *s++;
        for (int i = 0; i < rows * WPL; i++) *d++ = 0;
    }
}
static uint8_t font[256][12];
static void draw_char(int x, int y, int ch, int fg, int bg) {   /* 8x12 cell, pixel by pixel as the original */
    for (int r = 0; r < 12; r++) { uint8_t b = font[ch][r]; for (int i = 0; i < 8; i++) plot(x + i, y + r, (b & (0x80 >> i)) ? fg : bg); }
}
static void draw_char_fast(int x, int y, int ch, int fg, int bg) { /* row at a time: masks per plane */
    for (int r = 0; r < 12; r++) {
        uint32_t bits = font[ch][r];
        int w = x >> 5, sh = 24 - (x & 31);
        for (int p = 0; p < 3; p++) {
            uint32_t *q = fb[p] + (y + r) * WPL + w;
            uint32_t on = (fg & (4 >> p)) ? 0xff : 0, off = (bg & (4 >> p)) ? 0xff : 0;
            uint32_t v = (bits & on) | (~bits & off & 0xff);
            if (sh >= 0) *q = (*q & ~(0xffu << sh)) | (v << sh);
            else { *q = (*q & ~(0xffu >> -sh)) | (v >> -sh); q[1] = (q[1] & ~(0xffu << (32 + sh))) | (v << (32 + sh)); }
        }
    }
}
static uint32_t seed = 1;
static uint32_t rnd(void) { seed = seed * 1103515245u + 12345u; return seed >> 8; }
#define T(name, n, ...) do { uint32_t t0 = MMIO_CYCLES; __VA_ARGS__; printf("G %s %d %lu\n", name, n, (unsigned long)(MMIO_CYCLES - t0)); } while (0)

int main(void) {
    for (int i = 0; i < 256; i++) for (int r = 0; r < 12; r++) font[i][r] = (uint8_t)(i * 37 + r * 11);
    memset(fb[0], 0, 3 * PLANE * 4);
    T("plot_rand", 2000, for (int i = 0; i < 2000; i++) plot(rnd() % HRES, rnd() % VRES, rnd() & 7));
    T("line_100px", 100, for (int i = 0; i < 100; i++) { int x = rnd() % 380, y = rnd() % 332; line(x, y, x + 100 - (i & 63), y + (i & 63), i & 7); });
    T("box_100x100", 10, for (int i = 0; i < 10; i++) box_fill(10 * i, 5 * i, 10 * i + 99, 5 * i + 99, i & 7));
    T("cls", 1, box_fill(0, 0, HRES - 1, VRES - 1, 0));
    T("char_pix", 400, for (int i = 0; i < 400; i++) draw_char((i % 60) * 8, (i / 60) * 12, i & 255, 7, 0));
    T("char_row", 400, for (int i = 0; i < 400; i++) draw_char_fast((i % 60) * 8 + 3, (i / 60) * 12, i & 255, 7, 0));
    T("scroll_12", 1, scroll(12));
    uint32_t h = 2166136261u; for (int i = 0; i < 3 * PLANE; i++) h = (h ^ fb[0][i]) * 16777619u;
    printf("FBHASH %08lx\n", (unsigned long)h);
    return 0;
}
