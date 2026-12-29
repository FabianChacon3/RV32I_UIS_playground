`timescale 1ns / 1ps

module tb_imem_alias;
    reg clk = 0, we = 0;
    reg [31:0] address = 0, data = 0;
    wire [31:0] read_data;
    Instruction_memory memory(.clk(clk), .WE(we), .A(address), .WD(data), .RD(read_data));
    always #5 clk = ~clk;

    task write_word(input [31:0] addr, input [31:0] word);
        @(negedge clk);
        address = addr;
        data = word;
        we = 1;
        @(negedge clk);
        we = 0;
        address = 0;
        #1;
    endtask

    initial begin
        write_word(32'h0, 32'h11223344);
        if (read_data !== 32'h11223344) $fatal(1, "Valid initial write failed");
        write_word(32'h80000000, 32'h80);
        $display("IMEM_OBS,%08h", read_data);
        $finish;
    end

    initial begin
        #200;
        $fatal(1, "IMEM test watchdog");
    end
endmodule
