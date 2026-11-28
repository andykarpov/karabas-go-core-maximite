#!/bin/bash
# Ф3: drive B: (a FAT16 image made here, slot 0), drive A: (drivea.sav, slot 1) and the clock on the ISS (build/mx-p20).
# Run 1 works with the files of both drives; run 2 (the same drivea.sav, the image as run 1 left it) must find
# what run 1 wrote on both drives; the clock is the --rtc time. Prints the console of both runs; exit 1 when an
# expected line is missing. CONFIG CASE LOWER of run 1 (a flash option word in drivea.sav) lists run 2 in lower case.
#   run_files.sh   (needs ../mx make BOOT_PAUSE=20, ./iss, mkfs.fat and mtools)
set -eu
cd "$(dirname "$0")"
B=../../build/mx-p20/mmx.bin; T=../../build/files; mkdir -p $T
rm -f -- "$T/sd.img" "$T/drivea.sav"
mkfs.fat -C -F 16 -n MAXIMITE "$T/sd.img" 16384 >/dev/null
printf '10 PRINT "HELLO FROM B:"\r\n20 FOR I = 1 TO 3: PRINT I;: NEXT\r\n30 PRINT\r\n' > $T/HELLO.BAS
printf 'README\r\n' > $T/README
mcopy -i "$T/sd.img" $T/HELLO.BAS ::HELLO.BAS
mcopy -i "$T/sd.img" $T/README ::README
mmd -i "$T/sd.img" ::GAMES
printf '%s\r' \
  'print date$, time$' \
  'files' \
  'run "hello"' \
  'open "test.txt" for output as #1' \
  'print #1, "line one": print #1, "line two"' \
  'close #1' \
  'open "test.txt" for input as #1' \
  'line input #1, a$: line input #1, b$: print a$; "/"; b$; " lof"; lof(#1); " eof"; eof(#1)' \
  'close #1' \
  'open "test.txt" for append as #1: print #1, "line three": close #1' \
  'chdir "games": print cwd$' \
  'save "prog.bas"' \
  'chdir "..": print cwd$' \
  'mkdir "tmp": rmdir "tmp"' \
  'name "test.txt" as "t2.txt"' \
  'print dir$("*.*", FILE); " "; dir$(); " "; dir$(); " "; dir$()' \
  'new' \
  '10 print "PROGRAM ON A:"' \
  'drive "a:"' \
  'save "aprog"' \
  'files' \
  'config case lower' \
  'pause 1000' \
  > $T/in1.txt
printf '%s\r' \
  'drive "a:"' \
  'files' \
  'run "aprog"' \
  'drive "b:"' \
  'files' \
  'open "t2.txt" for input as #1' \
  'do while not eof(#1): line input #1, a$: print a$: loop' \
  'close #1' \
  'chdir "games": load "prog"' \
  'list' \
  'drive "a:": load "aprog"' \
  'list' \
  > $T/in2.txt
./iss $B --org 0x10000000 --stdin $T/in1.txt --max 3000 --sd "$T/sd.img" --drivea "$T/drivea.sav" --rtc 261128123456 2>&1 | tr -d '\r' > $T/run1.txt
./iss $B --org 0x10000000 --stdin $T/in2.txt --max 3000 --sd "$T/sd.img" --drivea "$T/drivea.sav" 2>&1 | tr -d '\r' > $T/run2.txt
echo "=== run 1"; cat $T/run1.txt; echo; echo "=== run 2"; cat $T/run2.txt; echo
ok=1
for want in "28-11-2026" "12:34:5" "HELLO FROM B:" " 1 2 3" "line one/line two lof 20 eof-1" "B:\\GAMES" "PROGRAM ON A:"; do
  grep -qF -- "$want" $T/run1.txt $T/run2.txt || { echo "MISSING: $want"; ok=0; }
done
grep -qF '10 print "PROGRAM ON A:"' $T/run2.txt || { echo "MISSING in run 2: CONFIG CASE LOWER kept"; ok=0; }
for want in "APROG.BAS" "line three" "PROGRAM ON A:" "10 PRINT \"HELLO FROM B:\""; do
  grep -qiF -- "$want" $T/run2.txt || { echo "MISSING in run 2: $want"; ok=0; }
done
[ $ok = 1 ] && echo "files: OK" || exit 1
