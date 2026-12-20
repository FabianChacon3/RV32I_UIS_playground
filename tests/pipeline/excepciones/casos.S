    .section .text.init
    .option norvc
    .option norelax
    .globl _start, fault_pc, trap_handler
_start:
#if CASE_ID != 13
    la t0, trap_handler
    csrw mtvec, t0
#endif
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
#elif CASE_ID == 11
    li t3, 8
    csrs mstatus, t3
#endif
    addi x9, zero, 45
    sw x9, 0(s0)
#if CASE_ID == 12
    csrw mtvec, zero
    csrw mtvec, t0           // M has priority over W on the following ECALL.
#elif CASE_ID == 13
    lw t0, 40(s0)
    csrw mtvec, t0           // Consume the load result in the CSR write.
#elif CASE_ID == 18
    li t2, 55
    csrw mcause, t2
    csrw mtval, t2           // Older CSR writes must precede the trap update.
#endif
fault_pc:
#if CASE_ID == 1 || CASE_ID == 11 || CASE_ID == 12 || CASE_ID == 13 || CASE_ID == 18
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
#elif CASE_ID == 14
    .word 0x02001513         // Reserved RV32I SLLI with bit 5 of shamt set.
#elif CASE_ID == 15
    .word 0x00001567         // JALR with invalid funct3.
#elif CASE_ID == 16
    csrr x10, 0x5ff          // Unimplemented supervisor CSR.
#elif CASE_ID == 17
    csrrw x10, mtval, x9
    csrrs x11, mtval, x9
    csrrc x12, mtval, x9
    bnez x10, failed
    bne x11, x9, failed
    bne x12, x9, failed
    csrrwi x10, mtval, 3
    csrrsi x11, mtval, 4
    csrrci x12, mtval, 2
    csrrs zero, mtval, zero
    csrrc zero, mtval, zero
    csrrsi zero, mtval, 0
    csrrci zero, mtval, 0
    csrr t2, mtval
    sw t2, 32(s0)
    j normal_exit
#else
#error missing exception case
#endif

    addi x11, zero, 99
    sw x11, 4(s0)
    j normal_exit

aligned_target:
    addi x12, zero, 1
normal_exit:
#if CASE_ID == 11
    csrr t3, mstatus
    andi t3, t3, 0x88
    sw t3, 36(s0)
#endif
    sw x10, 16(s0)
    sw x11, 20(s0)
    sw x12, 24(s0)
    li t5, 1
    j report
#if CASE_ID == 17
failed:
    li t5, 3
    j report
#endif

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
#if CASE_ID == 11
    csrr t3, mstatus
    andi t3, t3, 0x88
    sw t3, 32(s0)
    addi t1, t1, 4
    csrw mepc, t1
    mret
#else
    li t5, 2
#endif
report:
    lui t6, 0xf
    sw t5, 0(t6)
1:  j 1b

    .data
    .word 0, 0, -1, -1, 0, 0, 0, -1
    .word 0, 0, trap_handler
