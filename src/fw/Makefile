# Ф0 bench: MMBasic 4.5 (DOS port, console only) for the host and for rv32 (../sim/iss).
#   make MMBASIC_ZIP=<path of MMBasicSource.zip>      -> ../../build/host/mmb, ../../build/rv32/mmb.bin
# FLOAT=0: double math as the DOS port (64-bit double) -> build/*-dbl; FLOAT=1 (default): single precision.
# NANO=0: full newlib (word-wise memcpy / memset; nano copies byte by byte) -> build/*-full.
# FAST=1: with the interpreter speed-ups of ../mmb/fast.py (-DKG_FAST) -> build/host-fast, build/rv32-fast.
# The MMBasic source is never in git: prep.sh unpacks it into ../../build/mmsrc (gitignored).
MMBASIC_ZIP ?= $(HOME)/Documents/Projects/Retrocomp/Maximite/source/MMBasicSource.zip
XPACK   ?= $(HOME)/opt/xpack-riscv-none-elf-gcc-15.2.0-1/bin
CROSS   := $(XPACK)/riscv-none-elf-
ARCH    ?= rv32im
OPT     ?= -O2
BUILD   := ../../build
M       := $(BUILD)/mmsrc
SRC     := $(M)/DOS/DOS_Source/Main.c $(M)/DOS/DOS_Source/DOS_IO.c $(M)/DOS/DOS_Source/Memory.c \
           $(M)/MMBasic/Commands.c $(M)/MMBasic/Custom.c $(M)/MMBasic/Functions.c $(M)/MMBasic/MMBasic.c $(M)/MMBasic/Operators.c
INC     := -Icompat -I$(M)/MMBasic -I$(M)/DOS/DOS_Source -include compat/kg_port.h
FLOAT   ?= 1
FAST    ?= 0
NANO    ?= 1
V       := $(if $(filter 1,$(FAST)),-fast)$(if $(filter 0,$(FLOAT)),-dbl)$(if $(filter 0,$(NANO)),-full)
CFLAGS  := $(OPT) -DDOS -funsigned-char $(if $(filter 1,$(FLOAT)),-fsingle-precision-constant -DKG_FLOAT_PARSE -DKG_FLOAT_MATH) $(if $(filter 1,$(FAST)),-DKG_FAST) -w $(INC)
ABI     := -march=$(ARCH) -mabi=ilp32
LAYOUT  ?= sdram
ifeq ($(LAYOUT),sram)
ORGLEN  := -Wl,--defsym=KG_ORG=0x00000000 -Wl,--defsym=KG_LEN=0x00380000
else
ORGLEN  := -Wl,--defsym=KG_ORG=0x10000000 -Wl,--defsym=KG_LEN=0x00800000
endif

all: $(BUILD)/host$(V)/mmb $(BUILD)/rv32$(V)/mmb.bin

$(M)/.stamp: $(MMBASIC_ZIP) ../mmb/prep.sh ../mmb/fast.py
	../mmb/prep.sh $(MMBASIC_ZIP) $(M) && touch $@

$(BUILD)/host$(V)/mmb: $(M)/.stamp kg_port.c compat/*.h
	mkdir -p $(dir $@)
	gcc $(CFLAGS) -g -o $@ $(SRC) kg_port.c -lm

$(BUILD)/rv32$(V)/mmb.elf: $(M)/.stamp kg_port.c compat/*.h syscalls.c crt0.S link.ld mmio.h
	mkdir -p $(dir $@)
	$(CROSS)gcc $(ABI) $(CFLAGS) -g -DKG_RV32 -I. -ffunction-sections -fdata-sections \
	  -nostartfiles $(if $(filter 1,$(NANO)),--specs=nano.specs) -u _printf_float -Wl,--gc-sections $(ORGLEN) -T link.ld -Wl,-Map,$(BUILD)/rv32$(V)/mmb.map \
	  -o $@ crt0.S $(SRC) kg_port.c syscalls.c -lm
	$(CROSS)size $@
$(BUILD)/rv32$(V)/mmb.bin: $(BUILD)/rv32$(V)/mmb.elf
	$(CROSS)objcopy -O binary $< $@

# Ф1: the board firmware (kg_hw.c, crt0_hw.S, link_hw.ld): FAST, FLOAT=1, full newlib -> ../../build/hw/mmb-hw.bin
# (the ROM of the .kg: ../roms/mmb.bin, `make rom`; it holds MMBasic: never in git, never in a public .kg)
HWDIR   := $(BUILD)/hw
HWFLAGS := -O2 -DDOS -funsigned-char -fsingle-precision-constant -DKG_FLOAT_PARSE -DKG_FLOAT_MATH -DKG_FAST -w $(INC)
$(HWDIR)/mmb-hw.elf: $(M)/.stamp kg_port.c kg_hw.c font6x12.h compat/*.h syscalls.c crt0_hw.S link_hw.ld mmio.h
	mkdir -p $(dir $@)
	$(CROSS)gcc $(ABI) $(HWFLAGS) -g -DKG_RV32 -DKG_HW -I. -ffunction-sections -fdata-sections \
	  -nostartfiles -u _printf_float -Wl,--gc-sections -T link_hw.ld -Wl,-Map,$(HWDIR)/mmb-hw.map \
	  -o $@ crt0_hw.S $(SRC) kg_port.c kg_hw.c syscalls.c -lm
	$(CROSS)size $@
$(HWDIR)/mmb-hw.bin: $(HWDIR)/mmb-hw.elf
	$(CROSS)objcopy -O binary $< $@
hw: $(HWDIR)/mmb-hw.bin
rom: $(HWDIR)/mmb-hw.bin
	mkdir -p ../roms && cp $< ../roms/mmb.bin

clean:
	rm -rf $(BUILD)/host $(BUILD)/rv32
.PHONY: all clean hw rom
