/* Ф1 board firmware: the console of the MMBasic DOS port on the board (mm_soc.v, docs/PLAN.md Ф1).
   Output: the USB serial (port 0) and a text screen of 80 x 36 on the 480x432 frame (font6x12.h, white on
   black, the hardware scroll VSCROLL); input: the USB serial or the keyboard (PS/2 set 2 -> ASCII, US layout).
   The graphics, keyboard and editor of the Maximite come in Ф2. */
#include <stdint.h>
#include <string.h>
#include "mmio.h"
#include "compat/conio.h"
#include "font6x12.h"

char *kg_argv[] = { "mmb", 0 };

/* ------------------------------------------------------------------ screen */

#define COLS 80
#define ROWS 36
#define WPL 15                                 /* words per frame line and plane */
#define LINES 432
static int cx, cy;                             /* cursor: column, row of the screen */
static int top;                                /* the frame line shown at the top (VSCROLL) */

static inline int fline(int row, int r) { int l = top + row * 12 + r; return l >= LINES ? l - LINES : l; }

static void glyph(int col, int row, int c) {
    const unsigned char *g = (c >= 32 && c < 127) ? font6x12[c - 32] : font6x12[0];
    int x = col * 6, w = x >> 5, sh = 26 - (x & 31);   /* the 6 bits at x..x+5 of a line (bit 31 = left) */
    for (int r = 0; r < 12; r++) {
        uint32_t bits = (g[r] >> 2) & 0x3f;
        int o = fline(row, r) * WPL + w;
        for (int p = 0; p < 3; p++) {
            volatile uint32_t *q = FB_PLANE(p) + o;
            if (sh >= 0) q[0] = (q[0] & ~(0x3fu << sh)) | (bits << sh);
            else {
                q[0] = (q[0] & ~(0x3fu >> -sh)) | (bits >> -sh);
                q[1] = (q[1] & ~(0x3fu << (32 + sh))) | (bits << (32 + sh));
            }
        }
    }
}
static void clear_row(int row) {
    for (int r = 0; r < 12; r++) {
        int o = fline(row, r) * WPL;
        for (int p = 0; p < 3; p++) for (int i = 0; i < WPL; i++) FB_PLANE(p)[o + i] = 0;
    }
}
/* the cursor: the cell inverted by XOR (drawn and taken away the same way, the character under it kept) */
static int cur_on;
static void cursor(int on) {
    if (on == cur_on) return;
    cur_on = on;
    int x = cx * 6, w = x >> 5, sh = 26 - (x & 31);
    for (int r = 0; r < 12; r++) {
        int o = fline(cy, r) * WPL + w;
        for (int p = 0; p < 3; p++) {
            volatile uint32_t *q = FB_PLANE(p) + o;
            if (sh >= 0) q[0] ^= 0x3fu << sh;
            else { q[0] ^= 0x3fu >> -sh; q[1] ^= 0x3fu << (32 + sh); }
        }
    }
}
static void newline(void) {
    cx = 0;
    if (++cy == ROWS) {
        cy = ROWS - 1;
        top += 12; if (top >= LINES) top -= LINES;   /* the old top row becomes the new bottom row */
        MMIO_VSCROLL = top;
        clear_row(ROWS - 1);
    }
}
static void screen_putc(int c) {
    cursor(0);
    if (c == '\n') newline();
    else if (c == '\r') cx = 0;
    else if (c == '\b') { if (cx) cx--; }
    else if (c == '\t') { do screen_putc(' '); while (cx & 7); }
    else if (c == 12) { for (int r = 0; r < ROWS; r++) clear_row(r); cx = cy = 0; cur_on = 0; }   /* form feed: CLS */
    else if (c >= 32) {
        glyph(cx, cy, c);
        if (++cx == COLS) newline();
    }
    cursor(1);
}

/* ------------------------------------------------------------------ keyboard (PS/2 set 2) */

