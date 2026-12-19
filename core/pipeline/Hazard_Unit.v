`timescale 1ns / 1ps

module Hazard_Unit(
    input [4:0] rs1D, rs2D, rs1E, rs2E, rdE, rdM, rdW,
    input use_rs1D, use_rs2D, loadE, writeM, writeW,
    output stall,
    output [1:0] forwardA, forwardB
);
    assign stall = loadE && rdE != 0 &&
                   ((use_rs1D && rs1D == rdE) || (use_rs2D && rs2D == rdE));
    // M contains the newer result if both stages target the same register.
    assign forwardA = writeM && rdM != 0 && rdM == rs1E ? 2'b10 :
                      writeW && rdW != 0 && rdW == rs1E ? 2'b01 : 2'b00;
    assign forwardB = writeM && rdM != 0 && rdM == rs2E ? 2'b10 :
                      writeW && rdW != 0 && rdW == rs2E ? 2'b01 : 2'b00;
endmodule
