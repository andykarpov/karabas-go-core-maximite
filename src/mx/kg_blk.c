/* karabas: the sector requests of mm_blk (kg_blk.h). */
#include <string.h>
#include "kg_blk.h"
#include "kg_pic32.h"
#include "mmio.h"

#define BLK_TIMEOUT_MS 2000         /* kg_l2_img ends every request (its retries: ~0.3 s); this is a guard only */

static volatile int main_in;        /* the main program is in a request (or waits for the tick's one) */
static volatile int tick_job;       /* a write of the tick is in the port */
static void (*tick_done)(int ok);

static void buf_put(const void *src) {
    volatile uint32_t *b = MMIO_BLK_BUF;
    const uint8_t *s = (const uint8_t *)src;
    for (int i = 0; i < 128; i++, s += 4) { uint32_t w; memcpy(&w, s, 4); b[i] = w; }
}
static void buf_get(void *dst) {
    volatile uint32_t *b = MMIO_BLK_BUF;
    uint8_t *d = (uint8_t *)dst;
    for (int i = 0; i < 128; i++, d += 4) { uint32_t w = b[i]; memcpy(d, &w, 4); }
}

void blk_tick_poll(void) {
    if (!tick_job || (MMIO_BLK_STAT & BLK_BUSY)) return;
    tick_job = 0;
    if (tick_done) tick_done(!(MMIO_BLK_STAT & BLK_ERR));
}

int blk_tick_free(void) { return !main_in && !tick_job; }

void blk_tick_write(int slot, uint32_t lba, const void *buf, void (*done)(int ok)) {
    buf_put(buf);
    MMIO_BLK_LBA = lba;
    tick_done = done;
    tick_job = 1;
    MMIO_BLK_CMD = 2u | ((unsigned)slot << 4);
}

/* the main program: take the port (a write of the tick in it is finished first) */
static void take(void) {
    main_in = 1;
    for (;;) {
        unsigned s = INTDisableInterrupts();
        blk_tick_poll();
        int j = tick_job;
        if (s) INTEnableInterrupts();
        if (!j) return;
    }
}

static int request(int slot, uint32_t lba, unsigned cmd) {
    MMIO_BLK_LBA = lba;
    MMIO_BLK_CMD = cmd | ((unsigned)slot << 4);
    uint32_t t0 = MMIO_MS;
    while (MMIO_BLK_STAT & BLK_BUSY)
        if (MMIO_MS - t0 > BLK_TIMEOUT_MS) return -1;
    return (MMIO_BLK_STAT & BLK_ERR) ? -1 : 0;
}

int blk_read(int slot, uint32_t lba, void *buf) {
    if (lba >= blk_size(slot)) return -1;
    take();
    int r = request(slot, lba, 1u);
    if (r == 0) buf_get(buf);
    main_in = 0;
    return r;
}

int blk_write(int slot, uint32_t lba, const void *buf) {
    if (lba >= blk_size(slot)) return -1;
    take();
    buf_put(buf);
    int r = request(slot, lba, 2u);
    main_in = 0;
    return r;
}

uint32_t blk_size(int slot) { return MMIO_BLK_SIZE(slot); }
unsigned blk_mounts(int slot) { return (MMIO_BLK_MOUNTS >> (8 * slot)) & 0xffu; }
int blk_wp(int slot) { return (MMIO_BLK_MOUNTS >> (16 + slot)) & 1u; }
