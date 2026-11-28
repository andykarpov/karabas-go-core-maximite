/* karabas: drive A: of the Maximite (its internal flash: the pages of Files.c in the array Flash, and the OPTION
   words) in the SDRAM, kept in the backup RAM file of the core (slot 1: <core dir>/saves/drivea.sav, core.json
   loader save_name; the firmware makes it, zeros, on the request of the core).
   - The file: sector i = bytes 512 i .. of Flash (linker section .nvm, __nvm_start .. __nvm_end), then one sector
     of the OPTION words; every byte inverted (a new file of zeros = erased flash, all 0xff).
   - At the start (before main): the request, the wait for the mount, all sectors read (none: an erased drive A:,
     nothing saved).
   - The flash writes of Main.c (FlashWrite: a word programmed = AND, a page of 4 KB erased) are done by the
     NVMIsError() at its end (kg_pic32.h), which marks the sectors dirty.
   - The tick (500 us) saves a dirty sector at a time once the writes have stopped for SAVE_IDLE_MS, at once when
     the mcu asks for a flush (before another core), then answers it; SoftReset saves all first. */
#include <string.h>
#include "kg_pic32.h"
#include "kg_blk.h"
#include "mmio.h"

extern volatile char __nvm_start[], __nvm_end[];
/* the OPTION words of the Maximite (in its .rodata, written by FlashWrite) */
extern const unsigned int KeyboardOption, TabOption, PalVgaOption, FontOption, VideoOption, CaseOption;
static volatile unsigned int *const opt[] = {
    (volatile unsigned int *)&KeyboardOption, (volatile unsigned int *)&TabOption,
    (volatile unsigned int *)&PalVgaOption, (volatile unsigned int *)&FontOption,
    (volatile unsigned int *)&VideoOption, (volatile unsigned int *)&CaseOption,
};
#define NOPT (int)(sizeof opt / sizeof opt[0])

#define SAVE_IDLE_MS 300
#define MOUNT_WAIT_MS (5 * KG_BOOT_PAUSE)  /* the first mount (the firmware may make the file first) */
#define EJECT_WAIT_MS (KG_BOOT_PAUSE / 2)  /* after a mount of size 0 (an eject first, or no file) */
#define MAXSEC 512

static uint32_t nsec;               /* the sectors of Flash; the file has nsec + 1 */
static volatile int ready;          /* the file is there and read: saves run */
static volatile uint32_t dirty[(MAXSEC + 1 + 31) / 32];
static volatile uint32_t last_wr_ms;
static int job_sec = -1, failed;
static uint8_t sbuf[512];

static void mark(uint32_t s) { dirty[s >> 5] |= 1u << (s & 31); }

/* sector s of the file into a buffer: inverted */
static void sector_out(uint32_t s, uint8_t *b) {
    if (s < nsec) { const volatile uint8_t *p = (const volatile uint8_t *)__nvm_start + 512 * s; for (int i = 0; i < 512; i++) b[i] = ~p[i]; }
    else { memset(b, 0, 512); for (int i = 0; i < NOPT; i++) { uint32_t w = ~*opt[i]; memcpy(b + 4 * i, &w, 4); } }
}
static void sector_in(uint32_t s, const uint8_t *b) {
    if (s < nsec) { volatile uint8_t *p = (volatile uint8_t *)__nvm_start + 512 * s; for (int i = 0; i < 512; i++) p[i] = ~b[i]; }
    else for (int i = 0; i < NOPT; i++) { uint32_t w; memcpy(&w, b + 4 * i, 4); *opt[i] = ~w; }
}

/* NVMIsError() of FlashWrite: do the operation it set up in NVMADDR / NVMCON / NVMDATA */
int kg_nvm_op(void) {
    uint32_t a = NVMADDR, op = NVMCON & 0xf;
    volatile uint8_t *s = (volatile uint8_t *)__nvm_start;
    if (op == 1) {                                          /* program a word: bits go 1 -> 0 only */
        volatile uint32_t *w = (volatile uint32_t *)(uintptr_t)(a & ~3u);
        *w &= NVMDATA;
    } else if (op == 4) {                                   /* erase a page */
        a &= ~4095u;
        memset((void *)(uintptr_t)a, 0xff, 4096);
    } else
        return 0;
    if (a >= (uint32_t)(uintptr_t)s && a < (uint32_t)(uintptr_t)__nvm_end) {
        uint32_t s0 = (a - (uint32_t)(uintptr_t)s) >> 9, n = op == 4 ? 8 : 1;
        for (uint32_t i = 0; i < n && s0 + i < nsec; i++) mark(s0 + i);
    } else
        for (int i = 0; i < NOPT; i++) if ((uintptr_t)opt[i] == (a & ~3u)) mark(nsec);
    last_wr_ms = MMIO_MS;
    NVMCON = 0;
    return 0;
}

