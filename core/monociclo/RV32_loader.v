module RV32_loader #(parameter MEM_ADDR_BITS = 16, parameter SYNC_IMEM = 0, parameter SYNC_DMEM = 0)(
    input clk,
    input WE_mem,
    input [31:0] WD_mem,
    input Reset,
    input Write,
    output reg [31:0] RESULT
    );
    
    reg [31:0] PC;
    wire [31:0] instructionReadAddress;
    reg loadPending;
    wire loadWait;
    wire [31:0] instrR;
    wire [31:0] instr;
    
    Instruction_memory #(.N(MEM_ADDR_BITS), .SYNC_READ(SYNC_IMEM)) ins_mem(
        .clk(clk),
        .WE(WE_mem),
        .A(PC),
        .WD(WD_mem),
        .RD(instrR), .RA(SYNC_IMEM ? instructionReadAddress : 32'b0)
    );
    
    assign instr = Write ? 1'b0 : instrR;
    
    wire [6:0] op;
    wire [2:0] funct3;
    wire funct7_5;
    wire Zero;
    
    assign op = instr[6:0];
    assign funct3 = instr[14:12];
    assign funct7_5 = instr[30];
    // Optional FPGA configuration: a synchronous data load takes two cycles.
    assign loadWait = SYNC_DMEM && (!Reset && !WE_mem && !Write) && op == 7'h03 && !loadPending;
    always @(posedge clk) begin
        if (!(!Reset && !WE_mem && !Write)) loadPending <= 0;
        else loadPending <= loadWait;
    end
    
    wire RegWrite;
    wire [1:0] ImmSrc;
    wire ALUSrc;
    wire MemWrite;
    wire [1:0] ResultSrc;
    wire PCSrc;      
    wire [2:0] ALUControl;
    
    Control_Unit CU(
        .op(op),
        .funct3(funct3),
        .funct7(funct7_5),
        .Zero(Zero),
        .RegWrite(RegWrite),
        .ImmSrc(ImmSrc),
        .ALUSrc(ALUSrc),
        .MemWrite(MemWrite),
        .ResultSrc(ResultSrc),
        .PCSrc(PCSrc),
        .ALUControl(ALUControl)
    );
    
    wire [31:0] WD3_reg;
    wire [31:0] RD1_reg, RD2_reg;
    
    regfile RegFile(
        .clk(clk),
        .WE(RegWrite && !Reset && !WE_mem && !Write && !loadWait),
        .A1(instr[19:15]),
        .A2(instr[24:20]),
        .A3(instr[11:7]),
        .WD3(WD3_reg),
        .RD1(RD1_reg),
        .RD2(RD2_reg)
    );
    
    wire [31:0] Immextend;
    
    ImmExt immext(
        .instr(instr[31:7]),
        .instr_4(instr[4]),
        .ImmSrc(ImmSrc),
        .imm_ext(Immextend)
    );
    
    wire [31:0] SrcA;
    wire [31:0] SrcB;
    assign SrcA = RD1_reg;
    
    mux2_1 muxSrcALU(
        .a(RD2_reg),
        .b(Immextend),
        .sel(ALUSrc),
        .y(SrcB)
    );
    
    wire [31:0] ALUResult;
    
    alu_top ALU (
        .A(SrcA),
        .B(SrcB),
        .funct3(funct3),
        .funct7_5(funct7_5),
        .ALUControl(ALUControl),
        .Result(ALUResult),
        .Zero(Zero)
    );
    
    wire [31:0] ReadData;
    
    Data_memory #(.N(MEM_ADDR_BITS), .SYNC_READ(SYNC_DMEM)) DataMem(
        .clk(clk),           
        .WE(MemWrite && !Reset && !WE_mem && !Write),            
        .A(ALUResult),  
        .WD(RD2_reg), 
        .RD(ReadData),
        .funct3(funct3), .RA(SYNC_DMEM ? ALUResult : 32'b0), .RFUNCT3(SYNC_DMEM ? funct3 : 3'b0)
    );
    
    //Contador del programa
    wire [31:0] PCPlus4;
    assign PCPlus4 = PC + 32'd4;
    
    wire PCSrcR;
    assign PCSrcR = Write ? 1'b0 : PCSrc;
    wire [31:0] PCNext, PCTarget;
    assign PCNext = PCSrcR ? PCTarget : PCPlus4;
    assign instructionReadAddress = Reset ? 32'b0 : (Write || WE_mem) ? PCPlus4 : loadWait ? PC : PCNext;
    
    //Registro contador
    always @(posedge clk or posedge Reset) begin
        if (Reset)
            PC <= 0;
        else
            PC <= (Write || WE_mem) ? PCPlus4 : loadWait ? PC : PCNext;
    end
    
    // Branch/JAL son relativos al PC; JALR usa rs1 y limpia el bit 0.
    wire [31:0] PCTarget_full;
    assign PCTarget_full = Immextend + ((op == 7'b1100111) ? RD1_reg : PC);
    assign PCTarget = (op == 7'b1100111) ? (PCTarget_full & 32'hfffffffe) : PCTarget_full;

    always @(*) begin
        case (ResultSrc)
            2'b00: RESULT = ALUResult;
            2'b01: RESULT = ReadData;
            2'b10: RESULT = PCPlus4;
            2'b11: RESULT = (op == 7'b0010111) ? PC + Immextend : Immextend;
            default: RESULT = 32'b0;
        endcase
    end
    
    assign WD3_reg = RESULT;
    
endmodule
