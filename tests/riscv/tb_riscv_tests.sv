`timescale 1ns / 1ps
module tb_riscv_tests;
`ifdef OPT_SYNC_MEMORY
    localparam OPT_SYNC = 1;
`else
    localparam OPT_SYNC = 0;
`endif
`ifdef OPT_MONO_BRAM
    localparam OPT_DMEM = 1;
`else
    localparam OPT_DMEM = 0;
`endif

    localparam WORDS = 16384;
    reg clk = 0, reset = 1;
    wire [31:0] result_core, result_loader;
    RV32I #(.SYNC_IMEM(OPT_SYNC), .SYNC_DMEM(OPT_DMEM)) core(clk, 1'b0, 32'b0, reset, result_core);
    RV32_loader #(.SYNC_IMEM(OPT_SYNC), .SYNC_DMEM(OPT_DMEM)) loader(clk, 1'b0, 32'b0, reset, 1'b0, result_loader);
    always #5 clk = ~clk;

    integer manifest, count, scanned, index, i, cycles;
    integer passed = 0;
    reg [8*64-1:0] test_name;
    reg [31:0] image [0:WORDS-1];
    reg [8*256-1:0] filename;
    reg done_core, done_loader;
    reg [31:0] code_core, code_loader;

    integer trace_core, trace_loader, trace_cycles, byte_index;
    reg trace_enabled;
    reg [31:0] trace_pc [0:1], trace_insn [0:1], trace_address [0:1];
    reg [31:0] trace_value [0:1];
    integer trace_rd [0:1], trace_kind [0:1], trace_size [0:1];

    initial begin
        trace_enabled = $test$plusargs("TRACE");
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
                core.DataMem.write_word(i, image[i]);
                loader.DataMem.write_word(i, image[i]);
            end
            // Registros iniciales indefinidos en TVM; usar cero da una corrida repetible.
            for (i = 0; i < 32; i = i + 1) begin
                core.RegFile.r[i] = 0;
                loader.RegFile.r[i] = 0;
            end
            done_core = 0; done_loader = 0;
            code_core = 0; code_loader = 0;
            if (trace_enabled) begin
                $sformat(filename, "core_%0s.csv", test_name);
                trace_core = $fopen(filename, "w");
                $sformat(filename, "loader_%0s.csv", test_name);
                trace_loader = $fopen(filename, "w");
                $sformat(filename, "core_%0s_cycles.csv", test_name);
                trace_cycles = $fopen(filename, "w");
                if (!trace_core || !trace_loader || !trace_cycles) $fatal(1, "TRACE_OPEN_FAILED");
                $fdisplay(trace_cycles, "cycle");
                $fdisplay(trace_core, "pc,insn,next_pc,rd,rd_value,mem_kind,mem_addr,mem_size,mem_value");
                $fdisplay(trace_loader, "pc,insn,next_pc,rd,rd_value,mem_kind,mem_addr,mem_size,mem_value");
            end
            if (OPT_SYNC) @(negedge clk);
            reset = 0;
            for (cycles = 0; cycles < 20000 && !(done_core && done_loader); cycles = cycles + 1) begin
                @(posedge clk);
                if ($isunknown(core.PC) || core.PC >= 65536 || core.PC[1:0] != 0)
                    $fatal(1, "CORE_PC_INVALID test=%0s pc=%h", test_name, core.PC);
                if ($isunknown(loader.PC) || loader.PC >= 65536 || loader.PC[1:0] != 0)
                    $fatal(1, "LOADER_PC_INVALID test=%0s pc=%h", test_name, loader.PC);
                if (core.PC !== loader.PC || core.instr !== loader.instr || core.loadWait !== loader.loadWait)
                    $fatal(1, "TOPS_DIVERGE test=%0s pc_core=%h pc_loader=%h", test_name, core.PC, loader.PC);
                if (core.loadWait) begin
                    if (core.RegFile.WE || loader.RegFile.WE || core.DataMem.WE || loader.DataMem.WE)
                        $fatal(1, "LOAD_WAIT_SIDE_EFFECT");
                    trace_pc[0] = core.PC;
                    #1;
                    if (core.PC !== trace_pc[0] || loader.PC !== trace_pc[0] || !core.loadPending || !loader.loadPending)
                        $fatal(1, "LOAD_WAIT_STATE");
                    continue;
                end
                if (result_core !== result_loader) $fatal(1, "TOPS_RESULT_DIVERGE test=%0s", test_name);
                if (core.RegWrite && core.instr[11:7] != 0 && $isunknown(result_core))
                    $fatal(1, "UNKNOWN_WRITEBACK test=%0s pc=%h instr=%h", test_name, core.PC, core.instr);
                if (core.MemWrite && core.ALUResult == 32'hf000) begin
                    done_core = 1; code_core = core.RD2_reg;
                end
                if (loader.MemWrite && loader.ALUResult == 32'hf000) begin
                    done_loader = 1; code_loader = loader.RD2_reg;
                end
                if (trace_enabled) begin
                    $fdisplay(trace_cycles, "%0d", cycles+1);
                    trace_pc[0] = core.PC;
                    trace_insn[0] = core.instr;
                    trace_rd[0] = core.RegWrite ? core.instr[11:7] : 0;
                    trace_kind[0] = core.MemWrite ? 2 : ((core.op == 7'b0000011) ? 1 : 0);
                    trace_address[0] = trace_kind[0] ? core.ALUResult : 0;
                    trace_size[0] = trace_kind[0] ? (1 << core.funct3[1:0]) : 0;
                end
                if (trace_enabled) begin
                    trace_pc[1] = loader.PC;
                    trace_insn[1] = loader.instr;
                    trace_rd[1] = loader.RegWrite ? loader.instr[11:7] : 0;
                    trace_kind[1] = loader.MemWrite ? 2 : ((loader.op == 7'b0000011) ? 1 : 0);
                    trace_address[1] = trace_kind[1] ? loader.ALUResult : 0;
                    trace_size[1] = trace_kind[1] ? (1 << loader.funct3[1:0]) : 0;
                end
                #1;
                if (trace_enabled) begin
                    trace_value[0] = 0;
                    // Observar los bytes almacenados tras las asignaciones no bloqueantes.
                    if (trace_kind[0] == 2)
                        for (byte_index = 0; byte_index < trace_size[0]; byte_index = byte_index + 1)
                            trace_value[0][8*byte_index +: 8] = (core.DataMem.read_word((trace_address[0] + byte_index) >> 2) >> (8*((trace_address[0] + byte_index) % 4)));
                    $fdisplay(trace_core, "%08h,%08h,%08h,%0d,%08h,%0d,%08h,%0d,%08h",
                        trace_pc[0], trace_insn[0], core.PC, trace_rd[0],
                        trace_rd[0] ? core.RegFile.r[trace_rd[0]] : 32'b0,
                        trace_kind[0], trace_address[0], trace_size[0], trace_value[0]);
                end
                if (trace_enabled) begin
                    trace_value[1] = 0;
                    // Observar los bytes almacenados tras las asignaciones no bloqueantes.
                    if (trace_kind[1] == 2)
                        for (byte_index = 0; byte_index < trace_size[1]; byte_index = byte_index + 1)
                            trace_value[1][8*byte_index +: 8] = (loader.DataMem.read_word((trace_address[1] + byte_index) >> 2) >> (8*((trace_address[1] + byte_index) % 4)));
                    $fdisplay(trace_loader, "%08h,%08h,%08h,%0d,%08h,%0d,%08h,%0d,%08h",
                        trace_pc[1], trace_insn[1], loader.PC, trace_rd[1],
                        trace_rd[1] ? loader.RegFile.r[trace_rd[1]] : 32'b0,
                        trace_kind[1], trace_address[1], trace_size[1], trace_value[1]);
                end
            end
            if (trace_enabled) begin $fclose(trace_core); $fclose(trace_loader); $fclose(trace_cycles); end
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
