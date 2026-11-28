#!/bin/sh
# Ф0.3 graphics: per op rv32 instructions (iss), cycles on Verilator cores, us at 75 MHz and a PIC32 estimate
# (the same instruction count at CPI 1.2-1.5, 80 MHz: an assumption, there is no MIPS build) -> ratio.
#   run_gfx.sh [core ...]   (default VexRiscv_16k VexRiscv_16k2wd; needs make in ../gfx and obj_<core>/tb_soc)
set -eu
cd "$(dirname "$0")"
T=../../build/gfx; BIN=$T/gfxbench.bin
./iss $BIN --org 0x10000000 --base 1 --sram-line 0 --sdram-line 0 2>/dev/null | grep '^G' > $T/instr.txt
for c in ${*:-VexRiscv_16k VexRiscv_16k2wd}; do
  nice -n 19 ./obj_$c/tb_soc $BIN --org 0x10000000 2>/dev/null | grep '^G' > $T/cyc_$c.txt
  echo "== $c"
  paste $T/instr.txt $T/cyc_$c.txt | awk '{n=$3; i=$4/n; c=$8/n; printf "%-12s instr/op %8.0f  cyc/op %8.0f  CPI %.2f  us@75 %9.2f  PIC32 est us %9.2f-%9.2f  ratio %.2f-%.2f\n",$2,i,c,c/i,c/75,i*1.2/80,i*1.5/80,(i*1.2/80)/(c/75),(i*1.5/80)/(c/75)}'
done
