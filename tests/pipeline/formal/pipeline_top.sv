module pipeline_formal(
    input clk, Reset, WE_mem,
    input [31:0] WD_mem,
    input [3:0] INPUTSP1,
    input irqSoftware, irqTimer, irqExternal
);
    wire [6:0] READINGP1;
    RV32I_Pipe_IRQ dut(.*);
endmodule
