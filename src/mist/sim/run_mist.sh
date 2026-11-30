#!/bin/bash
# Ф6: the MiST top (obj/tb_mist: user_io / data_io / mist_video of mist-modules, the IO controller as an SPI model)
# and the ISS on the same work: the ROM over data_io, B: = a FAT16 image in slot 0, A: = an erased image in slot 1
# (329 sectors of zeros), the time over UIO_SET_RTC, console lines over the UART (serial console on), then one line
# typed on the keyboard (UIO_KEYBOARD). The ISS gets the typed line as console input (the Maximite echoes both to
# the screen and the console): the console text must match, the 480x432 picture too (but the cursor cell); B: and
# A: must hold what was saved.
#   run_mist.sh   (needs ../../mx make BOOT_PAUSE=20, ../../sim/iss, make obj/tb_mist, mkfs.fat and mtools)
set -eu
cd "$(dirname "$0")"
B=../../../build/mx-p20/mmx.bin; T=../../../build/mist; mkdir -p $T
rm -f -- "$T/sd.img" "$T/sd_iss.img" "$T/da.img" "$T/da_iss.img"
mkfs.fat -C -F 16 -n MAXIMITE "$T/sd.img" 16384 >/dev/null
printf '10 PRINT "HELLO FROM B:"\r\n20 FOR I = 1 TO 3: PRINT I;: NEXT\r\n30 PRINT\r\n' > $T/HELLO.BAS
mcopy -i "$T/sd.img" $T/HELLO.BAS ::HELLO.BAS
cp "$T/sd.img" "$T/sd_iss.img"
head -c $((329 * 512)) /dev/zero > "$T/da.img"
printf '%s\r' 'print date$, time$' 'files' 'run "hello"' 'open "t.txt" for output as #1: print #1, "on b": close #1' \
  'new' '10 print "PROGRAM ON A:"' 'drive "a:"' 'save "aprog"' 'files' 'pause 500' 'circle(240,216),100,2,F' > $T/in_uart.txt
KBD='print 6*7'
{ cat $T/in_uart.txt; printf '%s\r' "$KBD"; } > $T/in_iss.txt
nice -n 19 ./obj/tb_mist $B --serial --stdin $T/in_uart.txt --kbd "$KBD\\r" --sd $T/sd.img --drivea $T/da.img \
  --max 300 --frames 3 --shot $T/mist.ppm | tr -d '\r' > $T/mist.txt
../../sim/iss $B --org 0x10000000 --stdin $T/in_iss.txt --max 3000 --sd $T/sd_iss.img --drivea $T/da_iss.img \
  --rtc 261128123456 --shot $T/iss.ppm 2>/dev/null | tr -d '\r' > $T/iss.txt || true
tail -1 $T/mist.txt
head -n -2 $T/mist.txt > $T/mist_con.txt
cmp -s $T/mist_con.txt <(head -c $(stat -c %s $T/mist_con.txt) $T/iss.txt) && echo "console: MiST top = ISS" || { echo "console differs"; diff $T/mist_con.txt <(head -c $(stat -c %s $T/mist_con.txt) $T/iss.txt) | head; exit 1; }
grep -q " 42" $T/mist_con.txt && echo "keyboard: print 6*7 -> 42" || { echo "keyboard line missing"; exit 1; }
mtype -i "$T/sd.img" ::T.TXT | tr -d '\r' | grep -q "on b" && echo "B: t.txt written" || { echo "B: file missing"; exit 1; }
cmp -s "$T/da.img" <(head -c $((329 * 512)) /dev/zero) && { echo "A: still erased"; exit 1; } || echo "A: written"
python3 - $T <<'PY'
import sys
T = sys.argv[1]
def ppm(f):
    d = open(f, 'rb').read(); i = 0; parts = []
    while len(parts) < 4:
        j = d.index(b'\n', i) if d[i:i+1] != b' ' else i; parts += d[i:j].split(); i = j + 1
    return d[i:]
r = ppm(T + '/mist.ppm'); s = ppm(T + '/iss.ppm')
diff = [(x, y) for y in range(432) for x in range(480) if r[((y + 24) * 640 + x + 80) * 3:((y + 24) * 640 + x + 80) * 3 + 3] != s[(y * 480 + x) * 3:(y * 480 + x) * 3 + 3]]
ok = len(diff) <= 72 and (not diff or (max(d[0] for d in diff) - min(d[0] for d in diff) < 6 and max(d[1] for d in diff) - min(d[1] for d in diff) < 12))
print(f"picture: {len(diff)} pixels differ from the ISS" + (" (the cursor cell)" if diff and ok else ""))
sys.exit(0 if ok else 1)
PY
