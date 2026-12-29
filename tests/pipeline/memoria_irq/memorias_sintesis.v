// Preserve the RAM interfaces while measuring the pipeline logic in isolation.
(* black_box *)
module Instruction_memory #(parameter N = 16, SYNC_READ = 0, LOADER_COLLISION = 0)(
    input clk, WE,
    input [31:0] A, WD,
    output [31:0] RD, input [31:0] RA, input LOADER_HIT
);
endmodule

(* black_box *)
module Data_memory #(parameter N = 16, M = 32, SYNC_READ = 0)(
    input clk, WE,
    input [31:0] A,
    input [M-1:0] WD,
    output [M-1:0] RD,
    input [2:0] funct3, input [31:0] RA, input [2:0] RFUNCT3
);
endmodule
