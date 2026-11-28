#!/bin/sh
# Ф0.3: bm_cg_cal.bas (the bm_cg layout, 100 iterations) measured on the Verilator cores, BM times read from TIMER
# (x10 = the 1000-iteration estimate), against the 2012 Maximite references of run_f0.sh
cd "$(dirname "$0")"
REF1="0.016 0.144 0.196 0.205 0.354 0.512 0.721 0.310"; REF2="0.016 0.116 0.178 0.179 0.339 0.484 0.694 0.231"
for v in -fast ""; do
  for c in VexRiscv_16k VexRiscv_16k2w VexRiscv_32k2w VexRiscv_16k2wd; do
    t=$(nice -n 19 ./obj_$c/tb_soc ../../build/rv32$v/mmb.bin --org 0x10000000 --file ../bench/bm_cg_cal.bas 2>/dev/null | tr -d '\r' | grep '^BM' | awk '{print $2}' | tr '\n' ' ')
    echo "${v:-orig} $c $t $REF1 $REF2" | awk '{s=0;a=0;b=0;for(i=3;i<=10;i++){s+=$i*10;a+=$(i+8);b+=$(i+16)}; printf "%-6s %-16s sum x10 %6.3f  r CG %.2f  r SB %.2f   (", $1,$2,s,a/s,b/s; for(i=3;i<=10;i++) printf " %s",$i; print " )"}'
  done
done
