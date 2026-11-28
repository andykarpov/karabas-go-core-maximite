/* karabas: the board under the Maximite port of MMBasic (docs/PLAN.md Ф2).
   - The tick: the timer interrupt of mm_soc every 500 us runs T4Interrupt() of Timers.c (as the PIC32 timer 4
     did: it polls the "USB" = the console of the board, counts the ms timers, SETTICK, the cursor blink ...),
     while mT4IntEnable(1).
   - The keyboard: each PS/2 byte of the board (set 2) is clocked into CNInterrupt() of Keyboard.c on its two
     fake pins (start bit, 8 data bits, odd parity, stop bit), so its layouts, function keys and Ctrl-C work.
   - The video: the plane buffers, CLine and the mode of Video.c go to the registers of mm_video at every tick
     (written when they change).
   - The USB CDC calls of Main.c (kg_usb.h) on the console port; the core timer, interrupts on / off, reset.
   - Ф4 sound (kg_audio.c): the tick fills the sample fifo of mm_pwm (T1Interrupt of Audio.c).
   - Ф3 storage (kg_blk.c, kg_fsio.c, kg_drivea.c): the tick saves drive A:, tells Files.c about a new SD card image
     (SDCardRemoved: it mounts it again) and sets the card pins of Timers.c / Files.c (SD_CD = no image, SD_WE =
     write protected). */
#include <stdint.h>
#include "kg_pic32.h"
#include "kg_usb.h"
#include "MMBasic_Includes.h"
#include "Hardware_Includes.h"
#include "mmio.h"
#include "kg_blk.h"

void T4Interrupt(void);
void kg_drivea_tick(void);
void kg_drivea_flush(void);
void kg_audio_tick(void);
void CNInterrupt(void);

/* ------------------------------------------------------------------ interrupts */

#define TICK_US 500
static volatile int t4_on;
static int irq_ready;
static volatile int in_trap;                   /* the tick runs: interrupts stay off (T1Interrupt of Audio.c turns them on) */
void mT4IntEnable(int on) { t4_on = on; }
void mT5IntEnable(int on) { (void)on; }       /* the timer 5 of the serial ports: not used */

unsigned int INTDisableInterrupts(void) {
    unsigned int s;
    __asm__ volatile ("csrrc %0, mstatus, 8" : "=r"(s) :: "memory");
    return s & 8;
}
void INTEnableInterrupts(void) { if (irq_ready && !in_trap) __asm__ volatile ("csrs mstatus, 8" ::: "memory"); }

/* the core timer: 40 MHz (SYSCLK / 2 of the Maximite) from the clock counter of the board (75 MHz) */
static uint32_t ct_last, ct_val, ct_rem, ct_reads;
unsigned int ReadCoreTimer(void) {
    uint32_t c = MMIO_CYCLES, d = c - ct_last;
    ct_last = c;
    uint64_t x = (uint64_t)d * 8 + ct_rem;   /* 40 / 75 = 8 / 15 */
    ct_val += (uint32_t)(x / 15);
    ct_rem = (uint32_t)(x % 15);
    /* the low 4 bits count the reads: a loop waiting for them to be 0 (Video.c SetupSPI) gets there within
       16 reads, whatever the time its own iterations take */
    return (ct_val & ~15u) | (++ct_reads & 15u);
}
void WriteCoreTimer(unsigned int v) { ReadCoreTimer(); ct_val = v; }

void SoftReset(void) {
    extern void _start(void);
    kg_drivea_flush();
    __asm__ volatile ("csrc mstatus, 8" ::: "memory");
    MMIO_TEN = 0;
    _start();
    for (;;) ;
}

/* ------------------------------------------------------------------ keyboard */

static void ps2_clock(int d) {
    P_PS2DAT = d;
    P_PS2CLK = 0;
    CNInterrupt();
    P_PS2CLK = 1;
}
static void ps2_byte(unsigned b) {
    int par = 1;
    ps2_clock(0);                                            /* start */
    for (int i = 0; i < 8; i++) { int d = (b >> i) & 1; par ^= d; ps2_clock(d); }
    ps2_clock(par);                                          /* odd parity */
    ps2_clock(1);                                            /* stop */
}

/* ------------------------------------------------------------------ video */

static uint32_t v_last[6] = { 1, 1, 1, 1, 1, 1 };
static void vreg(int i, volatile uint32_t *r, uint32_t v) { if (v_last[i] != v) { v_last[i] = v; *r = v; } }
static uint32_t vb(void *p) { return p ? (VB_ON | ((uint32_t)(uintptr_t)p >> 1)) : 0; }
/* CLine outside the SRAM (the editor keeps it on the C stack, in the SDRAM): the video reads a copy in the SRAM,
   refreshed every 16 ms */
