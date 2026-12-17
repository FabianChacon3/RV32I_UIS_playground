`timescale 1ns / 1ps
(* keep_hierarchy = "yes" *)
module Instruction_memory #(parameter N = 16)(
    input clk, WE,
    input [31:0] A,
    input [31:0] WD,
    output wire [31:0] RD
);
    
   wire [N-3:0] As;
   assign As = A[N-1:2];
   wire valid_address = (A < (1 << N)) && (A[1:0] == 2'b00);
   wire [31:0] instruction;
   // Fuera del mapa no se reflejan direcciones bajas de la memoria.
   assign RD = valid_address ? instruction : 32'bx;
    
    My_memory #(.N(N-2), .FILENAME("program_ram0.mem")) my_ram0 (
        .clk(clk),
        .WE(WE && valid_address),
        .A(As), 
        .WD(WD[7:0]),
        .RD(instruction[7:0])
    );
    
    My_memory #(.N(N-2), .FILENAME("program_ram1.mem")) my_ram1 (
        .clk(clk),
        .WE(WE && valid_address),
        .A(As), 
        .WD(WD[15:8]),
        .RD(instruction[15:8])
    );
    
    My_memory #(.N(N-2), .FILENAME("program_ram2.mem")) my_ram2 (
        .clk(clk),
        .WE(WE && valid_address),
        .A(As), 
        .WD(WD[23:16]),
        .RD(instruction[23:16])
    );
    
    My_memory #(.N(N-2), .FILENAME("program_ram3.mem")) my_ram3 (
        .clk(clk),
        .WE(WE && valid_address),
        .A(As), 
        .WD(WD[31:24]),
        .RD(instruction[31:24])
    );
    
    
endmodule 


