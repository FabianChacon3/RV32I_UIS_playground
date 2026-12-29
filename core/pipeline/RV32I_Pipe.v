`timescale 1ns / 1ps

module RV32I_Pipe_IRQ #(parameter MEM_ADDR_BITS = 16, parameter SYNC_MEM = 0, parameter EARLY_BRANCH = 0,
    parameter BRANCH_FAST = 2, parameter FAST_IMEM = 1, parameter FAST_DMEM = 1)(
    input clk, WE_mem,
    input [31:0] WD_mem,
    input Reset,
    input [3:0] INPUTSP1,
    input irqSoftware, irqTimer, irqExternal,
    output reg [6:0] READINGP1
);
    localparam [32:0] MEMORY_BYTES = 33'd1 << MEM_ADDR_BITS;
    // Internal trap codes retain synchronous causes, reserve 12-14 for IRQs,
    // and use 8 for an empty entry. The core only supports M-mode ECALL.
    localparam [3:0] NO_TRAP = 4'd8;
    reg [31:0] pcF, pcD, instrD;
    reg validD, fetchFaultD;
    wire [31:0] instrF, fetchAddress;
    wire active = !Reset && !WE_mem;
    Instruction_memory #(.N(MEM_ADDR_BITS), .SYNC_READ(SYNC_MEM), .LOADER_COLLISION(FAST_IMEM)) imem(
        .clk(clk), .WE(WE_mem), .A(pcF), .WD(WD_mem), .RD(instrF), .RA(SYNC_MEM ? fetchAddress : 32'b0),
        .LOADER_HIT(Reset && pcF == 0)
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

    reg earlyE;
    reg validE, regWriteE, memWriteE, branchE, jumpE, aluSrcE;
    reg decodeTrapE, fetchFaultE, csrAccessE, mretE;
    reg [3:0] decodeCauseE;
    reg [31:0] pcE, instrE, operand1E, operand2E, immediateE;
    reg [1:0] resultSrcE;
    reg [2:0] aluControlE;
    wire [4:0] rs1E = instrE[19:15], rs2E = instrE[24:20], rdE = instrE[11:7];

    reg validM, regWriteM, memWriteM, redirectM;
    reg csrWriteM;
    reg [3:0] trapCodeM;
    wire trapM = trapCodeM != NO_TRAP;
    reg [31:0] trapValueM, csrDataM;
    reg [11:0] csrAddrM;
    reg [31:0] pcM, instrM, nextPcM, aluM, storeM, directM;
    reg [1:0] resultSrcM;
    wire [4:0] rdM = instrM[11:7];
    wire [31:0] resultM = resultSrcM == 2'b00 ? aluM : directM;

    reg validW, regWriteW, memWriteW, redirectW;
    reg csrWriteW;
    reg [3:0] trapCodeW;
    wire trapW = trapCodeW != NO_TRAP;
    wire interruptW = &trapCodeW[3:2];
    wire [3:0] trapCauseW = interruptW ? {trapCodeW[1:0], 2'b11} : trapCodeW;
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
    wire [2:0] pendingInterrupts = {irqExternal, irqTimer, irqSoftware};
    wire [2:0] enabledInterruptsE;
    wire globalInterruptE, irqRequestE;
    wire [1:0] irqCauseHighE;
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
        .trapW(active && trapW), .interruptW(interruptW), .causeW(trapCauseW),
        .pcW(pcW), .valueW(trapValueW), .pendingInterrupts(pendingInterrupts),
        .implementedD(csrImplementedD), .readE(csrReadE), .vectorE(trapVectorE), .returnPcE(returnPcE),
        .globalInterruptE(globalInterruptE), .enabledInterruptsE(enabledInterruptsE)
    );
    Machine_Interrupts interrupts(
        .globalEnable(globalInterruptE), .enabled(enabledInterruptsE), .pending(pendingInterrupts),
        .request(irqRequestE), .causeHigh(irqCauseHighE)
    );
    wire [31:0] aluE;
    wire zeroE, compareE;
    wire [31:0] sumE;
    alu_top alu(
        .A(srcA), .B(srcB), .funct3(instrE[14:12]), .funct7_5(instrE[30]),
        .ALUControl(aluControlE), .Result(aluE), .Zero(zeroE), .Compare(compareE), .AddressSum(sumE)
    );
    wire [31:0] pcPlus4E = pcE + 32'd4;
    wire [31:0] relativeE = pcE + immediateE;
    wire jalrE = instrE[6:0] == 7'h67;
    function branch_condition;
        input [31:0] a, b;
        input [2:0] funct3;
        begin
            case (funct3)
                3'b000: branch_condition = a == b;
                3'b001: branch_condition = a != b;
                3'b100: branch_condition = $signed(a) < $signed(b);
                3'b101: branch_condition = $signed(a) >= $signed(b);
                3'b110: branch_condition = a < b;
                3'b111: branch_condition = a >= b;
                default: branch_condition = 0;
            endcase
        end
    endfunction
    wire branchTakenE = BRANCH_FAST == 2 ? branch_condition(srcA, srcBreg, funct3E) :
                        BRANCH_FAST == 1 ? compareE : !zeroE;
    wire transferE = jumpE || (branchE && branchTakenE) || mretE;
    wire [31:0] targetE = mretE ? returnPcE : jalrE ? (aluE & 32'hfffffffe) : relativeE;
    wire faultM;
    wire exceptionE = fetchFaultE || decodeTrapE || (transferE && targetE[1:0] != 0);
    // Interrupt a valid instruction before it executes, unless an exception takes priority.
    wire trapE = active && validE && !faultM && (exceptionE || irqRequestE);
    wire interruptE = trapE && !exceptionE;
    wire [3:0] exceptionCauseE = fetchFaultE ? 4'd1 : decodeTrapE ? decodeCauseE : 4'd0;
    wire [3:0] trapCodeE = !trapE ? NO_TRAP : interruptE ? {2'b11, irqCauseHighE} : exceptionCauseE;
    wire [31:0] trapValueE = interruptE ? 32'b0 : fetchFaultE ? pcE : !decodeTrapE ? targetE :
                             decodeCauseE == 4'd2 ? instrE : decodeCauseE == 4'd3 ? pcE : 32'b0;
    wire takenE = validE && transferE && !trapE && !faultM;
    wire redirect = takenE && !(EARLY_BRANCH && earlyE);
    wire [31:0] nextPcE = takenE ? targetE : pcPlus4E;

    // Only resolve branches whose operands are already available in decode.
    wire busy1D = rs1D != 0 && ((validE && regWriteE && rdE == rs1D) ||
                                (validM && regWriteM && rdM == rs1D));
    wire busy2D = rs2D != 0 && ((validE && regWriteE && rdE == rs2D) ||
                                (validM && regWriteM && rdM == rs2D));
    wire [31:0] value1D = writeback && rs1D == rdW ? resultW : raw1D;
    wire [31:0] value2D = writeback && rs2D == rdW ? resultW : raw2D;
    wire conditionD = branch_condition(value1D, value2D, instrD[14:12]);
    wire [31:0] earlyTargetD = pcD + immediateD;
    wire earlyRedirectD = EARLY_BRANCH && active && validD && !stall &&
                          !redirect && !trapE && !faultM && !decodeTrapD && !fetchFaultD &&
                          earlyTargetD[1:0] == 0 &&
                          (opD == 7'h6f || (branchD && !busy1D && !busy2D && conditionD));
    wire [31:0] directE = resultSrcE == 2'b10 ? pcPlus4E :
                          instrE[6:0] == 7'h17 ? relativeE : immediateE;

    // Validate the entire footprint before exposing a read result or a store.
    wire ioM = aluM[31:10] == 22'd1;
    wire [1:0] lastOffsetM = instrM[13:12] == 0 ? 2'd0 : instrM[13:12] == 1 ? 2'd1 : 2'd3;
    wire [32:0] lastByteM = {1'b0, aluM} + {31'b0, lastOffsetM};
    wire startInRamM = {1'b0, aluM} < MEMORY_BYTES;
    wire endInIoM = lastByteM >= 33'h400 && lastByteM < 33'h800;
    wire validSpanM = ioM ? endInIoM : !endInIoM && lastByteM < MEMORY_BYTES;
    assign faultM = active && validM && (memWriteM || resultSrcM == 2'b01) && !validSpanM;
    wire [31:0] faultAddressM = ioM ? 32'h800 : !startInRamM ? aluM :
                                endInIoM ? 32'h400 : MEMORY_BYTES[31:0];
    wire storeEnable = active && validM && memWriteM && !faultM;
    wire [31:0] ramDataM;
    wire [31:0] loadDataM = ioM ? {28'b0, INPUTSP1} : ramDataM;
    wire [31:0] dataReadAddressE = FAST_DMEM ? sumE : aluE;
    Data_memory #(.N(MEM_ADDR_BITS), .SYNC_READ(SYNC_MEM)) dmem(
        .clk(clk), .WE(storeEnable && !ioM), .A(aluM), .WD(storeM),
        .RD(ramDataM), .funct3(instrM[14:12]), .RA(SYNC_MEM ? dataReadAddressE : 32'b0), .RFUNCT3(SYNC_MEM ? instrE[14:12] : 3'b0)
    );
    always @(posedge clk)
        if (storeEnable && ioM) READINGP1 <= storeM[6:0];

    // A synchronous IMEM samples the next fetch address at the same edge
    // that updates pcF. Stall, redirect and trap priority match the PC update.
    assign fetchAddress = Reset ? 32'b0 : WE_mem ? pcF + 32'd4 :
                               faultM || trapE ? trapVectorE : redirect ? targetE :
                               earlyRedirectD ? earlyTargetD : stall ? pcF : pcF + 32'd4;

    // M is older than E. A fault there cancels E and sends only M's trap metadata to W.
    always @(posedge clk) begin
        if (Reset) begin
            pcF <= 0;
            validD <= 0;
            validE <= 0;
            earlyE <= 0;
            validM <= 0;
            validW <= 0;
            trapCodeM <= NO_TRAP;
            trapCodeW <= NO_TRAP;
        end else if (WE_mem) begin
            pcF <= pcF + 32'd4;
            validD <= 0;
            validE <= 0;
            earlyE <= 0;
            validM <= 0;
            validW <= 0;
            trapCodeM <= NO_TRAP;
            trapCodeW <= NO_TRAP;
        end else begin
            if (faultM || trapE) begin
                pcF <= trapVectorE;
                validD <= 0;
            end else if (redirect) begin
                pcF <= targetE;
                validD <= 0;
            end else if (earlyRedirectD) begin
                pcF <= earlyTargetD;
                validD <= 0;
            end else if (!stall) begin
                pcF <= pcF + 32'd4;
                validD <= 1;
                pcD <= pcF;
                instrD <= instrF;
                fetchFaultD <= {1'b0, pcF} >= MEMORY_BYTES;
            end

            validE <= validD && !stall && !redirect && !trapE && !faultM;
            earlyE <= earlyRedirectD;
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
            fetchFaultE <= fetchFaultD;
            csrAccessE <= csrAccessD;
            mretE <= mretD;

            validM <= validE && !trapE && !faultM;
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
            trapCodeM <= trapCodeE;
            trapValueM <= trapValueE;
            csrWriteM <= csrWriteE;
            csrAddrM <= csrAddrE;
            csrDataM <= csrDataE;

            validW <= validM && !faultM;
            pcW <= pcM;
            instrW <= instrM;
            nextPcW <= nextPcM;
            redirectW <= redirectM;
            addressW <= aluM;
            memWriteW <= memWriteM;
            regWriteW <= regWriteM;
            resultW <= resultSrcM == 2'b01 ? loadDataM : resultM;
            trapCodeW <= faultM ? (memWriteM ? 4'd7 : 4'd5) : trapCodeM;
            trapValueW <= faultM ? faultAddressM : trapValueM;
            csrWriteW <= csrWriteM;
            csrAddrW <= csrAddrM;
            csrDataW <= csrDataM;
        end
    end
endmodule

// Preserve the original pinout for systems that do not connect interrupt sources.
module RV32I_Pipe #(parameter MEM_ADDR_BITS = 16, parameter SYNC_MEM = 0, parameter EARLY_BRANCH = 0,
    parameter BRANCH_FAST = 2, parameter FAST_IMEM = 1, parameter FAST_DMEM = 1)(
    input clk, WE_mem,
    input [31:0] WD_mem,
    input Reset,
    input [3:0] INPUTSP1,
    output [6:0] READINGP1
);
    RV32I_Pipe_IRQ #(.MEM_ADDR_BITS(MEM_ADDR_BITS), .SYNC_MEM(SYNC_MEM), .EARLY_BRANCH(EARLY_BRANCH),
        .BRANCH_FAST(BRANCH_FAST), .FAST_IMEM(FAST_IMEM), .FAST_DMEM(FAST_DMEM)) core(
        .clk(clk), .WE_mem(WE_mem), .WD_mem(WD_mem), .Reset(Reset), .INPUTSP1(INPUTSP1),
        .irqSoftware(1'b0), .irqTimer(1'b0), .irqExternal(1'b0), .READINGP1(READINGP1)
    );
endmodule
