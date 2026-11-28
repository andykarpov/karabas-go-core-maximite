#!/bin/bash
# Ф1.1: the board firmware on the SoC RTL (tb_rtl) and on the ISS with the same console input: the console
# text must match, and the 480x432 picture of the RTL video (x 80, y 24 of the 640x480 frame) must equal the
# frame of the ISS; then the keyboard: PS/2 set 2 bytes typing  print 6*7 <Enter>  must answer 42.
#   run_rtl.sh [core]   (default VexRiscv_16k2wd; needs ../fw make hw, ./iss, obj_rtl_<core>/tb_rtl)
set -eu
cd "$(dirname "$0")"
C=${1:-VexRiscv_16k2wd}; B=../../build/hw/mmb-hw.bin; T=../../build/rtl; mkdir -p $T
printf 'print "Hello, Karabas!"\nfor i=1 to 40: print i, i*i: next\n10 print "line"\nlist\nrun\n' > $T/in.txt
nice -n 19 ./obj_rtl_$C/tb_rtl $B --stdin $T/in.txt --max 200 --shot $T/rtl.ppm | tr -d '\r' > $T/rtl.txt
./iss $B --org 0x10000000 --stdin $T/in.txt --max 300 --shot $T/iss.ppm 2>/dev/null | tr -d '\r' > $T/iss.txt
tail -1 $T/rtl.txt
head -n -2 $T/rtl.txt > $T/rtl_con.txt
# the ISS echoes nothing after its last prompt either: compare the common text
cmp -s $T/rtl_con.txt <(head -c $(stat -c %s $T/rtl_con.txt) $T/iss.txt) && echo "console: RTL = ISS" || { echo "console differs"; exit 1; }
python3 - $T <<'PY'
import sys
T = sys.argv[1]
def ppm(f):
    d = open(f, 'rb').read(); i = 0; parts = []
    while len(parts) < 4:
        j = d.index(b'\n', i) if d[i:i+1] != b' ' else i; parts += d[i:j].split(); i = j + 1
    w, h = int(parts[1]), int(parts[2]); return w, h, d[i:]
w, h, r = ppm(T + '/rtl.ppm'); _, _, s = ppm(T + '/iss.ppm')
bad = sum(1 for y in range(432) for x in range(480) if r[((y + 24) * 640 + x + 80) * 3: ((y + 24) * 640 + x + 80) * 3 + 3] != s[(y * 480 + x) * 3:(y * 480 + x) * 3 + 3])
border = sum(1 for y in range(480) for x in range(640) if not (80 <= x < 560 and 24 <= y < 456) and r[(y * 640 + x) * 3:(y * 640 + x) * 3 + 3] != b'\0\0\0')
print(f"picture: {bad} pixels differ from the ISS, {border} border pixels not black")
sys.exit(1 if bad or border else 0)
PY
# keyboard: p r i n t space 6 shift+8 7 enter (set 2 make / break codes)
K="4d f0 4d 2d f0 2d 43 f0 43 31 f0 31 2c f0 2c 29 f0 29 36 f0 36 12 3e f0 3e f0 12 3d f0 3d 5a f0 5a"
nice -n 19 ./obj_rtl_$C/tb_rtl $B --ps2 "$K" --max 100 | tr -d '\r' > $T/kbd.txt
grep -q "^ 42$" $T/kbd.txt && echo "keyboard: print 6*7 -> 42" || { echo "keyboard failed"; tail -5 $T/kbd.txt; exit 1; }
