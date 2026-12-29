`timescale 1ns / 1ps
module tb_compacto;
`ifdef OPT_SYNC_MEMORY
    localparam OPT_SYNC = 1;
`else
    localparam OPT_SYNC = 0;
`endif

`ifdef MEM_BITS_8
    localparam N = 8;
`elsif MEM_BITS_9
    localparam N = 9;
`elsif MEM_BITS_11
    localparam N = 11;
`elsif MEM_BITS_12
    localparam N = 12;
`else
    localparam N = 10;
`endif
    localparam WORDS = 1 << (N-2);
    localparam TOHOST = (1 << N) - 4;
    reg clk = 0, reset = 1;
    wire [31:0] result;
    wire [6:0] pins;
    RV32I #(.MEM_ADDR_BITS(N), .SYNC_IMEM(OPT_SYNC)) mono(clk, 1'b0, 32'b0, reset, result);
    RV32I_Pipe_IRQ #(.MEM_ADDR_BITS(N), .SYNC_MEM(OPT_SYNC)) pipe(clk, 1'b0, 32'b0, reset, 4'b0, 1'b0, 1'b0, 1'b0, pins);
    always #5 clk = ~clk;

    reg [31:0] image [0:WORDS-1];
    integer manifest, count, i, index, cycle, mono_file, pipe_file;
    bit done_mono, done_pipe;
    string name;

    initial begin
        manifest = $fopen("tests.txt", "r");
        if (!manifest || $fscanf(manifest, "%d", count) != 1 || count != 7)
            $fatal(1, "Invalid compact manifest");
        for (index = 0; index < count; index = index + 1) begin
            if ($fscanf(manifest, "%s", name) != 1) $fatal(1, "Missing program");
            reset = 1;
            repeat (2) @(negedge clk);
            $readmemh({"../", name, ".mem"}, image);
            for (i = 0; i < WORDS; i = i + 1) begin
                mono.ins_mem.my_ram0.my_mem[i] = image[i][7:0];
                mono.ins_mem.my_ram1.my_mem[i] = image[i][15:8];
                mono.ins_mem.my_ram2.my_mem[i] = image[i][23:16];
                mono.ins_mem.my_ram3.my_mem[i] = image[i][31:24];
                mono.DataMem.write_word(i, image[i]);
                pipe.imem.my_ram0.my_mem[i] = image[i][7:0];
                pipe.imem.my_ram1.my_mem[i] = image[i][15:8];
                pipe.imem.my_ram2.my_mem[i] = image[i][23:16];
                pipe.imem.my_ram3.my_mem[i] = image[i][31:24];
                pipe.dmem.write_word(i, image[i]);
            end
            for (i = 0; i < 32; i = i + 1) begin
                mono.RegFile.r[i] = 0;
                pipe.regs.r[i] = 0;
            end
            mono_file = $fopen({name, "_mono.csv"}, "w");
            pipe_file = $fopen({name, "_pipe.csv"}, "w");
            if (!mono_file || !pipe_file) $fatal(1, "Could not open trace");
            $fdisplay(mono_file, "cycle,pc,insn,next_pc,rd,rd_value");
            $fdisplay(pipe_file, "cycle,pc,insn,next_pc,rd,rd_value");
            done_mono = 0; done_pipe = 0; cycle = 0;
            if (OPT_SYNC) @(negedge clk);
            reset = 0;
            while (!(done_mono && done_pipe) && cycle < 1000) begin
                @(posedge clk);
                cycle = cycle + 1;
                if (!done_mono) begin
                    if ($isunknown({mono.PC, mono.instr, mono.PCNext}) || mono.PC >= (1 << N))
                        $fatal(1, "Invalid monocycle fetch %s", name);
                    $fdisplay(mono_file, "%0d,%08h,%08h,%08h,%0d,%08h", cycle, mono.PC, mono.instr,
                              mono.PCNext, mono.RegWrite ? mono.instr[11:7] : 5'b0,
                              (mono.RegWrite && mono.instr[11:7] != 0) ? result : 32'b0);
                    if (mono.MemWrite) begin
                        if (mono.ALUResult !== TOHOST || mono.RD2_reg !== 32'd1 || mono.funct3 !== 3'b010)
                            $fatal(1, "Monocycle failed %s store at %h value %h", name, mono.ALUResult, mono.RD2_reg);
                        done_mono = 1;
                    end
                end
                if (!done_pipe) begin
                    if (pipe.trapW) $fatal(1, "Unexpected pipeline trap %s", name);
                    if (pipe.storeEnable && (pipe.aluM !== TOHOST || pipe.storeM !== 32'd1 || pipe.instrM[14:12] !== 3'b010))
                        $fatal(1, "Unexpected pipeline store %s", name);
                    if (pipe.validW) begin
                        if ($isunknown({pipe.pcW, pipe.instrW, pipe.nextPcW}) || pipe.pcW >= (1 << N))
                            $fatal(1, "Invalid pipeline retirement %s", name);
                        $fdisplay(pipe_file, "%0d,%08h,%08h,%08h,%0d,%08h", cycle, pipe.pcW, pipe.instrW,
                                  pipe.nextPcW, pipe.writeback ? pipe.rdW : 5'b0,
                                  pipe.writeback ? pipe.resultW : 32'b0);
                        if (pipe.memWriteW && pipe.addressW == TOHOST) done_pipe = 1;
                    end
                end
                #1;
            end
            if (!(done_mono && done_pipe) || mono.DataMem.read_word(WORDS-1) !== 32'd1 || pipe.dmem.read_word(WORDS-1) !== 32'd1)
                $fatal(1, "Compact program did not pass: %s", name);
            $fclose(mono_file); $fclose(pipe_file);
            $display("COMPACT_PASS %s cycles=%0d", name, cycle);
            @(negedge clk);
        end
        $fclose(manifest);
        $display("COMPACT_SUITE_PASS programs=%0d bits=%0d", count, N);
        $finish;
    end
    initial begin #1000000; $fatal(1, "Compact watchdog"); end
endmodule
