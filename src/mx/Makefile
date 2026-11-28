# Ф2: the Maximite port of MMBasic 4.5 for the board (Maximite/MMSource + MMBasic of the user's zip, unpacked by
# ../mmb/prep.sh into ../../build/mmsrc) with the PIC32 shim (kg_pic32.*, kg_usb.h, kg_fsio.*, kg_mx.c) and the
# storage of Ф3 (kg_blk.*, kg_fsio.c on FatFs of fatfs/, kg_drivea.c, kg_rtc.c; __C32_VERSION__ 200: the flash of
# drive A: in the section .nvm, link_mx.ld):
#   make        -> ../../build/mx/mmx.bin (board ROM; MMBasic inside: never in git, never in a public .kg)
#   make rom    -> ../roms/mmb.bin
#   make BOOT_PAUSE=20 -> ../../build/mx-p20/ (the settle pause at the start in ms: short for Verilator)
XPACK   ?= $(HOME)/opt/xpack-riscv-none-elf-gcc-15.2.0-1/bin
CROSS   := $(XPACK)/riscv-none-elf-
BUILD   := ../../build
M       := $(BUILD)/mmsrc
X       := $(M)/Maximite/MMSource
BOOT_PAUSE ?= 1000
O       := $(BUILD)/mx$(if $(filter-out 1000,$(BOOT_PAUSE)),-p$(BOOT_PAUSE))
ABI     := -march=rv32im_zicsr -mabi=ilp32
DEFS    := -DCOLOUR -D__32MX795F512L__ -DPIC32MX795F512L_PIM -DKG_RAMSTART=0x00010000 -DKG_MEMSIZE='(256*1024)' \
           -DKG_FLOAT_PARSE -DKG_FLOAT_MATH -DKG_FAST -DKG_BOOT_PAUSE=$(BOOT_PAUSE) -D__C32_VERSION__=200
INC     := -I$(X) -I$(M)/MMBasic -I$(M) -Icompat -I. -I../fw -include ../fw/compat/kg_port.h
CFLAGS  := $(ABI) -O2 -g -fcommon -funsigned-char -fsingle-precision-constant -w -ffunction-sections -fdata-sections $(DEFS) $(INC)
PORT    := Main Video Graphics DrawChar Keyboard Editor MM_Misc Timers Memory Files XModem MM_Custom Audio External \
           serial I2C Onewire mod32
CORE    := MMBasic Commands Functions Operators Custom
SRC     := $(addprefix $(X)/,$(addsuffix .c,$(PORT))) $(addprefix $(M)/MMBasic/,$(addsuffix .c,$(CORE)))
OURS    := kg_mx.c kg_pic32.c kg_fsio.c kg_blk.c kg_drivea.c kg_rtc.c kg_audio.c fatfs/ff.c ../fw/kg_port.c
all: $(O)/mmx.bin

$(M)/.stamp: ../mmb/prep.sh ../mmb/fast.py gen_bits.py
	$(MAKE) -C ../fw ../../build/mmsrc/.stamp
$(M)/kg_sfr_auto.h: $(M)/.stamp gen_auto.py kg_pic32.h kg_usb.h kg_fsio.h
	./gen_auto.py $(CROSS)gcc $(abspath $(X)) $(abspath $(M)) $(ABI) $(DEFS) -funsigned-char -I. -I$(abspath $(M))/MMBasic -I$(abspath $(M)) -I$(abspath compat) -I$(abspath .) -I$(abspath ../fw)

$(O)/mmx.elf: $(M)/kg_sfr_auto.h $(OURS) kg_blk.h fatfs/ffconf.h trap.S ../fw/crt0_hw.S link_mx.ld ../fw/syscalls.c ../fw/mmio.h
	mkdir -p $(O)
	$(CROSS)gcc $(CFLAGS) -DKG_RV32 -DKG_HW -DKG_MX -nostartfiles -u _printf_float -Wl,--gc-sections -T link_mx.ld \
	  -Wl,-Map,$(O)/mmx.map -o $@ ../fw/crt0_hw.S trap.S $(SRC) $(OURS) ../fw/syscalls.c -lm
	$(CROSS)size $@
$(O)/mmx.bin: $(O)/mmx.elf
	$(CROSS)objcopy -O binary $< $@
rom: $(O)/mmx.bin
	mkdir -p ../roms && cp $< ../roms/mmb.bin
clean:
	rm -rf $(O)
.PHONY: all rom clean
