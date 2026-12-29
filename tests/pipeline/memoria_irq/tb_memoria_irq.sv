`timescale 1ns / 1ps

module tb_memoria_irq;
`ifdef OPT_SYNC_MEMORY
    localparam OPT_SYNC = 1;
`else
    localparam OPT_SYNC = 0;
`endif

    localparam WORDS = 16384, CYCLE_LIMIT = 160;
    reg clk = 0, reset = 1;
    reg [2:0] pending = 0;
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
        .BRANCH_FAST(OPT_BRANCH), .FAST_IMEM(OPT_IMEM), .FAST_DMEM(OPT_DMEM)) dut(
        .clk(clk), .WE_mem(1'b0), .WD_mem(32'b0), .Reset(reset), .INPUTSP1(4'ha),
        .irqSoftware(pending[0]), .irqTimer(pending[1]), .irqExternal(pending[2]), .READINGP1(pins)
    );
    always #5 clk = ~clk;

    reg [31:0] image [0:WORDS-1];
    reg [31:0] stimulusPc, vector, trapPc, tohost;
    reg [2:0] stimulus, sampledPending;
    bit memoryFault, trapAccept, trapCommit, takeIrq, applied;
    string name, filename;
    integer casesFile, traceFile, eventFile, signatureFile, count;
    integer mode, holdCount, cycle, traps, irqs;

    initial begin
        $timeformat(-9, 0, "", 1);
        casesFile = $fopen("cases.txt", "r");
        traceFile = $fopen("ciclos.csv", "w");
        eventFile = $fopen("traps.csv", "w");
        signatureFile = $fopen("firmas_irq.csv", "w");
        if (!casesFile || !traceFile || !eventFile || !signatureFile)
            $fatal(1, "Could not open campaign files");
        if ($fscanf(casesFile, "%d", count) != 1 || count <= 0) $fatal(1, "Invalid case count");
        $fdisplay(traceFile, "escenario,ciclo,ns,pcF,pcE,pcM,pcW,validE,validM,validW,faultM,exceptionE,transferE,irqRequestE,trapE,interruptE,trapW,irq_pins,store,store_addr");
        $fdisplay(eventFile, "escenario,ciclo,ns,mcause,mepc,mtval,mstatus,pines_pendientes");
        $fdisplay(signatureFile, "escenario,indice,mcause,mepc,mtval,estado");

        for (int test = 0; test < count; test++) begin
            if ($fscanf(casesFile, "%s %h %d %h %d", name, stimulusPc, mode, stimulus, holdCount) != 5)
                $fatal(1, "Invalid case manifest");
            reset = 1;
            pending = 0;
            repeat (2) @(negedge clk);
            filename = {"../", name, ".mem"};
            $readmemh(filename, image);
            for (int i = 0; i < WORDS; i++) begin
                dut.imem.my_ram0.my_mem[i] = image[i][7:0];
                dut.imem.my_ram1.my_mem[i] = image[i][15:8];
                dut.imem.my_ram2.my_mem[i] = image[i][23:16];
                dut.imem.my_ram3.my_mem[i] = image[i][31:24];
                dut.dmem.write_word(i, image[i]);
            end
            for (int i = 1; i < 32; i++) dut.regs.r[i] = 0;
            cycle = 0;
            traps = 0;
            irqs = 0;
            tohost = 0;
            applied = mode == 1;
            pending = mode == 1 ? stimulus : 3'b0;
            if (OPT_SYNC) @(negedge clk);
            reset = 0;
            while (tohost === 0 && cycle < CYCLE_LIMIT) begin
                @(posedge clk);
                cycle++;
                memoryFault = dut.faultM === 1'b1;
                trapAccept = dut.trapE === 1'b1;
                trapCommit = dut.trapW === 1'b1;
                takeIrq = trapCommit && dut.interruptW;
                trapPc = dut.pcW;
                vector = dut.trapVectorE;
                sampledPending = pending;
                $fdisplay(traceFile, "%s,%0d,%0t,%08h,%08h,%08h,%08h,%b,%b,%b,%b,%b,%b,%b,%b,%b,%b,%h,%b,%08h",
                          name, cycle, $time, dut.pcF, dut.pcE, dut.pcM, dut.pcW, dut.validE, dut.validM,
                          dut.validW, dut.faultM, dut.exceptionE, dut.transferE, dut.irqRequestE,
                          dut.trapE, dut.interruptE, dut.trapW, pending, dut.storeEnable, dut.aluM);
                if (memoryFault && {dut.storeEnable, dut.redirect, dut.trapE} !== 3'b000)
                    $fatal(1, "Memory fault permitted a store or younger redirect in %s", name);
                if (trapCommit && (dut.validW !== 0 || dut.writeback !== 0))
                    $fatal(1, "A trap writes an integer register in %s", name);
                #1;
                if (memoryFault && ({dut.validD, dut.validE, dut.validM, dut.validW, dut.trapW} !== 5'b00001 ||
                                    dut.pcF !== vector))
                    $fatal(1, "Imprecise M-stage fault in %s", name);
                if (trapAccept && ({dut.validD, dut.validE, dut.validM, dut.trapM} !== 4'b0001 || dut.pcF !== vector))
                    $fatal(1, "Imprecise E-stage trap in %s", name);
                if (trapCommit) begin
                    traps++;
                    if (takeIrq) irqs++;
                    if (dut.csrs.mepc !== trapPc || dut.csrs.mie !== 0)
                        $fatal(1, "Trap state was not committed in %s", name);
                    $fdisplay(eventFile, "%s,%0d,%0t,%08h,%08h,%08h,%08h,%h",
                              name, cycle, $time, dut.csrs.mcause, dut.csrs.mepc, dut.csrs.mtval,
                              dut.csrs.mstatus, sampledPending);
                end
                tohost = dut.dmem.read_word(32'hf000 >> 2);
                @(negedge clk);
                if (takeIrq && irqs >= holdCount) begin
                    case (dut.csrs.mcause[3:0])
                        4'd11: pending[2] = 0;
                        4'd7:  pending[1] = 0;
                        4'd3:  pending[0] = 0;
                        default: $fatal(1, "Unexpected interrupt cause in %s", name);
                    endcase
                end
                if (!applied && ((mode == 2 && dut.validM && dut.pcM === stimulusPc) ||
                                 (mode == 3 && dut.validE && dut.pcE === stimulusPc))) begin
                    pending = stimulus;
                    applied = 1;
                end
            end
            if (tohost !== 1 && tohost !== 2) $fatal(1, "Invalid completion %h in %s", tohost, name);
            if (mode != 0 && !applied) $fatal(1, "Interrupt stimulus was not applied in %s", name);
            if (mode == 1) begin
                for (int i = 0; i < irqs; i++)
                    $fdisplay(signatureFile, "%s,%0d,%08h,%08h,%08h,%08h", name, i,
                              dut.dmem.read_word((32'h8040 >> 2) + 4*i), dut.dmem.read_word((32'h8044 >> 2) + 4*i),
                              dut.dmem.read_word((32'h8048 >> 2) + 4*i), dut.dmem.read_word((32'h804c >> 2) + 4*i));
            end
            $display("OBS,%s,%0d,%08h,%0d,%0d,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%08h,%h",
                     name, cycle, tohost, traps, irqs, dut.regs.r[10], dut.dmem.read_word(32'h8000 >> 2),
                     dut.dmem.read_word(32'h8004 >> 2), dut.dmem.read_word(32'h8010 >> 2),
                     dut.dmem.read_word(32'h8014 >> 2), dut.dmem.read_word(32'h8018 >> 2),
                     dut.dmem.read_word(32'h801c >> 2), dut.dmem.read_word(32'hfffc >> 2),
                     dut.dmem.read_word(32'h3fc >> 2), dut.dmem.read_word(32'h800 >> 2), pins);
        end
        $fclose(casesFile);
        $fclose(traceFile);
        $fclose(eventFile);
        $fclose(signatureFile);
        $display("MEM_IRQ_SIM_COMPLETE cases=%0d", count);
        $finish;
    end

    initial begin
        #50000;
        $fatal(1, "Memory and interrupt campaign watchdog");
    end
endmodule
