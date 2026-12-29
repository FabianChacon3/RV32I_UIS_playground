module pipeline_formal #(parameter SYNC_MEM = 0, parameter EARLY_BRANCH = 0, parameter BRANCH_FAST = 0,
    parameter FAST_IMEM = 0, parameter FAST_DMEM = 0)(
    input clk, Reset, WE_mem,
    input [31:0] WD_mem,
    input [3:0] INPUTSP1,
    input irqSoftware, irqTimer, irqExternal
);
    wire [6:0] READINGP1;
    RV32I_Pipe_IRQ #(.SYNC_MEM(SYNC_MEM), .EARLY_BRANCH(EARLY_BRANCH),
        .BRANCH_FAST(BRANCH_FAST), .FAST_IMEM(FAST_IMEM), .FAST_DMEM(FAST_DMEM)) dut(.*);
endmodule
