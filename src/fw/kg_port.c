/* karabas: console and timer of the MMBasic DOS port for the Ф0 bench.
   Input: stdin (host) / the input stream of the sim (rv32). End of input = exit(0), so a bench is
   "mmb prog.bas < /dev/null": RUN, then the prompt reads EOF and the run ends. */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include "compat/conio.h"
#include "compat/kg_port.h"

#if defined(KG_HW)
/* the board: kbhit / getch / ungetch / putch / kg_clock_ms in kg_hw.c */
#elif defined(KG_RV32)
#include "mmio.h"
static int pend = -1;
int kbhit(void) {
    if (pend < 0) pend = (int)MMIO_UART_IN;          /* -1 = end of input */
    if (pend < 0) { MMIO_EXIT = 0; for (;;) ; }
    return 1;
}
int getch(void) { kbhit(); int c = pend; pend = -1; return c; }
int ungetch(int c) { pend = c & 0xff; return c; }
int putch(int c) { MMIO_UART = (unsigned)c & 0xff; return c; }
unsigned long kg_clock_ms(void) { return MMIO_MS; }
#else
#include <time.h>
int kbhit(void) {
    int c = getchar();
    if (c == EOF) { fflush(stdout); exit(0); }
    ungetc(c, stdin);
    return 1;
}
int getch(void) { kbhit(); return getchar(); }
int ungetch(int c) { return ungetc(c, stdin); }
int putch(int c) { return putchar(c); }
unsigned long kg_clock_ms(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return (unsigned long)t.tv_sec * 1000ul + (unsigned long)(t.tv_nsec / 1000000);
}
#endif

/* the DOS port prints sys_errlist[e] (e < 41) for file errors */
const char *kg_errlist[41];
__attribute__((constructor)) static void kg_errinit(void) { for (int i = 0; i < 41; i++) kg_errlist[i] = strerror(i); }

/* KG_FLOAT_PARSE: decimal -> float in single precision (digits, '.', e/E exponent), as a 32-bit double C library */
static const float kg_p10[] = { 1e0f, 1e1f, 1e2f, 1e3f, 1e4f, 1e5f, 1e6f, 1e7f, 1e8f, 1e9f, 1e10f };
double kg_strtod(const char *s, char **end) {
    const char *p = s;
    int neg = 0, e = 0, nd = 0, any = 0;
    uint32_t m = 0;
    while (*p == ' ' || *p == '\t') p++;
    if (*p == '-' || *p == '+') neg = *p++ == '-';
    for (; *p >= '0' && *p <= '9'; p++, any = 1) { if (m < 100000000u) { m = m * 10 + (*p - '0'); if (m) nd++; } else e++; }
    if (*p == '.') for (p++; *p >= '0' && *p <= '9'; p++, any = 1) if (m < 100000000u) { m = m * 10 + (*p - '0'); e--; }
    if (!any) { if (end) *end = (char *)s; return 0; }
    if ((*p == 'e' || *p == 'E') && ((p[1] >= '0' && p[1] <= '9') || ((p[1] == '-' || p[1] == '+') && p[2] >= '0' && p[2] <= '9'))) {
        int en = 0, eneg = 0; p++;
        if (*p == '-' || *p == '+') eneg = *p++ == '-';
        while (*p >= '0' && *p <= '9') { if (en < 1000) en = en * 10 + (*p - '0'); p++; }
        e += eneg ? -en : en;
    }
    float f = (float)m;
    while (e > 0) { int k = e > 10 ? 10 : e; f *= kg_p10[k]; e -= k; }
    while (e < 0) { int k = -e > 10 ? 10 : -e; f /= kg_p10[k]; e += k; }
    if (end) *end = (char *)p;
    return neg ? -f : f;
}
double kg_atof(const char *s) { return kg_strtod(s, 0); }

/* KG_FLOAT_MATH: sinf / cosf in single precision (Cephes-style, Cody-Waite reduction by pi/4 in 3 parts,
   minimax polynomials on [-pi/4, pi/4]); |x| > 8192 falls back to the C library */
#undef sinf
#undef cosf
#include <math.h>
static float kg_sc(float x, int cosine) {
    float s = 1.0f;
    if (x < 0) { x = -x; if (!cosine) s = -1.0f; }
    if (x > 8192.0f) return cosine ? cosf(x) : s * sinf(x);
    int j = (int)(x * 1.27323954473516f);
    float y = (float)j;
    if (j & 1) { j++; y += 1.0f; }
    j &= 7;
    if (cosine) { j = (j + 2) & 7; }
    if (j > 3) { s = -s; j -= 4; }
    float z = ((x - y * 0.78515625f) - y * 2.4187564849853515625e-4f) - y * 3.77489497744594108e-8f;
    float zz = z * z, r;
    if (j == 1 || j == 2)
        r = 1.0f - 0.5f * zz + zz * zz * (4.166664568298827e-2f + zz * (-1.388731625493765e-3f + zz * 2.443315711809948e-5f));
    else
        r = z + z * zz * (-1.6666654611e-1f + zz * (8.3321608736e-3f + zz * -1.9515295891e-4f));
    return s * r;
}
float kg_sinf(float x) { return kg_sc(x, 0); }
float kg_cosf(float x) { return kg_sc(x, 1); }
