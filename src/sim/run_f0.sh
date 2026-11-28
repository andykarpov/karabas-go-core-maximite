#!/bin/sh
# Ф0: the whole measurement in one run (seconds): host vs rv32 check of every build, orig vs FAST, then BM1-BM8
# over the cache configurations with the calibrated time model (BASE 1.9, SDRAM line 28, 75 MHz).
#   run_f0.sh [prog.bas]   (default ../bench/bm_cg.bas); needs in ../fw: make, make FAST=1, make FLOAT=0,
#   make FLOAT=0 FAST=1; and ./iss
set -eu
cd "$(dirname "$0")"
B=${1:-../bench/bm_cg.bas}
# Maximite (PIC32MX795, 80 MHz, Feb 2012 = the mono Maximite, MMBasic version not stated), TheBackShed TID=4685 p.1,
# the same layout as bm_cg.bas: CircuitGizmos 11 Feb 2012 06:07pm and shoebuckle 11 Feb 2012 10:05pm
REF1="0.016 0.144 0.196 0.205 0.354 0.512 0.721 0.310"
REF2="0.016 0.116 0.178 0.179 0.339 0.484 0.694 0.231"
for v in "" -fast -dbl -fast-dbl; do
  for p in "$B" ../bench/mixed.bas; do
    h=$(../../build/host$v/mmb "$p" </dev/null | grep -v '^BM' | tr -d '\r')
    r=$(./iss ../../build/rv32$v/mmb.bin --org 0x10000000 --file "$p" 2>/dev/null | grep -v '^BM' | tr -d '\r')
    [ "$h" = "$r" ] || { echo "check ${v:-orig} $p: host != rv32"; exit 1; }
  done
done
for p in "$B" ../bench/mixed.bas; do
  [ "$(../../build/host/mmb "$p" </dev/null | grep -v '^BM')" = "$(../../build/host-fast/mmb "$p" </dev/null | grep -v '^BM')" ] || { echo "orig != FAST on $p"; exit 1; }
done
[ "$(../../build/host/mmb < ../bench/edit.txt)" = "$(../../build/host-fast/mmb < ../bench/edit.txt)" ] || { echo "orig != FAST on edit.txt"; exit 1; }
echo "checks: host = rv32 for all 4 builds (bench + mixed.bas), orig = FAST (bench, mixed.bas, edit.txt)"
row() { printf '%-9s %-12s' "$1" "$2"; shift 2; for x in "$@"; do printf ' %6s' $x; done
        echo "$* $REF1 $REF2" | awk '{s=0;a=0;b=0;for(i=1;i<=8;i++){s+=$i;a+=$(i+8);b+=$(i+16)};printf " %6.3f %5.2f %5.2f\n",s,a/s,b/s}'; }
printf '%-9s %-12s' build "I\$/D\$ ways"; for i in 1 2 3 4 5 6 7 8; do printf ' %6s' BM$i; done; printf ' %6s %5s %5s\n' sum r_CG r_SB
row "Maximite" "CG 11 Feb" $REF1
row "Maximite" "SB 11 Feb" $REF2
for v in "" -fast -dbl -fast-dbl; do
  for c in "4096 4096 1" "16384 16384 1" "32768 16384 1" "16384 16384 2" "32768 16384 2"; do
    set -- $c
    case "$v" in *dbl) [ "$1 $3" = "16384 1" ] || continue;; esac
    t=$(./iss ../../build/rv32$v/mmb.bin --org 0x10000000 --file "$B" --icache $1 --dcache $2 --ways $3 --base 1.9 --sdram-line 28 --mhz 75 2>/dev/null | tr -d '\r' | grep '^BM' | awk '{print $2}')
    case "$v" in "") n=orig;; -fast) n=FAST;; -dbl) n=orig-dbl;; *) n=FAST-dbl;; esac
    row "$n" "$(($1/1024))K/$(($2/1024))K $3w" $t
  done
done
