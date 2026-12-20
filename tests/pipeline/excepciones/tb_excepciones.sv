`timescale 1ns / 1ps

module tb_excepciones;
    localparam WORDS = 16384;
    localparam CYCLE_LIMIT = 72;
    reg clk = 0, reset = 1;
    wire [6:0] pins;
    RV32I_Pipe dut(clk, 1'b0, 32'b0, reset, 4'b0, pins);
    always #5 clk = ~clk;

    reg [31:0] image [0:WORDS-1];
    reg [31:0] fault_pc, handler_pc;
    reg [31:0] report_value, fault_target, first_unknown_pc;
    bit reached_e, reached_w, redirected, handler_seen, unknown_fetch, report_seen;
    integer manifest, count, cycle, trace_file;
    string scenario, filename;

    initial begin
        $timeformat(-9, 0, "", 1);
        manifest = $fopen("cases.txt", "r");
        if (manifest == 0) $fatal(1, "Missing exception manifest");
        if ($fscanf(manifest, "%d", count) != 1 || count <= 0)
            $fatal(1, "Invalid exception manifest");
        trace_file = $fopen("ciclos.csv", "w");
        if (trace_file == 0) $fatal(1, "Could not open cycle trace");
        $fdisplay(trace_file, "escenario,ciclo,ns,pcF,instrF,valD,pcD,valE,pcE,instrE,redirect,targetE,valM,pcM,store,dir_store,dato_store,valW,pcW,writeback,rdW,valorW");

        for (int test = 0; test < count; test++) begin
            if ($fscanf(manifest, "%s %h %h", scenario, fault_pc, handler_pc) != 3)
                $fatal(1, "Invalid exception scenario");
            reset = 1;
            repeat (2) @(negedge clk);
            filename = {"../", scenario, ".mem"};
            $readmemh(filename, image);
            for (int i = 0; i < WORDS; i++) begin
                dut.imem.my_ram0.my_mem[i] = image[i][7:0];
                dut.imem.my_ram1.my_mem[i] = image[i][15:8];
                dut.imem.my_ram2.my_mem[i] = image[i][23:16];
                dut.imem.my_ram3.my_mem[i] = image[i][31:24];
                dut.dmem.my_mem[i] = image[i];
            end
            for (int i = 1; i < 32; i++) dut.regs.r[i] = 0;
            reached_e = 0;
            reached_w = 0;
            redirected = 0;
            handler_seen = 0;
            unknown_fetch = 0;
            report_seen = 0;
            fault_target = 0;
            first_unknown_pc = 0;
            report_value = 0;
            cycle = 0;
            reset = 0;

            while (!report_seen && cycle < CYCLE_LIMIT) begin
                @(posedge clk);
                cycle++;
                $fdisplay(trace_file, "%s,%0d,%0t,%08h,%08h,%b,%08h,%b,%08h,%08h,%b,%08h,%b,%08h,%b,%08h,%08h,%b,%08h,%b,%0d,%08h",
                          scenario, cycle, $time, dut.pcF, dut.instrF, dut.validD, dut.pcD,
                          dut.validE, dut.pcE, dut.instrE, dut.redirect, dut.targetE, dut.validM,
                          dut.pcM, dut.storeEnable, dut.aluM, dut.storeM, dut.validW, dut.pcW,
                          dut.writeback, dut.rdW, dut.resultW);
                if (dut.validE && dut.pcE === fault_pc) begin
                    reached_e = 1;
                    if (dut.redirect === 1'b1) begin
                        redirected = 1;
                        fault_target = dut.targetE;
                    end
                end
                if (dut.validW && dut.pcW === fault_pc) reached_w = 1;
                if (dut.validE && dut.pcE === handler_pc) handler_seen = 1;
                if (!unknown_fetch && $isunknown(dut.instrF)) begin
                    unknown_fetch = 1;
                    first_unknown_pc = dut.pcF;
                end
                if (dut.storeEnable === 1'b1 && dut.aluM === 32'hf000) report_seen = 1;
                #1;
                if (report_seen) report_value = dut.dmem.my_mem[32'hf000 >> 2];
            end
            $display("OBS,%s,%0d,%0d,%0d,%0d,%08h,%0d,%0d,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h",
                     scenario, cycle, reached_e, reached_w, redirected, fault_target,
                     handler_seen, unknown_fetch, first_unknown_pc, report_value,
                     dut.dmem.my_mem[32'h8000 >> 2], dut.dmem.my_mem[32'h8004 >> 2],
                     dut.dmem.my_mem[32'h8008 >> 2], dut.dmem.my_mem[32'h800c >> 2],
                     dut.regs.r[10], dut.regs.r[11], dut.regs.r[12], dut.dmem.my_mem[32'h801c >> 2]);
            @(negedge clk);
        end
        $fclose(trace_file);
        $fclose(manifest);
        $display("EXCEPTION_SIM_COMPLETE cases=%0d", count);
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "Exception audit watchdog");
    end
endmodule
