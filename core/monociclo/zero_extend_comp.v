`timescale 1ns / 1ps
module zero_extend_comp(
    input wire [31:0] A, B,
    input wire [2:0] funct3,
    output reg [31:0] result
);
    always @(*) begin
        case (funct3)
            3'b000: result = {31'b0, A == B};
            3'b001: result = {31'b0, A != B};
            3'b010: result = {31'b0, $signed(A) < $signed(B)};
            3'b011: result = {31'b0, A < B};
            3'b100: result = {31'b0, $signed(A) < $signed(B)};
            3'b101: result = {31'b0, $signed(A) >= $signed(B)};
            3'b110: result = {31'b0, A < B};
            3'b111: result = {31'b0, A >= B};
            default: result = 32'b0;
        endcase
    end
endmodule
