`timescale 1ns / 1ps
(* keep_hierarchy = "yes" *)
module Data_memory #(
    parameter N = 16,
    parameter M = 32,
    parameter SYNC_READ = 0
)(
    input clk,
    input WE,
    input [31:0] A,
    input [M-1:0] WD,
    output reg [M-1:0] RD,
    input [2:0] funct3,
    input [31:0] RA,
    input [2:0] RFUNCT3
);
    // Each byte lane has one address and one write port, even across words.
    localparam WORDS = 1 << (N-2);
    localparam [32:0] BYTES = 33'd1 << N;
    reg [7:0] bank0 [0:WORDS-1];
    reg [7:0] bank1 [0:WORDS-1];
    reg [7:0] bank2 [0:WORDS-1];
    reg [7:0] bank3 [0:WORDS-1];

    wire [2:0] width_bytes = funct3 == 0 ? 3'd1 : funct3 == 1 ? 3'd2 : funct3 == 2 ? 3'd4 : 3'd0;
    wire store_valid = WE && width_bytes != 0 && {1'b0,A} + width_bytes <= BYTES;
    wire [3:0] write_mask = width_bytes == 1 ? 4'b0001 : width_bytes == 2 ? 4'b0011 : 4'b1111;
    wire [7:0] doubled_mask = {write_mask,write_mask};
    wire [3:0] bank_mask = (doubled_mask << A[1:0]) >> 4;
    wire [63:0] doubled_data = {WD[31:0],WD[31:0]};
    wire [31:0] bank_data = (doubled_data << {A[1:0],3'b0}) >> 32;
    wire [N-3:0] wa0 = A[N-1:2] + (A[1:0] > 0);
    wire [N-3:0] wa1 = A[N-1:2] + (A[1:0] > 1);
    wire [N-3:0] wa2 = A[N-1:2] + (A[1:0] > 2);
    wire [N-3:0] wa3 = A[N-1:2];
    wire [3:0] bank_we = {4{store_valid}} & bank_mask;

    always @(posedge clk) if (bank_we[0]) bank0[wa0] <= bank_data[7:0];
    always @(posedge clk) if (bank_we[1]) bank1[wa1] <= bank_data[15:8];
    always @(posedge clk) if (bank_we[2]) bank2[wa2] <= bank_data[23:16];
    always @(posedge clk) if (bank_we[3]) bank3[wa3] <= bank_data[31:24];

    wire [31:0] request = SYNC_READ ? RA : A;
    wire [N-3:0] ra0 = request[N-1:2] + (request[1:0] > 0);
    wire [N-3:0] ra1 = request[N-1:2] + (request[1:0] > 1);
    wire [N-3:0] ra2 = request[N-1:2] + (request[1:0] > 2);
    wire [N-3:0] ra3 = request[N-1:2];
    wire [31:0] bank_read;
    wire [31:0] read_address;
    wire [2:0] read_funct3;
    generate if (SYNC_READ) begin : synchronous
        reg [31:0] raw, forwarded_data;
        reg [3:0] forward_mask;
        reg [31:0] address_q;
        reg [2:0] funct3_q;
        always @(posedge clk) begin
            raw <= {bank3[ra3],bank2[ra2],bank1[ra1],bank0[ra0]};
            address_q <= RA;
            funct3_q <= RFUNCT3;
            // Explicit write-first forwarding, including a cross-word store.
            forward_mask <= bank_we & {wa3 == ra3,wa2 == ra2,wa1 == ra1,wa0 == ra0};
            forwarded_data <= bank_data;
        end
        for (genvar lane = 0; lane < 4; lane = lane + 1) begin : bypass
            assign bank_read[8*lane +: 8] = forward_mask[lane] ? forwarded_data[8*lane +: 8] : raw[8*lane +: 8];
        end
        assign read_address = address_q;
        assign read_funct3 = funct3_q;
    end else begin : asynchronous
        assign bank_read = {bank3[ra3],bank2[ra2],bank1[ra1],bank0[ra0]};
        assign read_address = A;
        assign read_funct3 = funct3;
    end endgenerate

    wire [63:0] doubled_read = {bank_read,bank_read};
    wire [31:0] aligned = doubled_read >> {read_address[1:0],3'b0};
    wire [31:0] a1 = read_address+1, a2 = read_address+2, a3 = read_address+3;
    wire [7:0] b0 = {1'b0,read_address} < BYTES ? aligned[7:0] : 8'bx;
    wire [7:0] b1 = {1'b0,a1} < BYTES ? aligned[15:8] : 8'bx;
    wire [7:0] b2 = {1'b0,a2} < BYTES ? aligned[23:16] : 8'bx;
    wire [7:0] b3 = {1'b0,a3} < BYTES ? aligned[31:24] : 8'bx;
    always @(*) begin
        case (read_funct3)
            3'b000: RD = {{24{b0[7]}},b0};
            3'b001: RD = {{16{b1[7]}},b1,b0};
            3'b100: RD = {24'b0,b0};
            3'b101: RD = {16'b0,b1,b0};
            default: RD = {b3,b2,b1,b0};
        endcase
    end

`ifndef SYNTHESIS
    // Testbench access to the architectural word layout, independent of banking.
    task write_word(input integer index, input [31:0] value);
        begin
            bank0[index] = value[7:0]; bank1[index] = value[15:8];
            bank2[index] = value[23:16]; bank3[index] = value[31:24];
        end
    endtask
    function [31:0] read_word(input integer index);
        read_word = {bank3[index],bank2[index],bank1[index],bank0[index]};
    endfunction
`endif
endmodule
