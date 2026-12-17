`timescale 1ns / 1ps
module tb_RV32_loader;

    reg clk;
    reg Reset;
    reg Write;
    reg WE_mem;
    reg [31:0] WD_mem;
    wire [31:0] RESULT;

    // Instancia del procesador completo
    RV32_loader dut (
        .clk(clk),
        .WE_mem(WE_mem),
        .WD_mem(WD_mem),
        .Reset(Reset),
        .Write(Write),
        .RESULT(RESULT)
    );

    // Generación del reloj (10 ns)
    always #5 clk = ~clk;

    initial begin
        // ================================
        // Inicialización
        // ================================
        clk = 0;
        Reset = 1;
        Write = 1;
        WE_mem = 1;
        WD_mem = 32'h00500093;#10;
        Reset = 0;#5
        WD_mem = 32'h00500093;#10;
        WD_mem = 32'h00A00113;#10;
        WD_mem = 32'h002081B3;#10;
        WD_mem = 32'h00302023;#10;
        WD_mem = 32'h00002203;#10;
        WD_mem = 32'h00F00293;#10;
        WD_mem = 32'h00520663;#10;
        WD_mem = 32'h06F00313;#10;
        WD_mem = 32'h0040006F;#10;
        WD_mem = 32'h0DE00313;#10;
        WD_mem = 32'hFFDFF06F;#10;
        Write = 0;
        WE_mem = 0;#5;
        Reset = 1;#10;
        Reset = 0;
        #50;
        
    end

endmodule