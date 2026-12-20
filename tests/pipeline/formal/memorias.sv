// Arbitrary read responses overapproximate all RAM contents. These tasks prove
// control safety. Coherence and instruction semantics require separate tasks.
module Instruction_memory #(parameter N = 16)(
    input clk, WE, input [31:0] A, WD, output [31:0] RD
);
    (* anyseq *) reg [31:0] data;
    assign RD = data;
endmodule
module Data_memory #(parameter N = 16, M = 32)(
    input clk, WE, input [31:0] A, input [M-1:0] WD,
    output [M-1:0] RD, input [2:0] funct3
);
    (* anyseq *) reg [M-1:0] data;
    assign RD = data;
endmodule
