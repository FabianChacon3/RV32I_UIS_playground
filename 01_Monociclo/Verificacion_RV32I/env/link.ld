OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
    . = 0;
    .text : { *(.text.init) *(.text .text.*) }
    ASSERT(. < 0x8000, "text exceeds instruction region")
    . = 0x8000;
    .data : { *(.data .data.*) *(.sdata .sdata.*) *(.rodata .rodata.*) }
    .bss : { *(.bss .bss.*) *(.sbss .sbss.*) *(COMMON) }
    ASSERT(. < 0xf000, "data overlaps tohost")
    /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) }
}
