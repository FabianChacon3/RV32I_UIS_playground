`timescale 1ns / 1ps

module Machine_CSRS(
    input clk, reset,
    input [11:0] addrD, addrE, addrM, addrW,
    input writeM, writeW,
    input [31:0] dataM, dataW,
    input trapW,
    input interruptW,
    input [3:0] causeW,
    input [31:0] pcW, valueW,
    input [2:0] pendingInterrupts,
    output implementedD,
    output reg [31:0] readE,
    output [31:0] vectorE, returnPcE,
    output globalInterruptE,
    output [2:0] enabledInterruptsE
);
    localparam [11:0] MSTATUS = 12'h300, MIE = 12'h304, MTVEC = 12'h305,
                      MEPC = 12'h341, MCAUSE = 12'h342, MTVAL = 12'h343, MIP = 12'h344;
    localparam [31:0] MSTATUS_MPP = 32'h00001800;

    reg mie, mpie;
    reg [2:0] interruptEnable;
    reg [31:0] mtvec, mepc, mcause, mtval;
    wire [31:0] mstatus = MSTATUS_MPP | {24'b0, mpie, 3'b0, mie, 3'b0};
    assign implementedD = addrD == MSTATUS || addrD == MIE || addrD == MTVEC ||
                          addrD == MEPC || addrD == MCAUSE || addrD == MTVAL || addrD == MIP;

    function [31:0] interrupt_bits;
        input [2:0] sources;
        begin
            interrupt_bits = {20'b0, sources[2], 3'b0, sources[1], 3'b0, sources[0], 3'b0};
        end
    endfunction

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
    wire [31:0] enableE = forwarded(interrupt_bits(interruptEnable), dataM, dataW,
                                  writeM && addrM == MIE, writeW && addrW == MIE);
    assign globalInterruptE = statusE[3];
    assign enabledInterruptsE = {enableE[11], enableE[7], enableE[3]};
    // mtvec implements Direct mode, and mepc is aligned for IALIGN=32.
    assign vectorE = forwarded(mtvec, dataM, dataW, writeM && addrM == MTVEC,
                              writeW && addrW == MTVEC) & 32'hfffffffc;
    assign returnPcE = forwarded(mepc, dataM, dataW, writeM && addrM == MEPC,
                                writeW && addrW == MEPC) & 32'hfffffffc;

    // The trap values share one read/forwarding port. The remaining CSRs
    // reuse the values already required by interrupt and redirection logic.
    wire [31:0] trapDataE = forwarded(addrE == MCAUSE ? mcause : mtval, dataM, dataW,
                                     writeM && addrM == addrE, writeW && addrW == addrE);
    always @(*) begin
        case (addrE)
            MSTATUS: readE = MSTATUS_MPP | (statusE & 32'h00000088);
            MIE:     readE = interrupt_bits(enabledInterruptsE);
            MTVEC:   readE = vectorE;
            MEPC:    readE = returnPcE;
            MCAUSE, MTVAL: readE = trapDataE;
            MIP:     readE = interrupt_bits(pendingInterrupts);
            default: readE = 0;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            mie <= 0;
            mpie <= 0;
            interruptEnable <= 0;
            mtvec <= 0;
            mepc <= 0;
            mcause <= 0;
            mtval <= 0;
        end else if (trapW) begin
            mpie <= mie;
            mie <= 0;
            mepc <= pcW & 32'hfffffffc;
            mcause <= {interruptW, 27'b0, causeW};
            mtval <= valueW;
        end else if (writeW) begin
            case (addrW)
                MSTATUS: {mpie, mie} <= {dataW[7], dataW[3]};
                MIE: interruptEnable <= {dataW[11], dataW[7], dataW[3]};
                MTVEC: mtvec <= dataW & 32'hfffffffc;
                MEPC: mepc <= dataW & 32'hfffffffc;
                MCAUSE: mcause <= dataW;
                MTVAL: mtval <= dataW;
                default: ;
            endcase
        end
    end
endmodule
