#!/bin/sh
# Ф0.3: bm_cal.bas on each Verilator core vs the ISS model of the same caches (BASE 1.9, line 28, LRU ways)
cd "$(dirname "$0")"
for v in "" -fast; do
  for c in "VexRiscv 4096 4096 1" "VexRiscv_16k 16384 16384 1" "VexRiscv_16k2w 16384 16384 2" "VexRiscv_32k2w 32768 16384 2" "VexRiscv_16k2wd 16384 16384 2"; do
    set -- $c
    m=$(./iss ../../build/rv32$v/mmb.bin --org 0x10000000 --file ../bench/bm_cal.bas --icache $2 --dcache $3 --ways $4 --base 1.9 2>&1 >/dev/null | awk '{print $5}')
    r=$(nice -n 19 ./obj_$1/tb_soc ../../build/rv32$v/mmb.bin --org 0x10000000 --file ../bench/bm_cal.bas 2>&1 >/dev/null | awk '/END cycles/{print $3}')
    echo "${v:-orig} $1 model $m verilator $r" | awk '{printf "%-6s %-16s model %10d  verilator %10d  verilator/model %.3f\n",$1,$2,$4,$6,$6/$4}'
  done
done
