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
    wire use_rs1D = opD == 7'h33 || opD == 7'h13 || opD == 7'h03 ||
                    opD == 7'h23 || opD == 7'h63 || opD == 7'h67;
    wire use_rs2D = opD == 7'h33 || opD == 7'h23 || opD == 7'h63;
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
    reg [31:0] pcE, instrE, operand1E, operand2E, immediateE;
    reg [1:0] resultSrcE;
    reg [2:0] aluControlE;
    wire [4:0] rs1E = instrE[19:15], rs2E = instrE[24:20], rdE = instrE[11:7];

    reg validM, regWriteM, memWriteM, redirectM;
    reg [31:0] pcM, instrM, nextPcM, aluM, storeM, directM;
    reg [1:0] resultSrcM;
    wire [4:0] rdM = instrM[11:7];
    wire [31:0] resultM = resultSrcM == 2'b00 ? aluM : directM;

    reg validW, regWriteW, memWriteW, redirectW;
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
    wire [31:0] aluE;
    wire zeroE;
    alu_top alu(
        .A(srcA), .B(srcB), .funct3(instrE[14:12]), .funct7_5(instrE[30]),
        .ALUControl(aluControlE), .Result(aluE), .Zero(zeroE)
    );
    wire [31:0] pcPlus4E = pcE + 32'd4;
    wire [31:0] relativeE = pcE + immediateE;
    wire jalrE = instrE[6:0] == 7'h67;
    wire redirect = validE && (jumpE || (branchE && !zeroE));
    wire [31:0] targetE = jalrE ? (aluE & 32'hfffffffe) : relativeE;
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

    // A redirect discards F and D. Load-use holds F/D and inserts one bubble in E.
    // Older instructions always advance through M and W.
    always @(posedge clk) begin
        if (Reset) begin
            pcF <= 0;
            validD <= 0;
            validE <= 0;
            validM <= 0;
            validW <= 0;
        end else if (WE_mem) begin
            pcF <= pcF + 32'd4;
            validD <= 0;
            validE <= 0;
            validM <= 0;
            validW <= 0;
        end else begin
            if (redirect) begin
                pcF <= targetE;
                validD <= 0;
            end else if (!stall) begin
                pcF <= pcF + 32'd4;
                validD <= 1;
                pcD <= pcF;
                instrD <= instrF;
            end

            validE <= validD && !stall && !redirect;
            pcE <= pcD;
            instrE <= instrD;
            operand1E <= writeback && rs1D == rdW ? resultW : raw1D;
            operand2E <= writeback && rs2D == rdW ? resultW : raw2D;
            immediateE <= immediateD;
            regWriteE <= regWriteD;
            memWriteE <= memWriteD;
            branchE <= branchD;
            jumpE <= jumpD;
            aluSrcE <= aluSrcD;
            aluControlE <= aluControlD;
            resultSrcE <= resultSrcD;

            validM <= validE;
            pcM <= pcE;
            instrM <= instrE;
            nextPcM <= nextPcE;
            redirectM <= redirect;
            aluM <= aluE;
            storeM <= srcBreg;
            directM <= directE;
            regWriteM <= regWriteE;
            memWriteM <= memWriteE;
            resultSrcM <= resultSrcE;

            validW <= validM;
            pcW <= pcM;
            instrW <= instrM;
            nextPcW <= nextPcM;
            redirectW <= redirectM;
            addressW <= aluM;
            memWriteW <= memWriteM;
            regWriteW <= regWriteM;
            resultW <= resultSrcM == 2'b01 ? loadDataM : resultM;
        end
    end
endmodule
