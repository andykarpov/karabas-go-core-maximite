/* karabas: the fake PIC32 registers of kg_pic32.h (plain memory), with the few that must read a fixed value. */
#include "kg_pic32.h"
#define KG_SFR_DEF(n) volatile unsigned int n;
KG_SFR_REGS(KG_SFR_DEF)
KG_SFR_AUTO_REGS(KG_SFR_DEF)
#define KG_BITS_DEF(n) volatile __##n##bits_t n##bits;
KG_SFR_BITS_LIST(KG_BITS_DEF)
volatile unsigned int kg_port_regs[16 + 7 * 16 + 16];

__attribute__((constructor(101))) static void kg_pic32_init(void) {
    U1OTGSTAT = 1;              /* "5 V on the USB": the console of the board is always there */
    AD1CON1bits.DONE = 1;       /* an ADC conversion is always done (the pins read 0) */
}
