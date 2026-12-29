`timescale 1ns / 1ps
module tb_ibex_system;
    reg clk = 0, reset = 1, loading = 0;
    reg [31:0] word_in = 0;
    wire [6:0] pins;
    ibex_system dut(clk,loading,word_in,reset,4'b0,1'b0,1'b0,1'b0,pins);
    always #5 clk = ~clk;
    integer cycle;
    task automatic load(input [31:0] word_value);
        word_in = word_value;
        @(negedge clk);
    endtask
    initial begin
        repeat (2) @(negedge clk);
        reset = 0; loading = 1;
        repeat (32) load(32'h00000013);
        load(32'h40000093); // addi x1,x0,1024 (boot PC 0x80)
        load(32'h02a00113); // addi x2,x0,42
        load(32'h0020a023); // sw x2,0(x1)
        load(32'h0000006f); // jal x0,0
        loading = 0; reset = 1;
        repeat (3) @(negedge clk);
        reset = 0;
        for (cycle = 0; cycle < 200; cycle++) begin
            @(negedge clk);
            if (pins === 7'd42) begin
                $display("IBEX_SYSTEM_PASS cycles=%0d", cycle+1);
                $finish;
            end
        end
        $fatal(1, "IBEX_SYSTEM_TIMEOUT");
    end
endmodule
