# Ф0.3 graphics bench for rv32 (program in SDRAM as MMBasic, frame at SRAM 0x200000): ../../build/gfx/gfxbench.bin
# loops stay loops (no memcpy / memset substitution, as the 2012 compiler), full newlib
XPACK ?= $(HOME)/opt/xpack-riscv-none-elf-gcc-15.2.0-1/bin
CROSS := $(XPACK)/riscv-none-elf-
B := ../../build/gfx
$(B)/gfxbench.bin: gfxbench.c ../fw/syscalls.c ../fw/crt0.S ../fw/link.ld ../fw/mmio.h
	mkdir -p $(B)
	$(CROSS)gcc -march=rv32im -mabi=ilp32 -O2 -fno-tree-loop-distribute-patterns -g -I../fw -nostartfiles -Wl,--gc-sections \
	  -Wl,--defsym=KG_ORG=0x10000000 -Wl,--defsym=KG_LEN=0x00800000 -T ../fw/link.ld -o $(B)/gfxbench.elf \
	  ../fw/crt0.S gfxbench.c ../fw/syscalls.c
	$(CROSS)objcopy -O binary $(B)/gfxbench.elf $@
