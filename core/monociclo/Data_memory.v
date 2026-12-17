`timescale 1ns / 1ps
(* keep_hierarchy = "yes" *)
module Data_memory #(
    parameter N = 16,
    parameter M = 32
)(
    input clk,
    input WE,
    input [31:0] A,
    input [M-1:0] WD,
    output reg [M-1:0] RD,
    input [2:0] funct3
);
    // Direcciones en bytes, little-endian; incluye accesos desalineados.
    reg [31:0] my_mem [0:(1<<(N-2))-1];
    wire [31:0] a1 = A + 1, a2 = A + 2, a3 = A + 3;
    // Referencias directas para actualizar la lectura tambien al escribir la RAM.
    wire [7:0] b0 = A < (1 << N) ? my_mem[A >> 2][8*A[1:0] +: 8] : 8'bx;
    wire [7:0] b1 = a1 < (1 << N) ? my_mem[a1 >> 2][8*a1[1:0] +: 8] : 8'bx;
    wire [7:0] b2 = a2 < (1 << N) ? my_mem[a2 >> 2][8*a2[1:0] +: 8] : 8'bx;
    wire [7:0] b3 = a3 < (1 << N) ? my_mem[a3 >> 2][8*a3[1:0] +: 8] : 8'bx;
    wire [31:0] word_at = {b3, b2, b1, b0};
    always @(*) begin
        case (funct3)
            3'b000: RD = {{24{word_at[7]}}, word_at[7:0]};
            3'b001: RD = {{16{word_at[15]}}, word_at[15:0]};
            3'b100: RD = {24'b0, word_at[7:0]};
            3'b101: RD = {16'b0, word_at[15:0]};
            default: RD = word_at;
        endcase
    end
    integer i;
    integer width_bytes;
    reg [31:0] write_address;
    always @(posedge clk) begin
        case (funct3)
            3'b000: width_bytes = 1;
            3'b001: width_bytes = 2;
            3'b010: width_bytes = 4;
            default: width_bytes = 0;
        endcase
        if (WE && A < (1 << N) && A <= (1 << N) - width_bytes)
            for (i = 0; i < 4; i = i + 1)
                if (i < width_bytes) begin
                    write_address = A + i;
                    my_mem[write_address >> 2][8*write_address[1:0] +: 8] <= WD[8*i +: 8];
                end
    end
endmodule
