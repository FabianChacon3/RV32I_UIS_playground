`timescale 1ns / 1ps
module tb_carga;
    reg clk = 0, reset = 1, loading = 1, we = 0;
    reg [31:0] wd = 0;
    wire [31:0] result_core, result_loader;
    RV32I #(.MEM_ADDR_BITS(12)) core(clk, we, wd, reset, result_core);
    RV32_loader #(.MEM_ADDR_BITS(12)) loader(clk, we, wd, reset, loading, result_loader);
    reg [31:0] probe_address = 0;
    wire [31:0] probe_instruction;
    Instruction_memory #(.N(12)) probe(clk, 1'b0, probe_address, 32'b0, probe_instruction, 32'b0, 1'b0);
    always #5 clk = ~clk;
    integer checks = 0;
    integer i;
    reg [31:0] program_words [0:4];

    task check(input [8*80-1:0] name_text, input [31:0] actual, input [31:0] expected);
        begin
            checks = checks + 1;
            if (actual !== expected)
                $fatal(1, "LOAD_FAIL %0s actual=%h expected=%h", name_text, actual, expected);
        end
    endtask

    initial begin
        #1;
        check("IMEM_direccion_valida", probe_instruction, 32'h00500093);
        probe_address = 32'h1000; #1;
        check("IMEM_fuera_de_rango_sin_alias", {31'b0, $isunknown(probe_instruction)}, 1);
        probe_address = 2; #1;
        check("IMEM_direccion_desalineada", {31'b0, $isunknown(probe_instruction)}, 1);
        program_words[0] = 32'h00500093; // addi x1,x0,5
        program_words[1] = 32'h00108113; // addi x2,x1,1
        program_words[2] = 32'h04202023; // sw x2,64(x0)
        program_words[3] = 32'h04002183; // lw x3,64(x0)
        program_words[4] = 32'h0000006f; // jal x0,0
        repeat (2) @(negedge clk);
        reset = 0; we = 1;
        for (i = 0; i < 5; i = i + 1) begin
            wd = program_words[i];
            @(posedge clk); #1;
            check("RV32I_carga_no_ejecuta", core.RegFile.r[1], 0);
            check("loader_carga_no_ejecuta", loader.RegFile.r[1], 0);
            @(negedge clk);
        end
        we = 0; reset = 1;
        repeat (2) @(negedge clk);
        loading = 0; reset = 0;
        repeat (8) @(negedge clk);
        check("RV32I_x1", core.RegFile.r[1], 5);
        check("RV32I_x2", core.RegFile.r[2], 6);
        check("RV32I_x3", core.RegFile.r[3], 6);
        check("loader_x1", loader.RegFile.r[1], 5);
        check("loader_x2", loader.RegFile.r[2], 6);
        check("loader_x3", loader.RegFile.r[3], 6);
        check("RV32I_SW", core.DataMem.read_word(16), 6);
        check("loader_SW", loader.DataMem.read_word(16), 6);
        check("RV32I_bucle_PC", core.PC, 16);
        check("loader_bucle_PC", loader.PC, 16);
        reset = 1; loading = 1;
        repeat (2) @(negedge clk);
        // Modificar la primera instruccion por el puerto de carga, con Reset activo.
        we = 1; wd = 32'h04002023; // sw x0,64(x0)
        @(negedge clk); we = 0; loading = 0;
        repeat (3) @(negedge clk);
        check("RV32I_Reset_no_escribe_DMEM", core.DataMem.read_word(16), 6);
        check("loader_Reset_no_escribe_DMEM", loader.DataMem.read_word(16), 6);
        reset = 0;
        @(negedge clk);
        check("RV32I_SW_tras_Reset", core.DataMem.read_word(16), 0);
        check("loader_SW_tras_Reset", loader.DataMem.read_word(16), 0);
        $display("LOAD_PASS checks=%0d", checks);
        $finish;
    end
    initial begin #10000; $fatal(1, "LOAD_TIMEOUT"); end
endmodule
