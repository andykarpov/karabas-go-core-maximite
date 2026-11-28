#!/bin/bash
# Ф2: the modes of the video on the RTL against the ISS (as run_mx.sh): MODE 4 (240 x 216 doubled) and the scan
# line colours (SCANLINE in a running program, MODE 1,7). ~2 x 1.5 min of Verilator.
set -eu
cd "$(dirname "$0")"
C=${1:-VexRiscv_32k2w}; B=../../build/mx-p20/mmx.bin; T=../../build/rtl; mkdir -p $T
printf 'mode 4\rcircle(120,108),60,4,F\rline(0,0)-(239,215),2\rprint "Mode 4"\r' > $T/m4.txt
printf 'mode 1,7\r10 cls\r20 for i=0 to 431 step 6:line(0,i)-(479,i):next\r30 scanline 4,0,143\r40 scanline 2,144,287\r50 scanline 1,288,431\r60 goto 60\rrun\r' > $T/cl.txt
for t in m4 cl; do
  if [ $t = cl ]; then F="--frames 20 --max 300"; else F="--frames 3 --max 300"; fi
  nice -n 19 ./obj_rtl_$C/tb_rtl $B --stdin $T/$t.txt $F --shot $T/${t}_rtl.ppm | tr -d '\r' | tail -1
  ./iss $B --org 0x10000000 --stdin $T/$t.txt --max 400 --shot $T/${t}_iss.ppm >/dev/null 2>&1 || true   # the ISS stops at --max (exit 1)
  python3 - $T $t <<'PY'
import sys
T, t = sys.argv[1], sys.argv[2]
def ppm(f):
    d = open(f, 'rb').read(); i = 0; parts = []
    while len(parts) < 4:
        j = d.index(b'\n', i) if d[i:i+1] != b' ' else i; parts += d[i:j].split(); i = j + 1
    return d[i:]
r = ppm(T + '/%s_rtl.ppm' % t); s = ppm(T + '/%s_iss.ppm' % t)
diff = [(x, y) for y in range(432) for x in range(480) if r[((y + 24) * 640 + x + 80) * 3:((y + 24) * 640 + x + 80) * 3 + 3] != s[(y * 480 + x) * 3:(y * 480 + x) * 3 + 3]]
print(f"{t}: {len(diff)} pixels differ from the ISS", (min(diff), max(diff)) if diff else "")
PY
done
