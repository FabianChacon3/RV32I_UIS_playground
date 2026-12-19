`timescale 1ns / 1ps

module tb_pipeline;
    localparam WORDS = 16384;
    reg clk = 0, reset = 1, loading = 0;
    reg [31:0] word_in = 0;
    wire [6:0] pins;
    RV32I_Pipe dut(clk, loading, word_in, reset, 4'ha, pins);
    always #5 clk = ~clk;

    reg [31:0] image [0:WORDS-1];
    string name, filename;
    integer manifest, count, trace_file, test_index, i;
    integer cycles, retired, stalls, redirects, byte_index, mem_kind, mem_size, rd;
    reg done, store_now;
    reg [31:0] pc, instr, next_pc, mem_addr, mem_value, rd_value;
    reg [31:0] store_address, store_bytesM, store_bytesW;
    integer store_size;

    task load_port(input [31:0] value);
        begin
            word_in = value;
            @(negedge clk);
            if (dut.validD || dut.validE || dut.validM || dut.validW)
                $fatal(1, "Loading admitted an instruction into the pipeline");
        end
    endtask

    initial begin
        // Load through the public port and confirm legacy I/O at 0x400.
        repeat (2) @(negedge clk);
        reset = 0; loading = 1;
        load_port(32'h40000093); // addi x1,x0,1024
        load_port(32'h0000a103); // lw x2,0(x1) -> input pins
        load_port(32'h00110113); // addi x2,x2,1
        load_port(32'h0020a023); // sw x2,0(x1) -> output pins
        load_port(32'h0000006f); // jal x0,0
        loading = 0; reset = 1;
        repeat (2) @(negedge clk);
        reset = 0;
        repeat (16) @(negedge clk);
        if (pins !== 7'd11 || dut.regs.r[2] !== 32'd11)
            $fatal(1, "Pipeline public port or peripheral failed");
        $display("PIPE_IO_PASS");

        manifest = $fopen("tests.txt", "r");
        if (!manifest) $fatal(1, "Missing manifest");
        if ($fscanf(manifest, "%d", count) != 1 || count <= 0)
            $fatal(1, "Invalid manifest");
        for (test_index = 0; test_index < count; test_index = test_index + 1) begin
            if ($fscanf(manifest, "%s", name) != 1) $fatal(1, "Missing test name");
            reset = 1;
            repeat (2) @(negedge clk);
            filename = {"../", name, ".mem"};
            $readmemh(filename, image);
            for (i = 0; i < WORDS; i = i + 1) begin
                dut.imem.my_ram0.my_mem[i] = image[i][7:0];
                dut.imem.my_ram1.my_mem[i] = image[i][15:8];
                dut.imem.my_ram2.my_mem[i] = image[i][23:16];
                dut.imem.my_ram3.my_mem[i] = image[i][31:24];
                dut.dmem.my_mem[i] = image[i];
            end
            for (i = 0; i < 32; i = i + 1) dut.regs.r[i] = 0;
            trace_file = $fopen({name, ".csv"}, "w");
            if (!trace_file) $fatal(1, "Could not open trace");
            $fdisplay(trace_file, "pc,insn,next_pc,rd,rd_value,mem_kind,mem_addr,mem_size,mem_value");
            done = 0; cycles = 0; retired = 0; stalls = 0; redirects = 0;
            store_bytesW = 0;
            reset = 0;
            while (!done && cycles < 20000) begin
                @(posedge clk);
                cycles = cycles + 1;
                if (dut.stall) stalls = stalls + 1;
                store_now = dut.storeEnable;
                store_address = dut.aluM;
                store_size = 1 << dut.instrM[13:12];
                if (store_now && (dut.ioM || $isunknown(store_address) || store_address >= 65536 - store_size + 1))
                    $fatal(1, "Unexpected store in %s at %h", name, store_address);
                if (dut.validW) begin
                    pc = dut.pcW; instr = dut.instrW; next_pc = dut.nextPcW;
                    rd = dut.writeback ? dut.rdW : 0;
                    mem_kind = dut.memWriteW ? 2 : ((instr[6:0] == 7'h03) ? 1 : 0);
                    mem_size = mem_kind ? (1 << instr[13:12]) : 0;
                    mem_addr = mem_kind ? dut.addressW : 0;
                    mem_value = mem_kind == 2 ? store_bytesW : 0;
                    if (dut.redirectW) redirects = redirects + 1;
                    retired = retired + 1;
                    #1;
                    rd_value = rd ? dut.regs.r[rd] : 0;
                    if ($isunknown({pc, instr, next_pc, rd_value, mem_addr, mem_value}))
                        $fatal(1, "Unknown retirement field in %s at PC=%h instr=%h", name, pc, instr);
                    $fdisplay(trace_file, "%08h,%08h,%08h,%0d,%08h,%0d,%08h,%0d,%08h",
                              pc, instr, next_pc, rd, rd_value, mem_kind, mem_addr, mem_size, mem_value);
                    if (mem_kind == 2 && mem_addr == 32'hf000) begin
                        if (mem_value !== 1 || mem_size != 4)
                            $fatal(1, "TEST_FAIL %s tohost=%h", name, mem_value);
                        done = 1;
                    end
                end else #1;
                store_bytesM = 0;
                if (store_now)
                    for (byte_index = 0; byte_index < store_size; byte_index = byte_index + 1)
                        store_bytesM[8*byte_index +: 8] =
                            dut.dmem.my_mem[(store_address + byte_index) >> 2][8*((store_address + byte_index) % 4) +: 8];
                store_bytesW = store_bytesM;
            end
            $fclose(trace_file);
            if (!done) $fatal(1, "TEST_TIMEOUT %s pcF=%h retired=%0d", name, dut.pcF, retired);
            if (cycles != retired + 4 + stalls + 2*redirects)
                $fatal(1, "Cycle accounting failed for %s", name);
            if (name == "hazards" && (stalls != 2 || redirects != 3))
                $fatal(1, "Directed hazard counts: stalls=%0d redirects=%0d", stalls, redirects);
            $display("PIPE_PASS %s cycles=%0d retired=%0d stalls=%0d redirects=%0d",
                     name, cycles, retired, stalls, redirects);
            @(negedge clk);
        end
        $fclose(manifest);
        $display("PIPE_SUITE_PASS programs=%0d", count);
        $finish;
    end
    initial begin #10000000; $fatal(1, "PIPE_SUITE_TIMEOUT"); end
endmodule
