    .section .text.init
    .option norvc
    .option norelax
    .globl _start, boundary, handler
_start:
    la t0, handler
    csrw mtvec, t0
    lui s0, 0x8
    addi s1, zero, 0              // Number of services performed.
    li s2, IRQ_COUNT
    addi x10, zero, 0
    li t0, IRQ_MASK
#if !ENABLE_SOURCE_LAST
    csrw mie, t0
#endif
    csrw mip, zero                // Pending pins are observable and read-only.
    csrr t4, mip
    sw t4, 16(s0)
    addi t5, zero, 45
    sw t5, 0(s0)
#if GLOBAL_IRQ
    csrsi mstatus, 8
#endif
#if ENABLE_SOURCE_LAST
    csrw mie, t0
#endif
boundary:
    addi x10, x10, 1              // Must execute exactly once after the returns.
    sw x10, 4(s0)
1:  bne s1, s2, 1b
    csrr t4, mip
    sw t4, 24(s0)
    csrr t4, mie
    sw t4, 20(s0)
    csrr t4, mstatus
    andi t4, t4, 0x88
    sw t4, 28(s0)
    lui t3, 0xf
    addi t2, zero, 1
    sw t2, 0(t3)
2:  j 2b

    .balign 4
handler:
    slli t0, s1, 4
    add t0, s0, t0
    csrr t1, mcause
    sw t1, 64(t0)
    csrr t1, mepc
    sw t1, 68(t0)
    csrr t1, mtval
    sw t1, 72(t0)
    csrr t1, mstatus
    andi t1, t1, 0x88
    sw t1, 76(t0)
    addi s1, s1, 1
    mret

    .data
    .space 128
