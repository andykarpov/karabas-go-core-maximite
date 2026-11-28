/* karabas: the RTC of the Colour Maximite (a DS1307 at 0x68 on its I2C bus 2, Main.c ReadRTC / WriteRTC) on the clock
   registers of the board: kg_l2_rtc of kg_mcu2 with the firmware in its DS1307 mode (core.json rtc_mode 1: registers
   0 seconds .. 6 year in BCD, 7 control; set from the clock of the board every 500 ms, a write of the core sets it).
   The I2C calls of the peripheral library (kg_pic32.h) are a little state machine: start, the address (write or
   read), the register pointer, the data bytes (pointer + 1 each). */
#include "kg_pic32.h"
#include "mmio.h"

enum { I_ADDR, I_PTR, I_WR, I_RD, I_NONE };
static int state = I_NONE, ack, ptr;
static int waited;

int kg_i2c_start(void) { state = I_ADDR; return 0; }
int kg_i2c_ack(void) { return ack; }

int kg_i2c_send(int b) {
    b &= 0xff;
    switch (state) {
    case I_ADDR:
        ack = (b >> 1) == 0x68;
        state = !ack ? I_NONE : (b & 1) ? I_RD : I_PTR;
        break;
    case I_PTR: ptr = b & 63; state = I_WR; ack = 1; break;
    case I_WR: MMIO_RTC_A = (uint32_t)ptr; MMIO_RTC = (uint32_t)b; ptr = (ptr + 1) & 63; ack = 1; break;
    default: ack = 0; break;
    }
    return 0;
}

int kg_i2c_get(void) {
    if (!waited) {
        /* the first read after the start: the firmware sets the registers soon after the core starts (the date
           is 0 until then); the Maximite reads the time once, at its start */
        waited = 1;
        uint32_t t0 = MMIO_MS;
        for (;;) { MMIO_RTC_A = 4; if (MMIO_RTC != 0 || MMIO_MS - t0 > 2u * KG_BOOT_PAUSE) break; }
    }
    MMIO_RTC_A = (uint32_t)ptr;
    int v = (int)(MMIO_RTC & 0xff);
    ptr = (ptr + 1) & 63;
    return v;
}

/* the time for FatFs (the FAT time stamps of drive B:) */
static int bcd(int r) { MMIO_RTC_A = (uint32_t)r; int v = (int)(MMIO_RTC & (r == 0 ? 0x7f : 0xff)); return (v >> 4) * 10 + (v & 15); }
uint32_t get_fattime(void) {
    int y = bcd(6), mo = bcd(5), d = bcd(4), h = bcd(2) % 24, mi = bcd(1), s = bcd(0);
    if (mo < 1 || mo > 12 || d < 1) { y = 26; mo = 1; d = 1; }
    return ((uint32_t)(y + 20) << 25) | ((uint32_t)mo << 21) | ((uint32_t)d << 16) | ((uint32_t)h << 11) | ((uint32_t)mi << 5) | (uint32_t)(s / 2);
}
