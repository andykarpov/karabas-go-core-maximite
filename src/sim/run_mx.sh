#!/bin/bash
# Ф2: the Maximite port (build/mx-p20: the 20 ms start pause) on the SoC RTL (tb_rtl) and on the ISS with the
# same console input (a line per prompt): the console text must match; the 480x432 picture of the RTL video must
# equal the ISS frame except the blinking cursor (one character cell: at most 6x12 pixels may differ).
#   run_mx.sh [core]   (default VexRiscv_32k2w; needs ../mx make BOOT_PAUSE=20, ./iss, obj_rtl_<core>/tb_rtl)
set -eu
cd "$(dirname "$0")"
C=${1:-VexRiscv_32k2w}; B=../../build/mx-p20/mmx.bin; T=../../build/rtl; mkdir -p $T
printf 'print "Hello, Maximite!"\rprint 6*7, sqr(2)\rcls\rcircle(240,216),100,2,F\rline(0,0)-(479,431),6\rcolour 3:print "Colour!"\r' > $T/mx_in.txt
nice -n 19 ./obj_rtl_$C/tb_rtl $B --stdin $T/mx_in.txt --max 400 --frames 3 --shot $T/mx_rtl.ppm | tr -d '\r' > $T/mx_rtl.txt
./iss $B --org 0x10000000 --rtc 261128123456 --stdin $T/mx_in.txt --max 400 --shot $T/mx_iss.ppm 2>/dev/null | tr -d '\r' > $T/mx_iss.txt
tail -1 $T/mx_rtl.txt
head -n -2 $T/mx_rtl.txt > $T/mx_rtl_con.txt
cmp -s $T/mx_rtl_con.txt <(head -c $(stat -c %s $T/mx_rtl_con.txt) $T/mx_iss.txt) && echo "console: RTL = ISS" || { echo "console differs"; diff <(cat $T/mx_rtl_con.txt) <(head -c $(stat -c %s $T/mx_rtl_con.txt) $T/mx_iss.txt) | head; exit 1; }
python3 - $T <<'PY'
import sys
T = sys.argv[1]
def ppm(f):
    d = open(f, 'rb').read(); i = 0; parts = []
    while len(parts) < 4:
        j = d.index(b'\n', i) if d[i:i+1] != b' ' else i; parts += d[i:j].split(); i = j + 1
    return d[i:]
r = ppm(T + '/mx_rtl.ppm'); s = ppm(T + '/mx_iss.ppm')
diff = [(x, y) for y in range(432) for x in range(480) if r[((y + 24) * 640 + x + 80) * 3:((y + 24) * 640 + x + 80) * 3 + 3] != s[(y * 480 + x) * 3:(y * 480 + x) * 3 + 3]]
ok = len(diff) <= 72 and (not diff or (max(d[0] for d in diff) - min(d[0] for d in diff) < 6 and max(d[1] for d in diff) - min(d[1] for d in diff) < 12))
print(f"picture: {len(diff)} pixels differ from the ISS" + (" (the cursor cell)" if diff and ok else ""))
sys.exit(0 if ok else 1)
PY
