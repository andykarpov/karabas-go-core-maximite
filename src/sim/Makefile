# Ф0 sims: iss (fast RV32IM ISS with the cache / time model)
iss: iss.cpp
	g++ -O2 -march=native -o $@ $<
clean:
	rm -rf iss obj_* obj_*.log
.PHONY: clean

# Verilator: a VexRiscv variant (CPU=VexRiscv, VexRiscv_16k, VexRiscv_16k2w, VexRiscv_32k2w, VexRiscv_16k2wd) on the
# memory models; ~1.3 MHz, short programs only
CPU ?= VexRiscv
OBJ := obj_$(CPU)
$(OBJ)/tb_soc: tb_soc.cpp ../rtl/vexriscv/$(CPU).v
	verilator --cc --exe --build -j 3 -O3 -Wno-fatal -Wno-lint -Wno-style \
	  --top-module VexRiscv --prefix Vcpu -Mdir $(OBJ) -o tb_soc \
	  -CFLAGS "-O2" -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O1" ../rtl/vexriscv/$(CPU).v tb_soc.cpp >$(OBJ).log 2>&1 || { tail -20 $(OBJ).log; exit 1; }

# Ф1: the SoC RTL (mm_tb = mm_soc + mm_video) on the pin models of the SDRAM / SRAM: obj_rtl/tb_rtl (CORE = the VexRiscv variant)
CORE ?= VexRiscv_16k2wd
MODS := ../../modules/rtl
RTL := mm_tb.v ../rtl/mm_soc.v ../rtl/mm_blk.v ../rtl/mm_pwm.v ../rtl/mm_sdram.v ../rtl/mm_sram.v ../rtl/mm_video.v ../rtl/vexriscv/$(CORE).v \
       $(MODS)/ctl/kg_sync.v $(MODS)/mem/kg_sdpram.v $(MODS)/mem/kg_tdpram.v
obj_rtl_$(CORE)/tb_rtl: tb_rtl.cpp $(RTL)
	verilator --cc --exe --build -j 3 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
	  --top-module mm_tb -Mdir obj_rtl_$(CORE) -o tb_rtl \
	  -CFLAGS "-O2" -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O1" $(RTL) tb_rtl.cpp >obj_rtl_$(CORE).log 2>&1 || { tail -20 obj_rtl_$(CORE).log; exit 1; }
