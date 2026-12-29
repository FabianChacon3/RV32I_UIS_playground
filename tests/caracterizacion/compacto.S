/* Eight repetitions of the same patterns as pipeline/ibex/benchmark.S.
 * Data and terminal store are relocated by compacto.ld.
 */
    .section .text.init
    .globl _start, measure_begin, measure_end
    .option norvc
    .option norelax
_start:
    la s0, scratch
    li s1, 0
    li t0, 0
measure_begin:
    .rept 8
#if BENCH_ID == 1
    addi t0, zero, 1
#elif BENCH_ID == 2
    addi t0, t0, 1
#elif BENCH_ID == 3
    lw t0, 0(s0)
    addi t1, zero, 1
#elif BENCH_ID == 4
    lw t0, 0(s0)
    addi t1, t0, 1
#elif BENCH_ID == 5
    bne zero, zero, .+12
#elif BENCH_ID == 6
    beq zero, zero, 1f
    sw zero, 0(s0)
    addi s1, zero, 1
1:
#elif BENCH_ID == 7
    auipc t0, 0
    addi t0, t0, 17
    jalr zero, 0(t0)
    addi s1, zero, 1
#else
#error Invalid BENCH_ID
#endif
    .endr
measure_end:
    nop
#if BENCH_ID == 1
    li t2, 1
    bne t0, t2, fail
#elif BENCH_ID == 2
    li t2, 8
    bne t0, t2, fail
#elif BENCH_ID == 3
    li t2, 1
    bne t1, t2, fail
#elif BENCH_ID == 4
    li t2, 43
    bne t1, t2, fail
#endif
    bne s1, zero, fail
    lw t2, 0(s0)
    li t1, 42
    bne t2, t1, fail
    li t0, 1
    j finish
fail:
    li t0, 2
finish:
    la t1, tohost
    sw t0, 0(t1)
2:  j 2b

    .data
    .balign 4
scratch:
    .word 42