static const char k_low[128] = {
    [0x0d] = '\t', [0x0e] = '`', [0x15] = 'q', [0x16] = '1', [0x1a] = 'z', [0x1b] = 's', [0x1c] = 'a', [0x1d] = 'w',
    [0x1e] = '2', [0x21] = 'c', [0x22] = 'x', [0x23] = 'd', [0x24] = 'e', [0x25] = '4', [0x26] = '3', [0x29] = ' ',
    [0x2a] = 'v', [0x2b] = 'f', [0x2c] = 't', [0x2d] = 'r', [0x2e] = '5', [0x31] = 'n', [0x32] = 'b', [0x33] = 'h',
    [0x34] = 'g', [0x35] = 'y', [0x36] = '6', [0x3a] = 'm', [0x3b] = 'j', [0x3c] = 'u', [0x3d] = '7', [0x3e] = '8',
    [0x41] = ',', [0x42] = 'k', [0x43] = 'i', [0x44] = 'o', [0x45] = '0', [0x46] = '9', [0x49] = '.', [0x4a] = '/',
    [0x4b] = 'l', [0x4c] = ';', [0x4d] = 'p', [0x4e] = '-', [0x52] = '\'', [0x54] = '[', [0x55] = '=', [0x5a] = '\r',
    [0x5b] = ']', [0x5d] = '\\', [0x66] = '\b', [0x76] = 27,
    [0x69] = '1', [0x6b] = '4', [0x6c] = '7', [0x70] = '0', [0x71] = '.', [0x72] = '2', [0x73] = '5', [0x74] = '6',
    [0x75] = '8', [0x79] = '+', [0x7a] = '3', [0x7b] = '-', [0x7c] = '*', [0x7d] = '9',
};
static const char k_shift[128] = {
    [0x0e] = '~', [0x16] = '!', [0x1e] = '@', [0x26] = '#', [0x25] = '$', [0x2e] = '%', [0x36] = '^', [0x3d] = '&',
    [0x3e] = '*', [0x46] = '(', [0x45] = ')', [0x4e] = '_', [0x55] = '+', [0x54] = '{', [0x5b] = '}', [0x5d] = '|',
    [0x4c] = ':', [0x52] = '"', [0x41] = '<', [0x49] = '>', [0x4a] = '?',
};
static int k_rel, k_ext, k_shl, k_shr, k_ctl, k_caps;

/* one byte of the keyboard -> an ASCII code or -1 */
static int kbd_byte(int b) {
    if (b == 0xf0) { k_rel = 1; return -1; }
    if (b == 0xe0) { k_ext = 1; return -1; }
    int rel = k_rel, ext = k_ext;
    k_rel = k_ext = 0;
    if (b == 0x12) { k_shl = !rel; return -1; }
    if (b == 0x59) { k_shr = !rel; return -1; }
    if (b == 0x14) { k_ctl = !rel; return -1; }
    if (rel || b >= 128) return -1;
    if (b == 0x58) { k_caps = !k_caps; return -1; }
    if (ext) {
        if (b == 0x5a) return '\r';                  /* keypad enter */
        if (b == 0x4a) return '/';
        return -1;                                   /* arrows etc.: Ф2 (Keyboard.c of the Maximite) */
    }
    int c = k_low[b];
    if (!c) return -1;
    int shift = k_shl || k_shr;
    if (c >= 'a' && c <= 'z') {
        if (k_ctl) return c - 'a' + 1;
        if (shift ^ k_caps) c -= 32;
    } else if (shift && k_shift[b]) c = k_shift[b];
    return c;
}

/* ------------------------------------------------------------------ the console of the port */

static int pend = -1;
int kbhit(void) {
    if (pend >= 0) return 1;
    int c = (int)MMIO_UART_IN;
    if (c >= 0) { pend = c & 0xff; return 1; }
    int b;
    while ((b = (int)MMIO_KBD) >= 0) {
        c = kbd_byte(b & 0xff);
        if (c >= 0) { pend = c; return 1; }
    }
    return 0;
}
int getch(void) { while (!kbhit()) ; int c = pend; pend = -1; return c; }
int ungetch(int c) { pend = c & 0xff; return c; }

void kg_con_putc(int c) {
    /* the USB serial: a short wait when full, then the byte is dropped (nobody reads the port) */
    for (int i = 0; i < 20000 && (MMIO_STAT & 1); i++) ;
    if (!(MMIO_STAT & 1)) MMIO_UART = (unsigned)c & 0xff;
    screen_putc(c & 0xff);
}
int putch(int c) { kg_con_putc(c); return c; }
unsigned long kg_clock_ms(void) { return MMIO_MS; }

__attribute__((constructor)) static void kg_screen_init(void) {
    top = 0; MMIO_VSCROLL = 0;
    for (int r = 0; r < ROWS; r++) clear_row(r);
    cx = cy = 0; cur_on = 0;
    cursor(1);
}
