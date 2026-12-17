`timescale 1ns / 1ps

module tb_RV32_run;

    reg clk;
    reg WE_mem;
    reg [31:0] WD_mem;
    reg Reset;
    reg Write;
    wire [31:0] RESULT;
    integer cycle;

    // Instancia del DUT
    RV32_loader dut (
        .clk(clk),
        .WE_mem(WE_mem),
        .WD_mem(WD_mem),
        .Reset(Reset),
        .Write(Write),
        .RESULT(RESULT)
    );

    // Reloj: periodo 10 ns
    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        $timeformat(-9,0," ns",7);
        // Inicializacion
        WE_mem = 0;
        WD_mem = 32'd0;
        Write = 0; // permitir lectura de instrucción

        // Reset por unos ciclos
        Reset = 1;
        #20;
        @(posedge clk);
        #1;
        Reset = 0;

        $display("%0t: START - observing DUT", $time);

        // Habilitar volcado de señales (VCD) para GTKWave u otros viewers
        $dumpfile("rv32_run.vcd");
        $dumpvars(0, dut);

        // Esperar unos ciclos para que $readmemh haga la carga
        #20;

        // Ejecutar 200 ciclos (ajusta según lo necesites)
        for (cycle = 0; cycle < 200; cycle = cycle + 1) begin
            @(posedge clk);
            // Mostrar PC interno (registro), instrucción interna y RESULT y señales clave
            $display("%0t: cycle=%0d PC=0x%03h instr=0x%08h RESULT=0x%08h RD1=0x%08h RD2=0x%08h ALU=0x%08h MEM_RD=0x%08h RegWrite=%b MemWrite=%b Zero=%b", 
                     $time, cycle, dut.PC, dut.instr, RESULT, dut.RD1_reg, dut.RD2_reg, dut.ALUResult, dut.ReadData, dut.RegWrite, dut.MemWrite, dut.Zero);
        end

        $display("%0t: FINISHED - stopping simulation", $time);
        $finish;
    end

endmodule
