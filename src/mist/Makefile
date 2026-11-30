# Colour Maximite for the MiST (docs/PLAN.md Ф6), Quartus 13.0 SP1 / 13.1 (Cyclone III):
#   make            maximite.rbf (the core), MAXIMITE.ROM (= ../roms/mmb.bin, the same ROM as in the .kg),
#                   MAXIMITE.HD1 (an erased drive A: of 329 sectors: zeros, the bytes of drive A: are inverted)
#   make -C sim obj/tb_mist && sim/run_mist.sh      the Verilator check of the top
QUARTUS ?= /opt/altera/quartus/bin
SRC := maximite_mist.v maximite_mist.qsf maximite_mist.sdc $(wildcard rtl/*.v) $(wildcard ../rtl/*.v) \
       ../rtl/vexriscv/VexRiscv_16k2wd.v

all: maximite.rbf MAXIMITE.ROM MAXIMITE.HD1

maximite.rbf: $(SRC)
	@echo "JOB-STAGE: quartus"
	nice -n 19 $(QUARTUS)/quartus_sh --flow compile maximite_mist > build.log 2>&1 || { grep -E "^Error" build.log | head; exit 1; }
	@grep -q "332148" build.log && { echo "timing not met"; exit 1; } || true
	cp output_files/maximite_mist.rbf $@

MAXIMITE.ROM: ../roms/mmb.bin
	cp $< $@
../roms/mmb.bin:
	$(MAKE) -C .. rom

MAXIMITE.HD1:
	head -c $$((329 * 512)) /dev/zero > $@

.PHONY: all
