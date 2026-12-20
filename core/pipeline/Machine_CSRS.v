`timescale 1ns / 1ps

module Machine_CSRS(
    input clk, reset,
    input [11:0] addrD, addrE, addrM, addrW,
    input writeM, writeW,
    input [31:0] dataM, dataW,
    input trapW,
    input [3:0] causeW,
    input [31:0] pcW, valueW,
    output implementedD,
    output reg [31:0] readE,
    output [31:0] vectorE, returnPcE
);
    localparam [11:0] MSTATUS = 12'h300, MTVEC = 12'h305,
                      MEPC = 12'h341, MCAUSE = 12'h342, MTVAL = 12'h343;
    localparam [31:0] MSTATUS_MPP = 32'h00001800;

    reg mie, mpie;
    reg [31:0] mtvec, mepc, mcause, mtval;
    wire [31:0] mstatus = MSTATUS_MPP | {24'b0, mpie, 3'b0, mie, 3'b0};
    assign implementedD = addrD == MSTATUS || addrD == MTVEC || addrD == MEPC ||
                          addrD == MCAUSE || addrD == MTVAL;

    function [31:0] forwarded;
        input [31:0] stored, newer, older;
        input hitM, hitW;
        begin
            forwarded = hitM ? newer : hitW ? older : stored;
        end
    endfunction

    // E sees older unretired writes. Only W can change the stored CSR state.
    wire [31:0] statusE = forwarded(mstatus, dataM, dataW, writeM && addrM == MSTATUS,
                                  writeW && addrW == MSTATUS);
    wire [31:0] mcauseE = forwarded(mcause, dataM, dataW, writeM && addrM == MCAUSE,
                                  writeW && addrW == MCAUSE);
    wire [31:0] mtvalE = forwarded(mtval, dataM, dataW, writeM && addrM == MTVAL,
                                 writeW && addrW == MTVAL);
    // mtvec implements Direct mode, and mepc is aligned for IALIGN=32.
    assign vectorE = forwarded(mtvec, dataM, dataW, writeM && addrM == MTVEC,
                              writeW && addrW == MTVEC) & 32'hfffffffc;
    assign returnPcE = forwarded(mepc, dataM, dataW, writeM && addrM == MEPC,
                                writeW && addrW == MEPC) & 32'hfffffffc;

    always @(*) begin
        case (addrE)
            MSTATUS: readE = MSTATUS_MPP | (statusE & 32'h00000088);
            MTVEC:   readE = vectorE;
            MEPC:    readE = returnPcE;
            MCAUSE:  readE = mcauseE;
            MTVAL:   readE = mtvalE;
            default: readE = 0;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            mie <= 0;
            mpie <= 0;
            mtvec <= 0;
            mepc <= 0;
            mcause <= 0;
            mtval <= 0;
        end else if (trapW) begin
            mpie <= mie;
            mie <= 0;
            mepc <= pcW & 32'hfffffffc;
            mcause <= {28'b0, causeW};
            mtval <= valueW;
        end else if (writeW) begin
            case (addrW)
                MSTATUS: {mpie, mie} <= {dataW[7], dataW[3]};
                MTVEC: mtvec <= dataW & 32'hfffffffc;
                MEPC: mepc <= dataW & 32'hfffffffc;
                MCAUSE: mcause <= dataW;
                MTVAL: mtval <= dataW;
                default: ;
            endcase
        end
    end
endmodule
