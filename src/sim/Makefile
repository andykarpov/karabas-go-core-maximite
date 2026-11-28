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
