Pre-generated VexRiscv (SpinalHDL/VexRiscv, MIT) from litex-hub/pythondata-cpu-vexriscv 642ecfe.
Generator options per file: see that repo verilog/Makefile.
- VexRiscv_Min: rv32i, no caches, no bypass
- VexRiscv_Lite: rv32im (iterative mul/div), I$ 2K, no D$
- VexRiscv: rv32im (single-cycle mul), I$ 4K, D$ 4K (write-through)
- VexRiscv_IMAC: VexRiscv + C + A, full CSR
IO range = address bit 31 (uncached).
- VexRiscv_16k (from core-agon): VexRiscv with I$ 16K, D$ 16K (1 way), the same generator run with
  `--iCacheSize 16384 --dCacheSize 16384` (see core-agon src/rtl/vexriscv/README.md).
- VexRiscv_16k2w / VexRiscv_32k2w / VexRiscv_16k2wd (Ф0.3): the same generator with a local edit of
  `GenCoreDefault.scala` adding `--iCacheWays` / `--dCacheWays` (ArgConfig fields, default 1, used as `wayCount`
  outside the linux configuration):

      runMain vexriscv.GenCoreDefault --iCacheSize 16384 --dCacheSize 16384 --iCacheWays 2 --dCacheWays 2 --outputFile VexRiscv_16k2w
      runMain vexriscv.GenCoreDefault --iCacheSize 32768 --dCacheSize 16384 --iCacheWays 2 --dCacheWays 2 --outputFile VexRiscv_32k2w
      runMain vexriscv.GenCoreDefault --iCacheSize 16384 --dCacheSize 16384 --iCacheWays 2 --dCacheWays 2 --prediction dynamic --outputFile VexRiscv_16k2wd

  With the edit and no options the run still gives the VexRiscv.v above byte for byte (except "Git hash").
- `xst_alone.sh <variant>`: XST of a variant alone (LUT / FF / RAMB16 / DSP48, Fmax estimate) in build/xst/.
