/* Ф2 Maximite port: program, data, heap and stack in the SDRAM from 0x10000000 (16 MB); .data is saved
   at the first start and restored at the next ones (crt0_hw.S, __data_save). The RAM of MMBasic (its
   program, variables, heap and video buffers: Memory.c) is the SRAM block KG_RAMSTART..+KG_MEMSIZE: the
   symbols of the PIC32 linker around it (Memory.c); its own stack is the C stack in the SDRAM. */
OUTPUT_ARCH("riscv")
ENTRY(_start)
MEMORY { RAM (rwx) : ORIGIN = 0x10000000, LENGTH = 0x01000000 }
STACK_SIZE = 64K;
SECTIONS
{
    .text : { KEEP(*(.text.start)) *(.text .text.*) } > RAM
    .rodata : ALIGN(8) { *(.rodata .rodata.*) *(.srodata .srodata.*) } > RAM
    .init_array : { PROVIDE_HIDDEN(__init_array_start = .); KEEP(*(SORT(.init_array.*))) KEEP(*(.init_array)) PROVIDE_HIDDEN(__init_array_end = .); } > RAM
    .fini_array : { PROVIDE_HIDDEN(__fini_array_start = .); KEEP(*(SORT(.fini_array.*))) KEEP(*(.fini_array)) PROVIDE_HIDDEN(__fini_array_end = .); } > RAM
    .data : ALIGN(8) { __data_start = .; *(.data .data.*) __global_pointer$ = . + 0x800; *(.sdata .sdata.*) . = ALIGN(8); __data_end = .; } > RAM
    .bss (NOLOAD) : ALIGN(8) { __bss_start = .; *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON) . = ALIGN(8); __bss_end = .; } > RAM
    .data_save (NOLOAD) : ALIGN(8) { __data_save = .; . += __data_end - __data_start; } > RAM
    /* drive A: (the array Flash of Files.c: the flash pages of the Maximite), kept in drivea.sav (kg_drivea.c) */
    .nvm (NOLOAD) : ALIGN(4096) { __nvm_start = .; KEEP(*(.nvm)) . = ALIGN(512); __nvm_end = .; } > RAM
    __heap_start = .;
    __stack_top = ORIGIN(RAM) + LENGTH(RAM);
    __heap_end = __stack_top - STACK_SIZE;
}
_splim = 0x00010000;            /* KG_RAMSTART: the free RAM of MMBasic starts here */
_heap = 0x00010000;
_stack = 0x00050000;            /* KG_RAMSTART + KG_MEMSIZE (256 KB) */
_min_stack_size = 0;
