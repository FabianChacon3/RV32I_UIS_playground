`timescale 1ns / 1ps
// Reproducer for the original files in docs/historico/pipeline.
module tb_baseline;
    reg clk = 0, reset = 1;
    wire [6:0] output_pins;
    RV32I_Pipe dut(clk, 1'b0, 32'b0, reset, 4'b0, output_pins);
    always #5 clk = ~clk;

    task load_word(input integer index, input [31:0] word);
        begin
            dut.fetch_stage_inst.ins_mem.my_ram0.my_mem[index] = word[7:0];
            dut.fetch_stage_inst.ins_mem.my_ram1.my_mem[index] = word[15:8];
            dut.fetch_stage_inst.ins_mem.my_ram2.my_mem[index] = word[23:16];
            dut.fetch_stage_inst.ins_mem.my_ram3.my_mem[index] = word[31:24];
        end
    endtask

    integer i;
    initial begin
        #1;
        for (i = 0; i < 256; i = i + 1) load_word(i, 32'h00000013);
        load_word(0, 32'h000010b7); // lui x1,1
        load_word(1, 32'h00108113); // addi x2,x1,1
        load_word(2, 32'h00000463); // beq x0,x0,+8
        load_word(3, 32'h00900193); // addi x3,x0,9 (wrong path)
        load_word(4, 32'h0000006f); // jal x0,0
        repeat (6) @(negedge clk);
        reset = 0;
        repeat (18) @(negedge clk);
        $display("BASELINE x2=%h expected=00001001 x3=%h expected=00000000",
                 dut.idecoder_inst.RegFile.r[2], dut.idecoder_inst.RegFile.r[3]);
        if (dut.idecoder_inst.RegFile.r[2] === 32'h1001 &&
            dut.idecoder_inst.RegFile.r[3] === 32'h0) $fatal(1, "BASELINE_FAILURE_NOT_REPRODUCED");
        $display("BASELINE_FAILURE_REPRODUCED");
        $finish;
    end
    initial begin #1000; $fatal(1, "BASELINE_TIMEOUT"); end
endmodule
