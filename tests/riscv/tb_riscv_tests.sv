`timescale 1ns / 1ps
module tb_riscv_tests;
    localparam WORDS = 16384;
    reg clk = 0, reset = 1;
    wire [31:0] result_core, result_loader;
    RV32I core(clk, 1'b0, 32'b0, reset, result_core);
    RV32_loader loader(clk, 1'b0, 32'b0, reset, 1'b0, result_loader);
    always #5 clk = ~clk;

    integer manifest, count, scanned, index, i, cycles;
    integer passed = 0;
    reg [8*64-1:0] test_name;
    reg [31:0] image [0:WORDS-1];
    reg [8*256-1:0] filename;
    reg done_core, done_loader;
    reg [31:0] code_core, code_loader;

    initial begin
        manifest = $fopen("tests.txt", "r");
        if (!manifest) $fatal(1, "MANIFEST_MISSING");
        scanned = $fscanf(manifest, "%d", count);
        if (scanned != 1 || count <= 0) $fatal(1, "MANIFEST_INVALID");
        for (index = 0; index < count; index = index + 1) begin
            scanned = $fscanf(manifest, "%s", test_name);
            if (scanned != 1) $fatal(1, "TEST_NAME_MISSING index=%0d", index);
            @(negedge clk); reset = 1;
            repeat (2) @(negedge clk);
            for (i = 0; i < WORDS; i = i + 1) image[i] = 0;
            $sformat(filename, "../build/%0s.mem", test_name);
            $readmemh(filename, image);
            for (i = 0; i < WORDS; i = i + 1) begin
                core.ins_mem.my_ram0.my_mem[i] = image[i][7:0];
                core.ins_mem.my_ram1.my_mem[i] = image[i][15:8];
                core.ins_mem.my_ram2.my_mem[i] = image[i][23:16];
                core.ins_mem.my_ram3.my_mem[i] = image[i][31:24];
                loader.ins_mem.my_ram0.my_mem[i] = image[i][7:0];
                loader.ins_mem.my_ram1.my_mem[i] = image[i][15:8];
                loader.ins_mem.my_ram2.my_mem[i] = image[i][23:16];
                loader.ins_mem.my_ram3.my_mem[i] = image[i][31:24];
                core.DataMem.my_mem[i] = image[i];
                loader.DataMem.my_mem[i] = image[i];
            end
            // Registros iniciales indefinidos en TVM; usar cero da una corrida repetible.
            for (i = 0; i < 32; i = i + 1) begin
                core.RegFile.r[i] = 0;
                loader.RegFile.r[i] = 0;
            end
            done_core = 0; done_loader = 0;
            code_core = 0; code_loader = 0;
            reset = 0;
            for (cycles = 0; cycles < 20000 && !(done_core && done_loader); cycles = cycles + 1) begin
                @(posedge clk);
                if ($isunknown(core.PC) || core.PC >= 65536 || core.PC[1:0] != 0)
                    $fatal(1, "CORE_PC_INVALID test=%0s pc=%h", test_name, core.PC);
                if ($isunknown(loader.PC) || loader.PC >= 65536 || loader.PC[1:0] != 0)
                    $fatal(1, "LOADER_PC_INVALID test=%0s pc=%h", test_name, loader.PC);
                if (core.PC !== loader.PC || core.instr !== loader.instr || result_core !== result_loader)
                    $fatal(1, "TOPS_DIVERGE test=%0s pc_core=%h pc_loader=%h", test_name, core.PC, loader.PC);
                if (core.RegWrite && core.instr[11:7] != 0 && $isunknown(result_core))
                    $fatal(1, "UNKNOWN_WRITEBACK test=%0s pc=%h instr=%h", test_name, core.PC, core.instr);
                if (core.MemWrite && core.ALUResult == 32'hf000) begin
                    done_core = 1; code_core = core.RD2_reg;
                end
                if (loader.MemWrite && loader.ALUResult == 32'hf000) begin
                    done_loader = 1; code_loader = loader.RD2_reg;
                end
                #1;
            end
            if (!done_core || !done_loader)
                $fatal(1, "TEST_TIMEOUT test=%0s pc=%h testnum=%0d", test_name, core.PC, core.RegFile.r[3]);
            if (code_core !== 1 || code_loader !== 1)
                $fatal(1, "TEST_FAIL test=%0s core_code=%0d loader_code=%0d testnum=%0d", test_name, code_core, code_loader, core.RegFile.r[3]);
            passed = passed + 1;
            $display("TEST_PASS rv32ui-%0s core=PASS loader=PASS cycles=%0d", test_name, cycles);
        end
        $fclose(manifest);
        $display("SUITE_PASS tests=%0d executions=%0d", passed, passed*2);
        $finish;
    end
    initial begin #10000000; $fatal(1, "SUITE_TIMEOUT"); end
endmodule
