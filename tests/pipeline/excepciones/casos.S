    .section .text.init
    .option norvc
    .option norelax
    .globl _start, fault_pc, trap_handler
_start:
    la t0, trap_handler
    csrw mtvec, t0
    lui s0, 0x8
    addi x10, zero, 77
    addi x11, zero, 0
    addi x12, zero, 0
#if CASE_ID == 7
    la t1, fault_pc
    addi t1, t1, 3
#elif CASE_ID == 9
    la t1, aligned_target
    addi t1, t1, 1
#endif
    addi x9, zero, 45
    sw x9, 0(s0)
fault_pc:
#if CASE_ID == 1
    ecall
#elif CASE_ID == 2
    ebreak
#elif CASE_ID == 3
    .word 0                  // All-zero encoding is illegal.
#elif CASE_ID == 4
    .word 0x02060533         // mul x10,x12,x0, unsupported without M
#elif CASE_ID == 5
    .word 0x00000163         // beq x0,x0,PC+2
#elif CASE_ID == 6
    .word 0x0020056f         // jal x10,PC+2
#elif CASE_ID == 7 || CASE_ID == 9
    jalr x10, 0(t1)
#elif CASE_ID == 8
    .word 0x00001163         // bne x0,x0,PC+2
#elif CASE_ID == 10
    j aligned_target
    ecall                    // Younger than a taken jump, so it must be discarded.
#else
#error missing exception case
#endif

    addi x11, zero, 99
    sw x11, 4(s0)
    j normal_exit

aligned_target:
    addi x12, zero, 1
normal_exit:
    sw x10, 16(s0)
    sw x11, 20(s0)
    sw x12, 24(s0)
    li t5, 1
    j report

    .balign 32
trap_handler:
    csrr t0, mcause
    csrr t1, mepc
    csrr t2, mtval
    sw t0, 8(s0)
    sw t1, 12(s0)
    sw x10, 16(s0)
    sw x11, 20(s0)
    sw x12, 24(s0)
    sw t2, 28(s0)
    li t5, 2
report:
    lui t6, 0xf
    sw t5, 0(t6)
1:  j 1b

    .data
    .word 0, 0, -1, -1, 0, 0, 0, -1
