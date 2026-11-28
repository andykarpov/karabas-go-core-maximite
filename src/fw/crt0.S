/* Ф0 bench start (after core-pico8 / core-doom): stack at the top of the region, clear .bss,
   main(2, { "mmb", "BENCH.BAS" }), exit via MMIO. */
    .section .text.start
    .global _start
_start:
    .option push
    .option norelax
    la      gp, __global_pointer$
    .option pop
    la      sp, __stack_top
    la      a0, __bss_start
    la      a1, __bss_end
1:  bgeu    a0, a1, 2f
    sw      zero, 0(a0)
    addi    a0, a0, 4
    j       1b
2:  call    __libc_init_array
    li      a0, 2
    la      a1, kg_argv
    call    main
    call    exit
3:  j       3b
