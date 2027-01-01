OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY {
    ram (rwx) : ORIGIN = 0x400000000, LENGTH = 5M
}
PHDRS {
    code PT_LOAD FLAGS(5);
    data PT_LOAD FLAGS(6);
}
SECTIONS {
    .text : {
        KEEP(*(.text.start))
        *(.text .text.*)
        *(.rodata .rodata.* .srodata .srodata.*)
        . = ALIGN(32);
    } >ram :code
    .data : {
        *(.data .data.* .sdata .sdata.*)
    } >ram :data
    ASSERT(SIZEOF(.data) == 0, "Smoke image expects only code and zero-initialized data")
    .bss (NOLOAD) : {
        _bss_start = .;
        *(.bss .bss.* .sbss .sbss.* COMMON)
        . = ALIGN(32);
        _bss_end = .;
    } >ram :data
    _stack_top = ORIGIN(ram) + LENGTH(ram);
    ASSERT(_bss_end <= _stack_top - 16K, "Insufficient stack space")
}
