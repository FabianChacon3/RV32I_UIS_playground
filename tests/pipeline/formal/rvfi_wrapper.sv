module rvfi_wrapper(input clock, reset, `RVFI_OUTPUTS);
    wire [6:0] pins;
    (* anyseq *) reg [3:0] inputs;
    RV32I_Pipe_IRQ dut(
        .clk(clock), .Reset(reset), .WE_mem(1'b0), .WD_mem(32'b0),
        .INPUTSP1(inputs), .READINGP1(pins),
        .irqSoftware(1'b0), .irqTimer(1'b0), .irqExternal(1'b0),
        `RVFI_CONN
    );
endmodule

module uis_pma(input [31:0] address, input [1:0] log2len,
               output X, R, W);
    wire [32:0] last = {1'b0,address} + (33'd1 << log2len) - 1;
    wire io = address >= 'h400 && address < 'h800;
    wire ioLast = last >= 'h400 && last < 'h800;
    assign X = last < 'h10000;
    assign R = last < 'h10000 && io == ioLast;
    assign W = R;
endmodule
