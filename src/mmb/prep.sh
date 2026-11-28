#!/bin/sh
# Unpacks the MMBasic 4.5 source zip (not in git: its licence forbids distributing the source or the objects)
# into $2 (gitignored) and applies the build fixes for gcc (host and rv32) as scripted edits.
#   prep.sh <MMBasicSource.zip> <out dir>
set -eu
ZIP=${1:?zip}; OUT=${2:?out dir}
case "$OUT" in */mmsrc) ;; *) echo "out dir must end in /mmsrc"; exit 2;; esac
rm -rf "${OUT:?}"
mkdir -p "$OUT"
unzip -q "$ZIP" 'MMBasic/*' 'DOS/*' 'Maximite/*' -d "$OUT"
D="$OUT/DOS/DOS_Source"
# Windows paths in #include
sed -i 's|"\.\.\\\.\.\\MMBasic\\|"|' "$D"/*.c
# PIC32 (XC32) math is single precision: keep sinf / logf ... (DOS maps them to double for Watcom)
sed -i 's|^#if !defined(MSVCC)\r\?$|#if 0 /* karabas: float math as on the PIC32 */|' "$D/Hardware_Includes.h"
# POSIX mkdir, the ms timer of the port (TIMER / PAUSE)
sed -i -e 's|mkdir(p);|mkdir(p, 0777);|' -e 's|clock()|kg_clock_ms()|g' "$D/DOS_IO.c"
grep -q kg_clock_ms "$D/DOS_IO.c"
grep -q "karabas: float math" "$D/Hardware_Includes.h"
# the Maximite port (Ф2): Linux names (case), no Microchip MDD / USB stacks (their licence: Microchip parts only):
# the SD card headers -> our FSIO-shaped kg_fsio.h (src/mx)
X="$OUT/Maximite/MMSource"
cp "$X/serial.h" "$X/Serial.h"
sed -i -e 's|#include "./SDCard/SDCard.h"|#include "kg_fsio.h"|' -e 's|#include "./SDCard/FSconfig.h"||' "$X/Hardware_Includes.h"
grep -q kg_fsio.h "$X/Hardware_Includes.h"
# the USB stack of Main.c -> kg_usb.h (src/mx: the same calls on the console port of the board)
sed -i -e '/#include ".\/USB\//d' -e 's|^extern void USBDeviceTasks(void);|#include "kg_usb.h"|' "$X/Main.c"
grep -q kg_usb.h "$X/Main.c"
# the RAM of MMBasic (program, variables, heap, video buffers): a block of the board SRAM (src/mx/link_mx.ld:
# _splim / _stack around it; not at 0: a video buffer there would read as NULL)
sed -i -e 's|^#define MEMSIZE         (128 \*1024)|#define MEMSIZE         KG_MEMSIZE|' -e 's|^#define RAMSTART        0xA0000000|#define RAMSTART        KG_RAMSTART|' "$X/Memory.c"
grep -q KG_MEMSIZE "$X/Memory.c" && grep -q KG_RAMSTART "$X/Memory.c"
# the settle pause at the start (1 s): KG_BOOT_PAUSE ms (the Verilator build of the port: shorter)
sed -i 's|while(PauseTimer < 1000);;|while(PauseTimer < KG_BOOT_PAUSE);;|' "$X/Main.c"
grep -q KG_BOOT_PAUSE "$X/Main.c"
# the I/O pin table points at the PORT registers by address (0xbf886010 = PORTA): the fake ports of kg_pic32.c
sed -i 's|(volatile unsigned int \*)0xbf886010|(kg_port_regs + 16)|' "$X/IOPorts/IOPorts - ColourMM.h"
grep -q kg_port_regs "$X/IOPorts/IOPorts - ColourMM.h"
"$(dirname "$0")/../mx/gen_bits.py" "$X" "$OUT"
"$(dirname "$0")/fast.py" "$OUT"
echo "prepared $OUT"
