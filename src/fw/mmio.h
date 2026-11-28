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
#define FILE_BASE  0x00380000u       /* the .bas file (SRAM), loaded by the sim */
#define FILE_MAX   0x00080000u
