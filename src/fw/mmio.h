/* Ф0 bench MMIO (../sim/iss.cpp) and the Ф1 board (mm_soc.v). SRAM 4 MB at 0x00000000, SDRAM 32 MB at 0x10000000,
   MMIO at 0x80000000 (VexRiscv IO range = bit 31, uncached). */
#pragma once
#include <stdint.h>
#define MMIO_REG(o) (*(volatile uint32_t *)(0x80000000u + (o)))
#define MMIO_UART     MMIO_REG(0x00) /* write: console byte */
#define MMIO_MARK     MMIO_REG(0x04) /* write: the sim prints its counters since the last mark */
#define MMIO_EXIT     MMIO_REG(0x08) /* write: stop with this code */
#define MMIO_CYCLES   MMIO_REG(0x0c) /* read: modelled clock cycles, low 32 bits */
#define MMIO_MS       MMIO_REG(0x1c) /* read: modelled milliseconds (cycles / MHz / 1000) */
#define MMIO_FILESIZE MMIO_REG(0x20) /* read: size of the program file at FILE_BASE */
#define MMIO_UART_IN  MMIO_REG(0x24) /* read: next console input byte, -1 = end of input (board: none now) */
/* Ф1 board (mm_soc.v): the same offsets where they mean the same, plus */
#define MMIO_STAT     MMIO_REG(0x28) /* read: bit 0 console output full, 1 console input waiting, 2 keyboard byte waiting */
#define MMIO_KBD      MMIO_REG(0x2c) /* read: next PS/2 byte (set 2), -1 = none */
#define MMIO_VSCROLL  MMIO_REG(0x30) /* write: first frame line shown (0..431) */
#define MMIO_US       MMIO_REG(0x40) /* read: microseconds */
#define MMIO_SW       MMIO_REG(0x50) /* read: OSD switches */
#define FB_PLANE(p)   ((volatile uint32_t *)(0x00000000u + 25920u * (p))) /* the frame: plane 0 R, 1 G, 2 B */
/* Ф2 video registers (mm_video.v): the plane buffers of the Maximite as SRAM halfword addresses, bit 31 = on
   (off: the plane shows 0), the scan line colour table (CLine of Video.c: a byte per screen line, bits 2..0
   = R G B on), the mode (bit 0: mode 4 = 240 x 216, pixels and lines doubled, a line of 9 words of which
   8 are shown, the first 16 bits are the left border) */
#define MMIO_VBASE(p) MMIO_REG(0x34 + 4 * (p)) /* write: plane p (0 R, 1 G, 2 B) */
#define MMIO_TCMP     MMIO_REG(0x44) /* write: the timer interrupt when US - TCMP >= 0 (and TEN) */
#define MMIO_TEN      MMIO_REG(0x48) /* write: bit 0 enables the timer interrupt */
#define MMIO_VMODE    MMIO_REG(0x54) /* write: bit 0 mode 4 */
#define MMIO_VCLINE   MMIO_REG(0x58) /* write: CLine as an SRAM byte address, bit 31 = on */
#define VB_ON         0x80000000u
/* Ф3 storage and clock (mm_blk.v): slot 0 the SD card image (B:), slot 1 drive A: (drivea.sav); a request moves
   the sector buffer (512 bytes at MMIO_BLK_BUF) to / from the image */
#define MMIO_BLK_LBA     MMIO_REG(0x60) /* write: the sector */
#define MMIO_BLK_CMD     MMIO_REG(0x64) /* write: bit 0 read, bit 1 write, bits 6..4 the slot */
#define MMIO_BLK_STAT    MMIO_REG(0x68) /* read: bit 0 busy, 1 the last request failed, 2 the mcu asks for a flush */
#define MMIO_BLK_SIZE(s) MMIO_REG(0x6c + 4 * (s)) /* read: the sectors of the image in slot s (0 = none) */
#define MMIO_BLK_MOUNTS  MMIO_REG(0x74) /* read: bits 7..0 / 15..8 mounts of slot 0 / 1, bit 16 / 17 write protected */
#define MMIO_BLK_BK      MMIO_REG(0x78) /* write: ask for the backup RAM file in slot 1, the size in sectors */
#define MMIO_BLK_FLUSHED MMIO_REG(0x7c) /* write: the answer to the flush (1 done, 2 a write failed) */
#define MMIO_RTC_A       MMIO_REG(0x80) /* write: the clock register (DS1307: 0 seconds .. 6 year, BCD; 7 control) */
#define MMIO_RTC         MMIO_REG(0x84) /* read / write: its value */
#define MMIO_BLK_BUF     ((volatile uint32_t *)0x80000800u)
#define BLK_BUSY 1u
#define BLK_ERR  2u
#define BLK_FLUSH_REQ 4u
/* Ф4 sound (mm_pwm.v): the two PWM outputs of the Maximite (timer 2 + OC2 right / OC4 left) and the samples of its
   timer 1 (a fifo), all in clocks of the CPU (75 MHz) */
#define MMIO_PWM_PER     MMIO_REG(0x88) /* write: the PWM period (0 = off) */
#define MMIO_PWM_DUTY(c) MMIO_REG(0x8c + 4 * (c)) /* write: { bit 31 on, the duty }: 0 OC2 (right), 1 OC4 (left) */
#define MMIO_SMP_PER     MMIO_REG(0x94) /* write: the clocks between the fifo samples (0 = off, the fifo emptied) */
#define MMIO_SMP_PUSH    MMIO_REG(0x98) /* write: { left [31:16], right [15:0] } signed samples */
#define MMIO_SMP_LEVEL   MMIO_REG(0x9c) /* read: the samples in the fifo (255 max) */
#define MMIO_PWM_LEVEL   MMIO_REG(0xa0) /* write: { left [31:16], right [15:0] } signed: the output while LMODE */
#define MMIO_PWM_LMODE   MMIO_REG(0xa4) /* write: bit 0: a carrier above 20 kHz, its level instead of the PWM */
#define PWM_ON 0x80000000u
#define FILE_BASE  0x00380000u       /* the .bas file (SRAM), loaded by the sim */
#define FILE_MAX   0x00080000u
