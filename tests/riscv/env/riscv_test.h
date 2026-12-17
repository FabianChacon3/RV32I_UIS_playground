/* Bare-metal TVM for this single-cycle core; upstream instruction tests unchanged. */
#ifndef MONOCICLO_RISCV_TEST_H
#define MONOCICLO_RISCV_TEST_H
#define TESTNUM gp
#define RVTEST_RV32U
#define RVTEST_RV64U
#define RVTEST_CODE_BEGIN \
    .section .text.init; .globl _start; .option norvc; .option norelax; \
    .align 2; _start: li TESTNUM, 0;
#define RVTEST_CODE_END
/* tohost=1 means PASS; failures encode (TESTNUM << 1) + 2. */
#define RVTEST_PASS \
    li x28, 1; li x29, 0xf000; sw x28, 0(x29); 99: j 99b;
#define RVTEST_FAIL \
    slli x28, TESTNUM, 1; addi x28, x28, 2; \
    li x29, 0xf000; sw x28, 0(x29); 98: j 98b;
#define RVTEST_DATA_BEGIN \
    .balign 16; .globl begin_signature; begin_signature:
#define RVTEST_DATA_END \
    .balign 16; .globl end_signature; end_signature:
#endif