/* ------------------------------------------------------------------ the saves (in the tick) */

static int next_dirty(void) {
    for (uint32_t i = 0; i < (nsec + 1 + 31) / 32; i++)
        if (dirty[i]) return (int)(32 * i + __builtin_ctz(dirty[i]));
    return -1;
}
static void saved(int ok) {
    if (!ok) { mark((uint32_t)job_sec); failed = 1; }
    job_sec = -1;
}
static int flushing;
void kg_drivea_tick(void) {
    blk_tick_poll();
    if (job_sec >= 0) return;
    if (!ready) {                                           /* nothing to save (no file, the start, SoftReset) */
        if (MMIO_BLK_STAT & BLK_FLUSH_REQ) MMIO_BLK_FLUSHED = 1;
        return;
    }
    if (MMIO_BLK_STAT & BLK_FLUSH_REQ) flushing = 1;
    int s = next_dirty();
    if (s < 0 || blk_size(BLK_A) < nsec + 1 || (failed && flushing)) {
        if (flushing) { MMIO_BLK_FLUSHED = (s < 0 && !failed) ? 1 : 2; flushing = 0; failed = 0; }
        return;
    }
    if (!flushing && MMIO_MS - last_wr_ms < SAVE_IDLE_MS) return;
    if (!blk_tick_free()) return;
    dirty[s >> 5] &= ~(1u << (s & 31));                     /* a write during the save marks it again */
    sector_out((uint32_t)s, sbuf);
    job_sec = s;
    blk_tick_write(BLK_A, (uint32_t)s, sbuf, saved);
}

/* the main program: save all now (SoftReset) */
void kg_drivea_flush(void) {
    if (!ready || blk_size(BLK_A) < nsec + 1) return;
    unsigned st = INTDisableInterrupts();
    ready = 0;                                              /* the tick stays out */
    if (st) INTEnableInterrupts();
    while (job_sec >= 0) blk_tick_poll();
    int s;
    while ((s = next_dirty()) >= 0) {
        dirty[s >> 5] &= ~(1u << (s & 31));
        sector_out((uint32_t)s, sbuf);
        if (blk_write(BLK_A, (uint32_t)s, sbuf) < 0) break;
    }
    ready = 1;
}

/* ------------------------------------------------------------------ the start */

__attribute__((constructor(103))) static void kg_drivea_init(void) {
    nsec = (uint32_t)(__nvm_end - __nvm_start) / 512;
    if (nsec > MAXSEC) nsec = MAXSEC;
    memset((void *)__nvm_start, 0xff, (size_t)(__nvm_end - __nvm_start));
    memset((void *)dirty, 0, sizeof dirty);
    ready = 0; job_sec = -1; failed = 0; flushing = 0;
    unsigned m0 = blk_mounts(BLK_A);
    MMIO_BLK_BK = nsec + 1;
    uint32_t t0 = MMIO_MS, wait = MOUNT_WAIT_MS;
    for (;;) {
        unsigned m = blk_mounts(BLK_A);
        if (m != m0) {
            m0 = m;
            if (blk_size(BLK_A) >= nsec + 1) break;
            t0 = MMIO_MS; wait = EJECT_WAIT_MS;              /* size 0: the image may follow */
        }
        if (MMIO_MS - t0 > wait) return;                    /* no file: drive A: in the RAM only */
    }
    for (uint32_t s = 0; s <= nsec; s++) {
        if (blk_read(BLK_A, s, sbuf) < 0) return;           /* keep it erased, save nothing (a bad file) */
        sector_in(s, sbuf);
    }
    ready = 1;
}
