#!/bin/bash
# Ф0.3: XST of one VexRiscv variant alone (xc6slx25-2, speed): LUT / FF / RAMB16 / DSP48 and the XST Fmax estimate
#   xst_alone.sh VexRiscv_16k2w   (work dir ../../../build/xst/<name>)
set -eu
N=${1:?variant}; SRC=$(cd "$(dirname "$0")" && pwd)/$N.v
W=$(cd "$(dirname "$0")/../../.." && pwd)/build/xst/$N
mkdir -p "$W/xst/projnav.tmp" && cd "$W"
echo "verilog work \"$SRC\"" > c.prj
printf 'set -tmpdir "xst/projnav.tmp"\nset -xsthdpdir "xst"\nrun\n-ifn c.prj\n-ofn c\n-ofmt NGC\n-p xc6slx25-2-ftg256\n-top VexRiscv\n-opt_mode Speed\n-opt_level 2\n-iobuf NO\n-keep_hierarchy No\n' > c.xst
set --; set +u; source /opt/Xilinx/14.7/ISE_DS/settings64.sh > /dev/null; set -u
command -v xst > /dev/null || { echo "xst not found after settings64.sh"; exit 1; }
nice -n 19 xst -intstyle silent -ifn c.xst -ofn c.syr > /dev/null
grep -E "Number of Slice LUTs:|Number of Slice Registers:|Number of Block RAM/FIFO:|Number of DSP48A1s:|Maximum Frequency:" c.syr | sed 's/^ *//'
