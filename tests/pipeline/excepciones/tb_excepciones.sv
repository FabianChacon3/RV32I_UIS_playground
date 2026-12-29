`timescale 1ns / 1ps

module tb_excepciones;
`ifdef OPT_SYNC_MEMORY
    localparam OPT_SYNC = 1;
`else
    localparam OPT_SYNC = 0;
`endif

    localparam WORDS = 16384;
    localparam CYCLE_LIMIT = 72;
    reg clk = 0, reset = 1;
    wire [6:0] pins;
`ifdef OPT_EARLY_BRANCH
    localparam OPT_EARLY = 1;
`else
    localparam OPT_EARLY = 0;
`endif
`ifdef OPT_BRANCH_DIRECT
    localparam OPT_BRANCH = 2;
`elsif OPT_BRANCH_SHARED
    localparam OPT_BRANCH = 1;
`else
    localparam OPT_BRANCH = 0;
`endif
`ifdef OPT_FAST_IMEM
    localparam OPT_IMEM = 1;
`else
    localparam OPT_IMEM = 0;
`endif
`ifdef OPT_FAST_DMEM
    localparam OPT_DMEM = 1;
`else
    localparam OPT_DMEM = 0;
`endif
    RV32I_Pipe_IRQ #(.SYNC_MEM(OPT_SYNC), .EARLY_BRANCH(OPT_EARLY),
        .BRANCH_FAST(OPT_BRANCH), .FAST_IMEM(OPT_IMEM), .FAST_DMEM(OPT_DMEM)) dut(clk, 1'b0, 32'b0, reset, 4'b0, 1'b0, 1'b0, 1'b0, pins);
    always #5 clk = ~clk;

    reg [31:0] image [0:WORDS-1];
    reg [31:0] fault_pc, handler_pc;
    reg [31:0] report_value, fault_target, first_unknown_pc;
    reg [31:0] expected_vector;
    bit reached_e, reached_w, redirected, handler_seen, unknown_fetch, report_seen;
    bit trap_at_edge, older_m_valid;
    integer manifest, count, cycle, trace_file, traps_e, traps_w;
    string scenario, filename;

    initial begin
        $timeformat(-9, 0, "", 1);
        manifest = $fopen("cases.txt", "r");
        if (manifest == 0) $fatal(1, "Missing exception manifest");
        if ($fscanf(manifest, "%d", count) != 1 || count <= 0)
            $fatal(1, "Invalid exception manifest");
        trace_file = $fopen("ciclos.csv", "w");
        if (trace_file == 0) $fatal(1, "Could not open cycle trace");
        $fdisplay(trace_file, "escenario,ciclo,ns,pcF,instrF,valD,pcD,valE,pcE,instrE,redirect,targetE,valM,pcM,store,dir_store,dato_store,valW,pcW,writeback,rdW,valorW,trapE,trapM,trapW");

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
                dut.dmem.write_word(i, image[i]);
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
            traps_e = 0;
            traps_w = 0;
            if (OPT_SYNC) @(negedge clk);
            reset = 0;

            while (!report_seen && cycle < CYCLE_LIMIT) begin
                @(posedge clk);
                cycle++;
                $fdisplay(trace_file, "%s,%0d,%0t,%08h,%08h,%b,%08h,%b,%08h,%08h,%b,%08h,%b,%08h,%b,%08h,%08h,%b,%08h,%b,%0d,%08h,%b,%b,%b",
                          scenario, cycle, $time, dut.pcF, dut.instrF, dut.validD, dut.pcD,
                          dut.validE, dut.pcE, dut.instrE, dut.redirect, dut.targetE, dut.validM,
                          dut.pcM, dut.storeEnable, dut.aluM, dut.storeM, dut.validW, dut.pcW,
                          dut.writeback, dut.rdW, dut.resultW, dut.trapE, dut.trapM, dut.trapW);
                trap_at_edge = dut.trapE === 1'b1;
                older_m_valid = dut.validM;
                expected_vector = dut.trapVectorE;
                if (trap_at_edge) traps_e++;
                if (dut.trapW === 1'b1) begin
                    traps_w++;
                    if (dut.validW !== 1'b0 || dut.writeback !== 1'b0)
                        $fatal(1, "Faulting instruction retained a valid writeback in %s", scenario);
                    if (dut.regs.r[11] !== 0 || dut.dmem.read_word(32'h8004 >> 2) !== 0)
                        $fatal(1, "Younger architectural effect before trap retirement in %s", scenario);
                end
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
                if (trap_at_edge && ({dut.validD, dut.validE, dut.validM, dut.trapM} !== 4'b0001 ||
                                     dut.validW !== older_m_valid || dut.pcF !== expected_vector))
                    $fatal(1, "Imprecise trap transition in %s at cycle %0d", scenario, cycle);
                if (report_seen) report_value = dut.dmem.read_word(32'hf000 >> 2);
            end
            $display("OBS,%s,%0d,%0d,%0d,%0d,%08h,%0d,%0d,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%0d,%0d",
                     scenario, cycle, reached_e, reached_w, redirected, fault_target,
                     handler_seen, unknown_fetch, first_unknown_pc, report_value,
                     dut.dmem.read_word(32'h8000 >> 2), dut.dmem.read_word(32'h8004 >> 2),
                     dut.dmem.read_word(32'h8008 >> 2), dut.dmem.read_word(32'h800c >> 2),
                     dut.regs.r[10], dut.regs.r[11], dut.regs.r[12], dut.dmem.read_word(32'h801c >> 2),
                     dut.dmem.read_word(32'h8020 >> 2), dut.dmem.read_word(32'h8024 >> 2), traps_e, traps_w);
            @(negedge clk);
        end
        $fclose(trace_file);
        $fclose(manifest);
        $display("EXCEPTION_SIM_COMPLETE cases=%0d", count);
        $finish;
    end

    initial begin
        #16000;
        $fatal(1, "Exception audit watchdog");
    end
endmodule
