#include "riscv_test.h"

RVTEST_CODE_BEGIN
    li TESTNUM, 1
    lui t0, 1
    addi t0, t0, 1
    addi t1, t0, 2
    li t2, 0x1003
    bne t1, t2, fail

    li TESTNUM, 2
    la s0, scratch
    addi t1, zero, 42
    sw t1, 0(s0)
    lw t3, 0(s0)
    addi t4, t3, 1       # Load-use on rs1.
    li t2, 43
    bne t4, t2, fail
    lw t3, 0(s0)
    sw t3, 4(s0)         # Load-use on store data.
    lw t3, 4(s0)
    addi t4, zero, 28    # Immediate bits match x28, but rs2 is not read.
    li t2, 42
    bne t3, t2, fail
    lw zero, 4(s0)
    addi t5, zero, 0    # x0 cannot cause a load-use stall.
    bne t5, zero, fail

    li TESTNUM, 3
    li t5, 0
    beq t3, t2, taken
    sw zero, 4(s0)      # Both younger instructions must be flushed.
    addi t5, zero, 1
taken:
    bne t5, zero, fail
    lw t3, 4(s0)
    nop
    bne t3, t2, fail

    li TESTNUM, 4
    jal t0, jump_target
return_pc:
    j fail
jump_target:
    la t1, return_pc
    bne t0, t1, fail
    la t1, indirect_target
    addi t1, t1, 1
    jalr t0, 0(t1)      # Fresh rs1 needs forwarding. Target bit 0 is cleared.
indirect_return:
    j fail
indirect_target:
    la t1, indirect_return
    bne t0, t1, fail
    RVTEST_PASS
fail:
    RVTEST_FAIL
RVTEST_CODE_END

    .data
    .balign 4
scratch:
    .word 0, 0
