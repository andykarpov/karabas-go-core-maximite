#!/bin/sh
# Unpacks the MMBasic 4.5 source zip (not in git: its licence forbids distributing the source or the objects)
# into $2 (gitignored) and applies the build fixes for gcc (host and rv32) as scripted edits.
#   prep.sh <MMBasicSource.zip> <out dir>
set -eu
ZIP=${1:?zip}; OUT=${2:?out dir}
case "$OUT" in */mmsrc) ;; *) echo "out dir must end in /mmsrc"; exit 2;; esac
rm -rf "${OUT:?}"
mkdir -p "$OUT"
unzip -q "$ZIP" 'MMBasic/*' 'DOS/*' -d "$OUT"
D="$OUT/DOS/DOS_Source"
# Windows paths in #include
sed -i 's|"\.\.\\\.\.\\MMBasic\\|"|' "$D"/*.c
# PIC32 (XC32) math is single precision: keep sinf / logf ... (DOS maps them to double for Watcom)
sed -i 's|^#if !defined(MSVCC)\r\?$|#if 0 /* karabas: float math as on the PIC32 */|' "$D/Hardware_Includes.h"
# POSIX mkdir, the ms timer of the port (TIMER / PAUSE)
sed -i -e 's|mkdir(p);|mkdir(p, 0777);|' -e 's|clock()|kg_clock_ms()|g' "$D/DOS_IO.c"
grep -q kg_clock_ms "$D/DOS_IO.c"
grep -q "karabas: float math" "$D/Hardware_Includes.h"
"$(dirname "$0")/fast.py" "$OUT"
echo "prepared $OUT"
