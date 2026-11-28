/* karabas: the sector requests of mm_blk (src/rtl/mm_blk.v) for drive B: (FatFs, the main program) and drive A:
   (kg_drivea.c: its saves run in the tick). One request at a time: the tick starts a write only while the main
   program does not use the port, and the main program finishes a write of the tick before its own. */
#pragma once
#include <stdint.h>
#define BLK_SD 0                    /* slot 0: the SD card image (B:) */
#define BLK_A  1                    /* slot 1: drivea.sav (A:) */
/* the main program: read / write a sector (buf: 512 bytes); 0 done, -1 failed (no image, a bad sector, the link) */
int blk_read(int slot, uint32_t lba, void *buf);
int blk_write(int slot, uint32_t lba, const void *buf);
/* the tick (interrupts off): may it start a write now (the port free, the main program not in a request)? */
int blk_tick_free(void);
/* the tick: start a write of a sector (blk_tick_free first); done(ok) is called by a later tick (or by the main
   program before its own request) when it has ended */
void blk_tick_write(int slot, uint32_t lba, const void *buf, void (*done)(int ok));
/* the tick: end a write of the tick when the port has finished it */
void blk_tick_poll(void);
/* the sectors of the image in a slot (0 = none), the mount count (changes with each mount), write protected */
uint32_t blk_size(int slot);
unsigned blk_mounts(int slot);
int blk_wp(int slot);
