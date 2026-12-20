`timescale 1ns / 1ps

// Machine interrupt sources, in bit order external, timer, software.
module Machine_Interrupts(
    input globalEnable,
    input [2:0] enabled, pending,
    output request,
    output [1:0] causeHigh
);
    wire [2:0] eligible = enabled & pending;
    assign request = globalEnable && |eligible;
    // Standard descending priority within M-mode: external, software, timer.
    // The three mcause values share their two low bits.
    assign causeHigh = {eligible[2], !(eligible[2] || eligible[0])};
endmodule
