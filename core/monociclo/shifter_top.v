`timescale 1ns / 1ps
module shifter_top (
    input wire [31:0] A,
    input wire [4:0] shamt,
    input wire funct3_2,
    input wire funct7,
    output wire [31:0] outshift
);
    // Reverse for left shifts, sharing a single arithmetic right barrel shifter.
    wire [31:0] reversed, shifted, reverse_shifted;
    for (genvar bit_index = 0; bit_index < 32; bit_index = bit_index + 1) begin : reverse_bits
        assign reversed[bit_index] = A[31-bit_index];
        assign reverse_shifted[bit_index] = shifted[31-bit_index];
    end
    wire [31:0] operand = funct3_2 ? A : reversed;
    wire signed [32:0] extended = {funct7 && A[31],operand};
    assign shifted = extended >>> shamt;
    assign outshift = funct3_2 ? shifted : reverse_shifted;
endmodule
