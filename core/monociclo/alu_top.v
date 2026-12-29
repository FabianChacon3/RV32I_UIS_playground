`timescale 1ns / 1ps
(* keep_hierarchy = "yes" *)
module alu_top (
    input wire [31:0] A, B,
    input wire [2:0] funct3,
    input wire funct7_5,
    input wire [2:0] ALUControl,
    output wire [31:0] Result,
    output wire Zero,
    output wire Compare,
    output wire [31:0] AddressSum
);
    // Comparisons use the same subtractor as SUB (ALUControl 5).
    wire subtract = ALUControl[0];
    wire [32:0] arithmetic = {1'b0,A} + {1'b0,(B ^ {32{subtract}})} + subtract;
    wire [31:0] add_res = arithmetic[31:0];
    wire equal = add_res == 0;
    wire less_unsigned = !arithmetic[32];
    wire less_signed = A[31] != B[31] ? A[31] : less_unsigned;
    reg comparison;
    always @(*) begin
        case (funct3)
            3'b000: comparison = equal;
            3'b001: comparison = !equal;
            3'b010, 3'b100: comparison = less_signed;
            3'b011, 3'b110: comparison = less_unsigned;
            3'b101: comparison = !less_signed;
            3'b111: comparison = !less_unsigned;
            default: comparison = 0;
        endcase
    end
    wire [31:0] shift_res;
    shifter_top shft(.A(A), .shamt(B[4:0]), .funct3_2(funct3[2]), .funct7(funct7_5), .outshift(shift_res));
    mux8_1_32 mux_final(.in0(add_res), .in1(add_res), .in2(A & B), .in3(A | B),
                       .in4(A ^ B), .in5({31'b0,comparison}), .in6(shift_res), .in7(shift_res),
                       .sel(ALUControl), .y(Result));
    assign Compare = comparison;
    assign AddressSum = add_res;
    assign Zero = ~(|Result);
endmodule
