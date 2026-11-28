/* karabas: the sound hardware of the Colour Maximite as Audio.c drives it (kg_pic32.h), on mm_pwm.v (docs/PLAN.md Ф4).
   - Timer 2 = the PWM period (its prescaler 1 or 64), OC2 / OC4 = the duty of the right / left output: written to the
     registers of mm_pwm in clocks of the board (bus cycles of the 80 MHz PIC32 x 75 / 80).
   - Timer 1 = the sample interrupt of TONE (100 kHz: a sine) and PLAYMOD (39 kHz: the mixer): T1Interrupt() of Audio.c
     is called from the 500 us tick until the fifo of mm_pwm holds FIFO_FILL samples; the duties it writes go into the
     fifo (one pair per call) as the level the RC filter of the Maximite makes of them, (2 duty - period) / period at
     about -6 dB (an off output: 0), which mm_pwm plays at the rate of timer 1. */
#include <stdint.h>
#include "kg_pic32.h"
#include "mmio.h"

void T1Interrupt(void);

#define FIFO_FILL 160                     /* 1.6 ms of TONE, 4 ms of PLAYMOD: more than a tick */
static unsigned t2_ps = 1, t2_pr, t2_on;
static unsigned oc_on[2], oc_d[2];
static unsigned t1_per, t1_ie;
int kg_capture;
unsigned kg_cap_d[2];
static int32_t lv_p = 1, lv_r = 1 << 30;     /* the period of level() and 2^30 / period (no division per sample) */
/* the level of a duty: (2 duty - period) / period x 16384; |2 duty - period| <= period: the product fits 32 bits */
static inline int32_t level(int ch, unsigned duty) {
    int32_t p = (int32_t)t2_pr + 1;
    if (!oc_on[ch] || !t2_on) return 0;
    if (p != lv_p) { lv_p = p; lv_r = (int32_t)((1u << 30) / (uint32_t)p); }
    if ((int32_t)duty > p) duty = (unsigned)p;
    return ((2 * (int32_t)duty - p) * lv_r) >> 16;
}

static uint32_t clocks(uint64_t bus) { uint64_t c = bus * 15 / 16; return c > 0xffffff ? 0xffffff : (uint32_t)c; }
/* a carrier above 20 kHz (4000 bus cycles): its level (the RC filter of the Maximite) instead of the PWM */
static void put_level(void) {
    int lm = t2_on && (uint64_t)(t2_pr + 1) * t2_ps < 4000;
    if (lm) MMIO_PWM_LEVEL = ((uint32_t)level(1, oc_d[1]) << 16) | ((uint32_t)level(0, oc_d[0]) & 0xffff);
    MMIO_PWM_LMODE = lm;
}
static void put_per(void) { MMIO_PWM_PER = t2_on ? clocks((uint64_t)(t2_pr + 1) * t2_ps) : 0; put_level(); }
static void put_duty(int ch) { MMIO_PWM_DUTY(ch) = (oc_on[ch] ? PWM_ON : 0) | clocks((uint64_t)oc_d[ch] * t2_ps); put_level(); }

void kg_t2_open(unsigned cfg, unsigned period) {
    t2_ps = (cfg & 0x0070) == T2_PS_1_64 ? 64 : 1;
    t2_pr = period & 0xffff;
    t2_on = (cfg & T2_ON) != 0;
    put_per();
    put_duty(0); put_duty(1);
}
void kg_t2_period(unsigned period) { t2_pr = period & 0xffff; put_per(); }
void kg_t2_close(void) { t2_on = 0; put_per(); }

void kg_oc_open(int ch, unsigned duty) { oc_on[ch] = 1; oc_d[ch] = duty; put_duty(ch); }
void kg_oc_close(int ch) { oc_on[ch] = 0; put_duty(ch); }
void kg_oc_duty(int ch, unsigned duty) { oc_d[ch] = duty; put_duty(ch); }

void kg_t1_open(unsigned cfg, unsigned period) {
    t1_per = (cfg & T1_ON) ? period + 1 : 0;
    MMIO_SMP_PER = t1_per ? clocks(t1_per) : 0;
}
void kg_t1_close(void) { t1_per = 0; MMIO_SMP_PER = 0; }
void kg_t1_ie(int on) { t1_ie = on; }

/* the tick (interrupts off): keep the fifo of timer 1 filled */
void kg_audio_tick(void) {
    if (!t1_per || !t1_ie) return;
    int n = FIFO_FILL - (int)MMIO_SMP_LEVEL;
    kg_cap_d[0] = oc_d[0]; kg_cap_d[1] = oc_d[1];
    kg_capture = 1;
    for (; n > 0; n--) {
        T1Interrupt();
        if (!t1_per || !t1_ie) break;                   /* stopped by it */
        MMIO_SMP_PUSH = ((uint32_t)level(1, kg_cap_d[1]) << 16) | ((uint32_t)level(0, kg_cap_d[0]) & 0xffff);
    }
    kg_capture = 0;
    oc_d[0] = kg_cap_d[0]; oc_d[1] = kg_cap_d[1];
}
