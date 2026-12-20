    .section .text.init
    .option norvc
    .option norelax
    .globl _start, fault_pc, handler
_start:
    la t0, handler
    csrw mtvec, t0
    lui s0, 0x8
    li x10, 77
    li x11, 0
    li t0, 0x10000
    li t1, 0x11223344
    sw t1, -4(t0)
    li t0, 0x3fc
    sw t1, 0(t0)
    li t0, 0x800
    sw t1, 0(t0)
#if CASE_ID == 7 || CASE_ID == 8
    li t0, 0x400
    li t1, 0x55
    sb t1, 0(t0)
#endif
#if CASE_ID == 9 || CASE_ID == 12
    li t1, 0x800
    csrw mie, t1
    csrsi mstatus, 8
#endif

#if CASE_ID == 2
    li t0, 0x10004
#elif CASE_ID == 7
    li t0, 0x3ff
#elif CASE_ID == 8
    li t0, 0x7ff
#elif CASE_ID == 11
    li t0, -1
#else
    li t0, 0x10000
#endif
    li x9, 45
    sw x9, 0(s0)
fault_pc:
#if CASE_ID == 1 || CASE_ID == 9
    lw x10, 0(t0)
    ecall                        // Simultaneous younger exception in E.
#elif CASE_ID == 2
    sw x9, 0(t0)
    jal x10, wrong_path          // Simultaneous younger jump and link.
#elif CASE_ID == 3
    jalr x10, 0(t0)              // Aligned transfer. The next fetch causes the trap.
#elif CASE_ID == 4
    lw zero, 0(t0)
#elif CASE_ID == 5
    lw x10, -2(t0)
#elif CASE_ID == 6
    sw x9, -2(t0)
#elif CASE_ID == 7 || CASE_ID == 8
    sw x9, 0(t0)
#elif CASE_ID == 10
    lhu x10, -2(t0)
    li t1, 0x1122
    bne x10, t1, wrong_path
    li t2, 1
    j report
#elif CASE_ID == 11
    lw x10, 0(t0)
#elif CASE_ID == 12
    ecall                        // Synchronous exception at the IRQ boundary.
#else
#error Invalid memory case
#endif
wrong_path:
    li x11, 99
    sw x11, 4(s0)
    li t2, 3
    j report

    .balign 4
handler:
    csrr t0, mcause
    csrr t1, mepc
    csrr t2, mtval
    sw t0, 16(s0)
    sw t1, 20(s0)
    sw t2, 24(s0)
    sw x10, 28(s0)
    li t2, 2
report:
    lui t3, 0xf
    sw t2, 0(t3)
1:  j 1b

    .data
    .space 32
