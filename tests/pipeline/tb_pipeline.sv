`timescale 1ns / 1ps

module tb_pipeline;
`ifdef OPT_SYNC_MEMORY
    localparam OPT_SYNC = 1;
`else
    localparam OPT_SYNC = 0;
`endif

`ifdef OPT_EARLY_BRANCH
    localparam OPT_EARLY = 1;
`else
    localparam OPT_EARLY = 0;
`endif
    localparam WORDS = 16384;
    reg clk = 0, reset = 1, loading = 0;
    reg [31:0] word_in = 0;
    wire [6:0] pins;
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
        .BRANCH_FAST(OPT_BRANCH), .FAST_IMEM(OPT_IMEM), .FAST_DMEM(OPT_DMEM)) dut(clk, loading, word_in, reset, 4'ha, 1'b0, 1'b0, 1'b0, pins);
    always #5 clk = ~clk;

    reg [31:0] image [0:WORDS-1];
    string name, filename;
    integer manifest, count, trace_file, test_index, i;
    integer cycle_file;
    integer cycles, retired, stalls, redirects, byte_index, mem_kind, mem_size, rd;
    integer early_redirects;
    reg earlyM = 0, earlyW = 0;
    always @(posedge clk) begin
        earlyM <= !reset && !loading && dut.validE && dut.earlyE;
        earlyW <= !reset && !loading && dut.validM && earlyM;
    end
    reg done, store_now;
    reg [31:0] pc, instr, next_pc, mem_addr, mem_value, rd_value;
    reg [31:0] store_address, store_bytesM, store_bytesW;
    integer store_size;
    integer monitored = 0;
    integer hold_checks = 0, flush_checks = 0, inactive_inflight = 0;
    integer load_sources [0:4]; // ALU, store address, store data, branch, JALR
    integer bypass_hits [0:4]; // M/rs1, M/rs2, W/rs1, W/rs2, M over W
    integer wrong_path_stores = 0, wrong_path_writes = 0, backward = 0;
    integer branch_outcomes [0:1];
    integer bin_index;

    function automatic uses_rs1(input [6:0] op);
        uses_rs1 = op inside {7'h33, 7'h13, 7'h03, 7'h23, 7'h63, 7'h67};
    endfunction

    function automatic uses_rs2(input [6:0] op);
        uses_rs2 = op inside {7'h33, 7'h23, 7'h63};
    endfunction

    // Observe inputs before the edge and state after nonblocking assignments.
    always @(posedge clk) begin : check_transitions
        reg oldD, oldE, oldM, expected_stall, redirect, frozen, early;
        reg [31:0] early_target;
        reg needs1, needs2, m1, m2, w1, w2, write_m, write_w;
        reg [31:0] oldPcF, oldPcD, oldInstrD, oldPcE, oldInstrE, oldPcM, oldInstrM, target;
        reg [6:0] opD, opE;
        reg [4:0] rs1E, rs2E, load_rd;
        oldD = dut.validD; oldE = dut.validE; oldM = dut.validM;
        oldPcF = dut.pcF; oldPcD = dut.pcD; oldInstrD = dut.instrD;
        oldPcE = dut.pcE; oldInstrE = dut.instrE; oldPcM = dut.pcM; oldInstrM = dut.instrM;
        opD = oldInstrD[6:0]; opE = oldInstrE[6:0];
        load_rd = oldInstrE[11:7];
        needs1 = uses_rs1(opD) && oldInstrD[19:15] == load_rd;
        needs2 = uses_rs2(opD) && oldInstrD[24:20] == load_rd;
        expected_stall = oldD && oldE && opE == 7'h03 && load_rd != 0 && (needs1 || needs2);
        redirect = dut.redirect;
        target = dut.targetE;
        early = dut.earlyRedirectD;
        early_target = dut.earlyTargetD;
        frozen = reset || loading;
        monitored = monitored + 1;
        if (frozen) begin
            if (oldM && dut.validW) inactive_inflight = inactive_inflight + 1;
            if ({dut.regs.WE, dut.dmem.WE, dut.storeEnable} !== 3'b000)
                $fatal(1, "ASSERT inactive write at time %t", $time);
        end else begin
            if (oldE && dut.earlyE && (!dut.takenE || dut.pcF !== target))
                $fatal(1, "ASSERT early redirect differs from execute");
            if (dut.stall !== expected_stall)
                $fatal(1, "ASSERT load-use decision at E=%h D=%h", oldPcE, oldPcD);
            if (dut.storeEnable !== (oldM && oldInstrM[6:0] == 7'h23))
                $fatal(1, "ASSERT store outside a valid store instruction at M=%h", oldPcM);
            if (!dut.validW && dut.regs.WE !== 0)
                $fatal(1, "ASSERT invalid W wrote a register");
            if (expected_stall) begin
                hold_checks = hold_checks + 1;
                case (opD)
                    7'h23: begin
                        if (needs1) load_sources[1] = load_sources[1] + 1;
                        if (needs2) load_sources[2] = load_sources[2] + 1;
                    end
                    7'h63: load_sources[3] = load_sources[3] + 1;
                    7'h67: load_sources[4] = load_sources[4] + 1;
                    default: load_sources[0] = load_sources[0] + 1;
                endcase
            end
            if (oldE) begin
                rs1E = oldInstrE[19:15]; rs2E = oldInstrE[24:20];
                write_m = oldM && dut.regWriteM && oldInstrM[6:0] != 7'h03 && dut.rdM != 0;
                write_w = dut.validW && dut.regWriteW && dut.rdW != 0;
                m1 = write_m && dut.rdM == rs1E; m2 = write_m && dut.rdM == rs2E;
                w1 = write_w && dut.rdW == rs1E; w2 = write_w && dut.rdW == rs2E;
                if (uses_rs1(opE)) begin
                    if (dut.forwardA !== (m1 ? 2'b10 : w1 ? 2'b01 : 2'b00))
                        $fatal(1, "ASSERT forwarding rs1 at E=%h", oldPcE);
                    if (m1) bypass_hits[0] = bypass_hits[0] + 1;
                    if (w1 && !m1) bypass_hits[2] = bypass_hits[2] + 1;
                end
                if (uses_rs2(opE)) begin
                    if (dut.forwardB !== (m2 ? 2'b10 : w2 ? 2'b01 : 2'b00))
                        $fatal(1, "ASSERT forwarding rs2 at E=%h", oldPcE);
                    if (m2) bypass_hits[1] = bypass_hits[1] + 1;
                    if (w2 && !m2) bypass_hits[3] = bypass_hits[3] + 1;
                end
                if ((uses_rs1(opE) && m1 && w1) || (uses_rs2(opE) && m2 && w2))
                    bypass_hits[4] = bypass_hits[4] + 1;
                if (opE == 7'h63)
                    branch_outcomes[dut.takenE] = branch_outcomes[dut.takenE] + 1;
            end
            if (redirect) begin
                flush_checks = flush_checks + 1;
                if (target < oldPcE) backward = backward + 1;
                if (oldD && opD == 7'h23) wrong_path_stores = wrong_path_stores + 1;
                if (oldD && uses_rs1(opD) && opD != 7'h23 && opD != 7'h63)
                    wrong_path_writes = wrong_path_writes + 1;
            end
        end

        #1;
        if (dut.regs.r[0] !== 32'b0) $fatal(1, "ASSERT x0 changed");
        if (frozen) begin
            if ({dut.validD, dut.validE, dut.validM, dut.validW} !== 4'b0000)
                $fatal(1, "ASSERT reset/loading did not empty the pipeline");
        end else begin
            if (dut.validM !== oldE || dut.validW !== oldM ||
                (oldE && {dut.pcM, dut.instrM} !== {oldPcE, oldInstrE}) ||
                (oldM && {dut.pcW, dut.instrW} !== {oldPcM, oldInstrM}))
                $fatal(1, "ASSERT older instruction lost advancing M/W");
            if (early && (dut.validD || !dut.validE || dut.pcF !== early_target))
                $fatal(1, "ASSERT early redirect failed");
            if (redirect && ({dut.validD, dut.validE} !== 2'b00 || dut.pcF !== target))
                $fatal(1, "ASSERT redirect did not flush F/D at E=%h", oldPcE);
            if (expected_stall && ({dut.pcF, dut.pcD, dut.instrD, dut.validD, dut.validE} !==
                                   {oldPcF, oldPcD, oldInstrD, oldD, 1'b0}))
                $fatal(1, "ASSERT load-use did not hold F/D and bubble E");
            if (!redirect && !expected_stall && (dut.validE !== oldD ||
                (oldD && {dut.pcE, dut.instrE} !== {oldPcD, oldInstrD})))
                $fatal(1, "ASSERT decode instruction lost advancing E");
        end
    end

    task load_port(input [31:0] value);
        begin
            word_in = value;
            @(negedge clk);
            if (dut.validD || dut.validE || dut.validM || dut.validW)
                $fatal(1, "Loading admitted an instruction into the pipeline");
        end
    endtask

    task cancel_inflight(input bit use_reset);
        integer wait_cycles;
        begin
            reset = 1;
            repeat (2) @(negedge clk);
            reset = 0; loading = 1;
            load_port(32'h04000093); // addi x1,x0,64
            load_port(32'h02a00113); // addi x2,x0,42
            load_port(32'h0020a023); // sw x2,0(x1)
            load_port(32'h0000006f);
            loading = 0; reset = 1;
            repeat (2) @(negedge clk);
            dut.regs.r[2] = 0;
            dut.dmem.write_word(16, 32'hfeedcafe);
            if (OPT_SYNC) @(negedge clk);
            reset = 0;
            for (wait_cycles = 0; wait_cycles < 12; wait_cycles = wait_cycles + 1) begin
                @(negedge clk);
                if (dut.storeEnable && dut.writeback && dut.rdW == 2) break;
            end
            if (wait_cycles == 12) $fatal(1, "Missing both pending writes in reset/load scenario");
            reset = use_reset; loading = !use_reset; word_in = 32'h00000013;
            @(negedge clk);
            if (dut.regs.r[2] !== 0 || dut.dmem.read_word(16) !== 32'hfeedcafe)
                $fatal(1, "ASSERT cancellation altered architectural state");
            loading = 0; reset = 1;
            $display("PIPE_CANCEL_PASS reset=%0d", use_reset);
        end
    endtask

    initial begin
        for (bin_index = 0; bin_index < 5; bin_index = bin_index + 1) begin
            load_sources[bin_index] = 0;
            bypass_hits[bin_index] = 0;
        end
        branch_outcomes[0] = 0; branch_outcomes[1] = 0;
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
        cancel_inflight(1);
        cancel_inflight(0);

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
                dut.dmem.write_word(i, image[i]);
            end
            for (i = 0; i < 32; i = i + 1) dut.regs.r[i] = 0;
            trace_file = $fopen({name, ".csv"}, "w");
            if (!trace_file) $fatal(1, "Could not open trace");
            $fdisplay(trace_file, "pc,insn,next_pc,rd,rd_value,mem_kind,mem_addr,mem_size,mem_value");
            cycle_file = 0;
            if ($test$plusargs("retire_cycles")) begin
                cycle_file = $fopen({name, "_cycles.csv"}, "w");
                if (!cycle_file) $fatal(1, "Could not open retirement cycles");
                $fdisplay(cycle_file, "cycle,load_hazard,redirects");
            end
            done = 0; cycles = 0; retired = 0; stalls = 0; redirects = 0; early_redirects = 0;
            store_bytesW = 0;
            if (OPT_SYNC) @(negedge clk);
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
                    if (earlyW) early_redirects = early_redirects + 1;
                    retired = retired + 1;
                    #1;
                    rd_value = rd ? dut.regs.r[rd] : 0;
                    if ($isunknown({pc, instr, next_pc, rd_value, mem_addr, mem_value}))
                        $fatal(1, "Unknown retirement field in %s at PC=%h instr=%h", name, pc, instr);
                    $fdisplay(trace_file, "%08h,%08h,%08h,%0d,%08h,%0d,%08h,%0d,%08h",
                              pc, instr, next_pc, rd, rd_value, mem_kind, mem_addr, mem_size, mem_value);
                    if (cycle_file) $fdisplay(cycle_file, "%0d,%0d,%0d", cycles, stalls, redirects);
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
                            (dut.dmem.read_word((store_address + byte_index) >> 2) >> (8*((store_address + byte_index) % 4)));
                store_bytesW = store_bytesM;
            end
            $fclose(trace_file);
            if (cycle_file) $fclose(cycle_file);
            if (!done) $fatal(1, "TEST_TIMEOUT %s pcF=%h retired=%0d", name, dut.pcF, retired);
            if (cycles != retired + 4 + stalls + 2*redirects + early_redirects)
                $fatal(1, "Cycle accounting failed for %s", name);
            if (name == "hazards" && (stalls != 2 || redirects + early_redirects != 3))
                $fatal(1, "Directed hazard counts: stalls=%0d redirects=%0d", stalls, redirects);
            $display("EARLY_PASS %s early=%0d", name, early_redirects);
            $display("PIPE_PASS %s cycles=%0d retired=%0d stalls=%0d redirects=%0d",
                     name, cycles, retired, stalls, redirects);
            @(negedge clk);
        end
        $fclose(manifest);
        $display("PIPE_ASSERTIONS monitored=%0d holds=%0d flushes=%0d", monitored, hold_checks, flush_checks);
        $display("PIPE_COVER load_alu=%0d load_store_address=%0d load_store_data=%0d load_branch=%0d load_jalr=%0d",
                 load_sources[0], load_sources[1], load_sources[2], load_sources[3], load_sources[4]);
        $display("PIPE_COVER m_rs1=%0d m_rs2=%0d w_rs1=%0d w_rs2=%0d m_priority=%0d",
                 bypass_hits[0], bypass_hits[1], bypass_hits[2], bypass_hits[3], bypass_hits[4]);
        $display("PIPE_COVER branch_not_taken=%0d branch_taken=%0d backward=%0d discard_store=%0d discard_write=%0d cancel_busy=%0d",
                 branch_outcomes[0], branch_outcomes[1], backward, wrong_path_stores, wrong_path_writes, inactive_inflight);
        $display("PIPE_SUITE_PASS programs=%0d", count);
        $finish;
    end
    initial begin #10000000; $fatal(1, "PIPE_SUITE_TIMEOUT"); end
endmodule
