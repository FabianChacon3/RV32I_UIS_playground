`timescale 1ns / 1ps
module tb_mono_bram;
    reg clk = 0, reset = 1, loading = 0;
    reg [31:0] data_in = 0;
    wire [31:0] result_core, result_loader;
    RV32I #(.MEM_ADDR_BITS(10), .SYNC_IMEM(1), .SYNC_DMEM(1)) core(
        clk, loading, data_in, reset, result_core);
    RV32_loader #(.MEM_ADDR_BITS(10), .SYNC_IMEM(1), .SYNC_DMEM(1)) loader(
        clk, loading, data_in, reset, loading, result_loader);
    always #5 clk = ~clk;
    integer checks = 0;

    task automatic check(input bit condition, input string description);
        if (!condition) $fatal(1, "BRAM_MONO_FAIL %s", description);
        checks++;
    endtask

    task automatic load(input [31:0] instruction);
        data_in = instruction;
        @(negedge clk);
    endtask

    task automatic restart;
        reset = 1;
        loading = 0;
        repeat (2) @(negedge clk);
        reset = 0;
        @(negedge clk); // ADDI has retired, LW is ready.
        check(core.PC == 4 && loader.PC == 4 && core.loadWait && loader.loadWait, "load request");
        @(negedge clk); // BRAM read, PC is held.
        check(core.PC == 4 && loader.PC == 4 && core.loadPending && loader.loadPending, "load wait");
        check(core.RegFile.r[2] == 0 && loader.RegFile.r[2] == 0, "write not yet committed");
    endtask

    initial begin
        repeat (2) @(negedge clk);
        reset = 0; loading = 1;
        load(32'h04000093); // addi x1,x0,64
        load(32'h0000a103); // lw x2,0(x1)
        load(32'h0020a223); // sw x2,4(x1)
        load(32'h0000006f); // jal x0,0
        core.DataMem.write_word(16,32'h12345678);
        loader.DataMem.write_word(16,32'h12345678);
        core.DataMem.write_word(17,0);
        loader.DataMem.write_word(17,0);

        restart();
        reset = 1;
        @(negedge clk);
        check(core.PC == 0 && loader.PC == 0 && !core.loadPending && !loader.loadPending, "reset cancels pending load");
        check(core.RegFile.r[2] == 0 && loader.RegFile.r[2] == 0, "reset suppresses write");

        restart();
        loading = 1; data_in = 32'h0000a103; // Preserve the instruction at PC 4.
        @(negedge clk);
        check(!core.loadPending && !loader.loadPending, "loader cancels pending load");
        check(core.RegFile.r[2] == 0 && loader.RegFile.r[2] == 0, "loader suppresses write");

        restart();
        @(negedge clk);
        check(core.PC == 8 && loader.PC == 8, "load retires on second cycle");
        check(core.RegFile.r[2] == 32'h12345678 && loader.RegFile.r[2] == 32'h12345678, "load result");
        @(negedge clk);
        check(core.DataMem.read_word(17) == 32'h12345678 && loader.DataMem.read_word(17) == 32'h12345678, "following store");
        $display("BRAM_MONO_PASS checks=%0d", checks);
        $finish;
    end
    initial begin #10000; $fatal(1, "BRAM_MONO_TIMEOUT"); end
endmodule