#define CLINE_SHADOW ((char *)0x00050000)      /* just above the RAM of MMBasic (link_mx.ld _stack) */
static int cl_tick;
static void video_sync(void) {
    vreg(0, &MMIO_VBASE(0), vb(VideoBufRed));
    vreg(1, &MMIO_VBASE(1), vb(VideoBufGrn));
    vreg(2, &MMIO_VBASE(2), vb(VideoBufBlu));
    vreg(3, &MMIO_VMODE, ModeC == 4 ? 1 : 0);
    char *cl = CLine;
    if (cl && (uintptr_t)cl >= 0x00400000u) {
        if (++cl_tick >= 32 || v_last[4] != (VB_ON | (uint32_t)(uintptr_t)CLINE_SHADOW)) {
            cl_tick = 0;
            memcpy(CLINE_SHADOW, cl, VBuf > 0 && VBuf <= 432 ? VBuf : 432);
        }
        cl = CLINE_SHADOW;
    }
    vreg(4, &MMIO_VCLINE, cl ? (VB_ON | (uint32_t)(uintptr_t)cl) : 0);
}

/* ------------------------------------------------------------------ the SD card image */

static unsigned sd_mounts;
static void sd_tick(void) {
    unsigned m = blk_mounts(BLK_SD);
    if (m != sd_mounts) { sd_mounts = m; SDCardRemoved = true; }   /* another image (or none): mount it again */
    PORTDbits.RD5 = blk_size(BLK_SD) == 0;                         /* SD_CD: 1 = no card */
    PORTDbits.RD6 = blk_wp(BLK_SD);                                /* SD_WE: 1 = write protected */
}

/* ------------------------------------------------------------------ the trap */

static uint32_t next_us;
void kg_trap(uint32_t cause, uint32_t epc, uint32_t tval) {
    if (cause == 0x80000007u) {
        next_us += TICK_US;
        if ((int32_t)(MMIO_US - next_us) > 10 * TICK_US) next_us = MMIO_US + TICK_US;   /* fell behind: no burst */
        MMIO_TCMP = next_us;
        int b;
        while ((b = (int)MMIO_KBD) >= 0) ps2_byte(b & 0xff);
        in_trap = 1;
        sd_tick();
        kg_drivea_tick();
        if (t4_on) T4Interrupt();
        kg_audio_tick();
        video_sync();
        in_trap = 0;
        return;
    }
    /* anything else: a bug of the port; tell the console and stop */
    char m[80];
    snprintf(m, sizeof m, "\r\nTRAP cause %lx pc %08lx tval %08lx\r\n", (unsigned long)cause, (unsigned long)epc, (unsigned long)tval);
    for (char *p = m; *p; p++) { for (int i = 0; i < 20000 && (MMIO_STAT & 1); i++) ; MMIO_UART = (unsigned char)*p; }
    MMIO_EXIT = 0x7f;
    for (;;) ;
}

__attribute__((constructor(102))) static void kg_mx_init(void) {
    extern void kg_trap_entry(void);
    t4_on = 0;
    P_PS2CLK = 1; P_PS2DAT = 1;
    sd_mounts = blk_mounts(BLK_SD);
    PORTDbits.RD5 = blk_size(BLK_SD) == 0;
    PORTDbits.RD6 = blk_wp(BLK_SD);
    __asm__ volatile ("csrw mtvec, %0" :: "r"(kg_trap_entry));
    __asm__ volatile ("csrs mie, %0" :: "r"(1u << 7));       /* MTIE */
    next_us = MMIO_US + TICK_US;
    MMIO_TCMP = next_us;
    MMIO_TEN = 1;
    irq_ready = 1;
    __asm__ volatile ("csrs mstatus, 8" ::: "memory");
}

/* ------------------------------------------------------------------ the USB CDC of Main.c = the console */

int USBDeviceState = CONFIGURED_STATE;
int USBSuspendControl = 0;
void USBDeviceInit(void) { }
void USBDeviceTasks(void) { }
int USBGetDeviceState(void) { return CONFIGURED_STATE; }
unsigned char getsUSBUSART(char *buf, unsigned char len) {
    unsigned char n = 0;
    while (n < len) { int c = (int)MMIO_UART_IN; if (c < 0) break; buf[n++] = (char)c; }
    return n;
}
void putUSBUSART(char *buf, unsigned char len) {
    for (unsigned char i = 0; i < len; i++) {
        for (int k = 0; k < 20000 && (MMIO_STAT & 1); k++) ;
        if (!(MMIO_STAT & 1)) MMIO_UART = (unsigned char)buf[i];
    }
}
int mUSBUSARTIsTxTrfReady(void) { return 1; }
void CDCTxService(void) { }
void CDCInitEP(void) { }
void USBCheckCDCRequest(void) { }

/* ------------------------------------------------------------------ for the C library (crt0_hw.S, syscalls.c) */

char *kg_argv[] = { "mmb", 0 };
void kg_con_putc(int c) { MMputchar((char)c); }   /* printf of the C library: the screen and the console */
