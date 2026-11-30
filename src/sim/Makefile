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

# Ф1: the SoC RTL (mm_tb = mm_soc + mm_video) on the pin models of the SDRAM / SRAM: obj_rtl_<CORE>/tb_rtl (CORE = the VexRiscv variant)
# Ф6: SRAM_SD=1 (the SRAM range in the SDRAM, MiST) -> obj_rtl_<CORE>_sd/tb_rtl
CORE ?= VexRiscv_16k2wd
SRAM_SD ?= 0
RTL_OBJ := obj_rtl_$(CORE)$(if $(filter 1,$(SRAM_SD)),_sd)
MODS := ../../modules/rtl
RTL := mm_tb.v ../rtl/mm_soc.v ../rtl/mm_blk.v ../rtl/mm_pwm.v ../rtl/mm_sdram.v ../rtl/mm_sram.v ../rtl/mm_video.v ../rtl/vexriscv/$(CORE).v \
       $(MODS)/ctl/kg_sync.v $(MODS)/mem/kg_sdpram.v $(MODS)/mem/kg_tdpram.v
$(RTL_OBJ)/tb_rtl: tb_rtl.cpp $(RTL)
	verilator --cc --exe --build -j 3 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
	  --top-module mm_tb -GSRAM_SD=$(SRAM_SD) -Mdir $(RTL_OBJ) -o tb_rtl \
	  -CFLAGS "-O2" -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O1" $(RTL) tb_rtl.cpp >$(RTL_OBJ).log 2>&1 || { tail -20 $(RTL_OBJ).log; exit 1; }
