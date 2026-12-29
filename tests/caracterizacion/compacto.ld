OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
    . = 0;
    .text : { *(.text.init) *(.text .text.*) }
    ASSERT(. <= MEM_BYTES - 32, "Compact program exceeds instruction memory")
    . = MEM_BYTES - 32;
    .data : { *(.data .data.*) }
    tohost = MEM_BYTES - 4;
    ASSERT(. <= tohost, "Data exceeds compact memory")
    /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) }
}
