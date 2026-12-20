"""Generate bounded RV32I programs with reproducible hazard-heavy instruction mixes."""
from random import Random

SEEDS = tuple(range(1, 17))
BLOCKS = 80
REGS = ("x5", "x6", "x7", "x11", "x12", "x13", "x14", "x15", "x16", "x17")
ALU = ("add", "sub", "xor", "or", "and", "sll", "srl", "sra", "slt", "sltu")
LOAD = ("lb", "lbu", "lh", "lhu", "lw")
STORE = ("sb", "sh", "sw")


def program(seed):
    rng = Random(seed)
    lines = ['#include "riscv_test.h"', "RVTEST_CODE_BEGIN", "    la s0, scratch"]
    lines += [f"    li {reg}, 0x{rng.getrandbits(32):08x}" for reg in REGS]

    # The hand-built cross starts each seed with consumers in every relevant path.
    lines += [
        "    li s1, 0xfff0",
        "    li x5, 0x81234567",
        "    sw x5, 12(s1)",
        "    lw x6, 12(s1)",
        "    add x7, x6, x6",
        "    lui x5, 3",
        "    addi x5, x5, 7",
        "    add x7, x5, x5",
        "    sw s0, 0(s0)",
        "    lw x6, 0(s0)",
        "    sw x7, 4(x6)",
        "    lw x6, 4(s0)",
        "    sw x6, 8(s0)",
        "    lw x6, 8(s0)",
        "    beq x6, x7, initial_target",
        "    sw zero, 8(s0)",
        "    addi x7, zero, 0",
        "initial_target:",
        "    la x18, indirect_target",
        "    addi x18, x18, 1",
        "    sw x18, 12(s0)",
        "    lw x19, 12(s0)",
        "    jalr x20, 0(x19)",
        "    addi x7, zero, 0",
        "    sw zero, 8(s0)",
        "indirect_target:",
        "    li x18, 3",
        "countdown:",
        "    addi x18, x18, -1",
        "    bne x18, zero, countdown",
    ]

    for index in range(BLOCKS):
        a, b, c = rng.sample(REGS, 3)
        offset = rng.randrange(16, 124)
        mode = rng.randrange(5)
        if mode == 0:
            lines += [f"    {rng.choice(ALU)} {a}, {b}, {c}",
                      f"    {rng.choice(ALU)} {a}, {a}, {b}",
                      f"    {rng.choice(ALU)} {c}, {a}, {a}"]
        elif mode == 1:
            lines += [f"    {rng.choice(STORE)} {a}, {offset}(s0)",
                      f"    {rng.choice(LOAD)} {b}, {offset}(s0)",
                      f"    {rng.choice(ALU)} {c}, {b}, {a}"]
        elif mode == 2:
            lines += [f"    {rng.choice(LOAD)} {b}, {offset}(s0)",
                      f"    {rng.choice(STORE)} {b}, {offset + 4}(s0)",
                      f"    lbu {c}, {offset + 3}(s0)",
                      f"    lbu {a}, {offset + 7}(s0)"]
        elif mode == 3:
            if rng.getrandbits(1):
                lines.append(f"    addi {b}, {a}, 0")
            lines += [f"    {rng.choice(('beq', 'bne', 'blt', 'bge', 'bltu', 'bgeu'))} {a}, {b}, target_{index}",
                      f"    sw {c}, {offset}(s0)",
                      f"    addi {c}, {a}, {rng.randint(-2048, 2047)}",
                      f"target_{index}:"]
        else:
            lines += [f"    lw {a}, {offset}(s0)",
                      f"    addi {c}, zero, {a[1:]}",
                      f"    {rng.choice(ALU)} {b}, {a}, {c}"]
    lines += [
        # Read the entire scratchpad before PASS to expose stray writes.
        "    li x18, 0",
        "    li x19, 256",
        "scan:",
        "    add x20, s0, x18",
        "    lw x21, 0(x20)",
        "    addi x18, x18, 4",
        "    bltu x18, x19, scan",
        "    RVTEST_PASS",
        "RVTEST_CODE_END",
        "    .data",
        "    .balign 4",
        "scratch:",
    ]
    lines += [f"    .word 0x{rng.getrandbits(32):08x}" for _ in range(64)]
    return "\n".join(lines) + "\n"
