`timescale 1ns / 1ps

module RV32I_Pipe #(parameter MEM_ADDR_BITS = 16)(
    input clk, WE_mem,
    input [31:0] WD_mem,
    input Reset,
    input [3:0] INPUTSP1,
    output reg [6:0] READINGP1
);
    reg [31:0] pcF, pcD, instrD;
    reg validD;
    wire [31:0] instrF;
    wire active = !Reset && !WE_mem;
    Instruction_memory #(.N(MEM_ADDR_BITS)) imem(
        .clk(clk), .WE(WE_mem), .A(pcF), .WD(WD_mem), .RD(instrF)
    );

    wire [6:0] opD = instrD[6:0];
    wire [4:0] rs1D = instrD[19:15], rs2D = instrD[24:20];
    wire use_rs1D, use_rs2D, decodeTrapD, csrAccessD, mretD, csrImplementedD;
    wire [3:0] decodeCauseD;
    Pipeline_Decoder encoding(
        .instruction(instrD), .csrImplemented(csrImplementedD), .trap(decodeTrapD),
        .cause(decodeCauseD), .csrAccess(csrAccessD), .mret(mretD),
        .useRs1(use_rs1D), .useRs2(use_rs2D)
    );
    wire regWriteD, memWriteD, branchD, jumpD, aluSrcD;
    wire [1:0] immSrcD, resultSrcD, aluOpD;
    wire [2:0] aluControlD;
    wire [31:0] immediateD, raw1D, raw2D;
    Main_decoder decode(
        .op(opD), .funct3(instrD[14:12]), .RegWrite(regWriteD), .ImmSrc(immSrcD),
        .ALUSrc(aluSrcD), .MemWrite(memWriteD), .Branch(branchD), .Jump(jumpD),
        .ResultSrc(resultSrcD), .ALUOp(aluOpD)
    );
    ALU_decoder alu_decode(
        .ALUOp(aluOpD), .funct3(instrD[14:12]), .funct7(instrD[30]), .ALUControl(aluControlD)
    );
    ImmExt immediate(.instr(instrD[31:7]), .instr_4(instrD[4]), .ImmSrc(immSrcD), .imm_ext(immediateD));

    reg validE, regWriteE, memWriteE, branchE, jumpE, aluSrcE;
    reg decodeTrapE, csrAccessE, mretE;
    reg [3:0] decodeCauseE;
    reg [31:0] pcE, instrE, operand1E, operand2E, immediateE;
    reg [1:0] resultSrcE;
    reg [2:0] aluControlE;
    wire [4:0] rs1E = instrE[19:15], rs2E = instrE[24:20], rdE = instrE[11:7];

    reg validM, regWriteM, memWriteM, redirectM;
    reg trapM, csrWriteM;
    reg [3:0] trapCauseM;
    reg [31:0] trapValueM, csrDataM;
    reg [11:0] csrAddrM;
    reg [31:0] pcM, instrM, nextPcM, aluM, storeM, directM;
    reg [1:0] resultSrcM;
    wire [4:0] rdM = instrM[11:7];
    wire [31:0] resultM = resultSrcM == 2'b00 ? aluM : directM;

    reg validW, regWriteW, memWriteW, redirectW;
    reg trapW, csrWriteW;
    reg [3:0] trapCauseW;
    reg [31:0] trapValueW, csrDataW;
    reg [11:0] csrAddrW;
    reg [31:0] pcW, instrW, nextPcW, resultW, addressW;
    wire [4:0] rdW = instrW[11:7];
    wire writeback = active && validW && regWriteW && rdW != 0;
    regfile regs(
        .clk(clk), .WE(writeback), .A1(rs1D), .A2(rs2D), .A3(rdW),
        .WD3(resultW), .RD1(raw1D), .RD2(raw2D)
    );

    wire stall;
    wire [1:0] forwardA, forwardB;
    Hazard_Unit hazards(
        .rs1D(rs1D), .rs2D(rs2D), .use_rs1D(validD && use_rs1D), .use_rs2D(validD && use_rs2D),
        .rs1E(rs1E), .rs2E(rs2E), .rdE(rdE), .rdM(rdM), .rdW(rdW),
        .loadE(validE && resultSrcE == 2'b01),
        .writeM(validM && regWriteM && resultSrcM != 2'b01),
        .writeW(validW && regWriteW), .stall(stall), .forwardA(forwardA), .forwardB(forwardB)
    );
    wire [31:0] srcA = forwardA == 2 ? resultM : forwardA == 1 ? resultW : operand1E;
    wire [31:0] srcBreg = forwardB == 2 ? resultM : forwardB == 1 ? resultW : operand2E;
    wire [31:0] srcB = aluSrcE ? immediateE : srcBreg;
    wire [2:0] funct3E = instrE[14:12];
    wire [11:0] csrAddrE = mretE ? 12'h300 : instrE[31:20];
    wire [31:0] csrReadE, trapVectorE, returnPcE;
    wire [31:0] csrSourceE = funct3E[2] ? {27'b0, rs1E} : srcA;
    wire csrWriteE = mretE || (csrAccessE && (funct3E[1:0] == 2'b01 || rs1E != 0));
    reg [31:0] csrDataE;
    always @(*) begin
        if (mretE)
            csrDataE = {24'b0, 1'b1, 3'b0, csrReadE[7], 3'b0};
        else begin
            case (funct3E[1:0])
                2'b01: csrDataE = csrSourceE;
                2'b10: csrDataE = csrReadE | csrSourceE;
                2'b11: csrDataE = csrReadE & ~csrSourceE;
                default: csrDataE = 0;
            endcase
        end
    end
    Machine_CSRS csrs(
        .clk(clk), .reset(Reset), .addrD(instrD[31:20]), .addrE(csrAddrE),
        .addrM(csrAddrM), .addrW(csrAddrW), .writeM(validM && csrWriteM),
        .writeW(active && validW && csrWriteW), .dataM(csrDataM), .dataW(csrDataW),
        .trapW(active && trapW), .causeW(trapCauseW), .pcW(pcW), .valueW(trapValueW),
        .implementedD(csrImplementedD), .readE(csrReadE), .vectorE(trapVectorE), .returnPcE(returnPcE)
    );
    wire [31:0] aluE;
    wire zeroE;
    alu_top alu(
        .A(srcA), .B(srcB), .funct3(instrE[14:12]), .funct7_5(instrE[30]),
        .ALUControl(aluControlE), .Result(aluE), .Zero(zeroE)
    );
    wire [31:0] pcPlus4E = pcE + 32'd4;
    wire [31:0] relativeE = pcE + immediateE;
    wire jalrE = instrE[6:0] == 7'h67;
    wire transferE = jumpE || (branchE && !zeroE) || mretE;
    wire [31:0] targetE = mretE ? returnPcE : jalrE ? (aluE & 32'hfffffffe) : relativeE;
    wire trapE = active && validE && (decodeTrapE || (transferE && targetE[1:0] != 0));
    wire [3:0] trapCauseE = decodeTrapE ? decodeCauseE : 4'd0;
    wire [31:0] trapValueE = !decodeTrapE ? targetE : decodeCauseE == 4'd2 ? instrE :
                             decodeCauseE == 4'd3 ? pcE : 32'b0;
    wire redirect = validE && transferE && !trapE;
    wire [31:0] nextPcE = redirect ? targetE : pcPlus4E;
    wire [31:0] directE = resultSrcE == 2'b10 ? pcPlus4E :
                          instrE[6:0] == 7'h17 ? relativeE : immediateE;

    // Preserve the legacy I/O window, without aliasing it at higher addresses.
    wire ioM = aluM[31:10] == 22'd1;
    wire storeEnable = active && validM && memWriteM;
    wire [31:0] ramDataM;
    wire [31:0] loadDataM = ioM ? {28'b0, INPUTSP1} : ramDataM;
    Data_memory #(.N(MEM_ADDR_BITS)) dmem(
        .clk(clk), .WE(storeEnable && !ioM), .A(aluM), .WD(storeM),
        .RD(ramDataM), .funct3(instrM[14:12])
    );
    always @(posedge clk)
        if (storeEnable && ioM) READINGP1 <= storeM[6:0];

    // Traps discard F/D and the faulting E instruction. Only their metadata
    // advances to W, where older instructions have already committed.
    always @(posedge clk) begin
        if (Reset) begin
            pcF <= 0;
            validD <= 0;
            validE <= 0;
            validM <= 0;
            validW <= 0;
            trapM <= 0;
            trapW <= 0;
        end else if (WE_mem) begin
            pcF <= pcF + 32'd4;
            validD <= 0;
            validE <= 0;
            validM <= 0;
            validW <= 0;
            trapM <= 0;
            trapW <= 0;
        end else begin
            if (trapE) begin
                pcF <= trapVectorE;
                validD <= 0;
            end else if (redirect) begin
                pcF <= targetE;
                validD <= 0;
            end else if (!stall) begin
                pcF <= pcF + 32'd4;
                validD <= 1;
                pcD <= pcF;
                instrD <= instrF;
            end

            validE <= validD && !stall && !redirect && !trapE;
            pcE <= pcD;
            instrE <= instrD;
            operand1E <= writeback && rs1D == rdW ? resultW : raw1D;
            operand2E <= writeback && rs2D == rdW ? resultW : raw2D;
            immediateE <= immediateD;
            regWriteE <= regWriteD || csrAccessD;
            memWriteE <= memWriteD;
            branchE <= branchD;
            jumpE <= jumpD;
            aluSrcE <= aluSrcD;
            aluControlE <= aluControlD;
            resultSrcE <= resultSrcD;
            decodeTrapE <= decodeTrapD;
            decodeCauseE <= decodeCauseD;
            csrAccessE <= csrAccessD;
            mretE <= mretD;

            validM <= validE && !trapE;
            pcM <= pcE;
            instrM <= instrE;
            nextPcM <= nextPcE;
            redirectM <= redirect;
            aluM <= csrAccessE ? csrReadE : aluE;
            storeM <= srcBreg;
            directM <= directE;
            regWriteM <= regWriteE;
            memWriteM <= memWriteE;
            resultSrcM <= resultSrcE;
            trapM <= trapE;
            trapCauseM <= trapCauseE;
            trapValueM <= trapValueE;
            csrWriteM <= csrWriteE;
            csrAddrM <= csrAddrE;
            csrDataM <= csrDataE;

            validW <= validM;
            pcW <= pcM;
            instrW <= instrM;
            nextPcW <= nextPcM;
            redirectW <= redirectM;
            addressW <= aluM;
            memWriteW <= memWriteM;
            regWriteW <= regWriteM;
            resultW <= resultSrcM == 2'b01 ? loadDataM : resultM;
            trapW <= trapM;
            trapCauseW <= trapCauseM;
            trapValueW <= trapValueM;
            csrWriteW <= csrWriteM;
            csrAddrW <= csrAddrM;
            csrDataW <= csrDataM;
        end
    end
endmodule
