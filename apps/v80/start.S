    /* Keep GCC's random temporary object name out of the ELF symbol table. */
    .file "start.S"
    .section .text.start,"ax",@progbits
    .global _start
_start:
    la sp, _stack_top
    la t0, trap
    csrw mtvec, t0
    /* CVA6 machine-mode D-cache enable. Keep DMA buffers uncached. */
    csrwi 0x7c1, 0
    fence iorw, iorw
    la t0, _bss_start
    la t1, _bss_end
clear:
    bgeu t0, t1, run
    sd zero, 0(t0)
    addi t0, t0, 8
    j clear
run:
    call main
    j report
    .balign 4
trap:
    li a0, 0xfe
report:
    /* Preserve byte 1 (timer). Publish a result before the legacy stop byte. */
    li t0, 0x50000000
    sb a0, 2(t0)
    fence iorw, iorw
    li t1, 0xff
    sb t1, 0(t0)
halt:
    j halt
