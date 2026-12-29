`timescale 1ns / 1ps

module tb_auditoria_pipeline;
    reg clk = 0, reset = 1, loading = 0;
    reg [31:0] loader_word = 32'h00000013;
    wire [6:0] pins;
`ifdef AUDIT_HISTORICO
    RV32I_Pipe dut(clk, loading, loader_word, reset, 4'hb, pins);
`else
    RV32I_Pipe_IRQ dut(clk, loading, loader_word, reset, 4'hb, 1'b0, 1'b0, 1'b0, pins);
`endif
    always #5 clk = ~clk;

    // Map the same observations onto each top. The archived E signal is a
    // selected base, so it is deliberately named baseE rather than pcE.
`ifdef AUDIT_HISTORICO
    `define IMEM dut.fetch_stage_inst.ins_mem
    `define REGS dut.idecoder_inst.RegFile.r
    `define RAM_READ(addr) dut.perifericos.DataMemPh.my_mem[(addr)]
    `define RAM_WRITE(addr,value) dut.perifericos.DataMemPh.my_mem[(addr)] = value
    wire [31:0] pcF = {22'b0, dut.PCF}, baseE = {22'b0, dut.PCE};
    wire [31:0] targetE = {22'b0, dut.PCTargetE};
    wire [31:0] operandD = dut.RD1D, sourceE = dut.execute_stage_inst.SrcAE;
    wire [31:0] aluE = dut.ALUResultE, forwardM = dut.forwardM;
    wire [31:0] addressM = dut.ALUResultM, readM = dut.ReadDataM, resultW = dut.Result;
    wire [31:0] instructionD = dut.InstrD;
    wire [1:0] selectA = dut.Select_A;
    wire stall = dut.StallF, redirect = dut.PCSrc, zeroE = dut.Zero;
    wire storeE = dut.MemWriteE, storeM = dut.MemWriteM;
    wire writeW = dut.RegWriteW && dut.RdW != 0;
    wire [4:0] rdW = dut.RdW;
`else
    `define IMEM dut.imem
    `define REGS dut.regs.r
    `define RAM_READ(addr) dut.dmem.read_word((addr) >> 2)
    `define RAM_WRITE(addr,value) dut.dmem.write_word((addr) >> 2,value)
    wire [31:0] pcF = dut.pcF, baseE = dut.pcE, targetE = dut.targetE;
    wire [31:0] operandD = dut.raw1D, sourceE = dut.srcA;
    wire [31:0] aluE = dut.aluE, forwardM = dut.resultM;
    wire [31:0] addressM = dut.aluM, readM = dut.loadDataM, resultW = dut.resultW;
    wire [31:0] instructionD = dut.instrD;
    wire [1:0] selectA = dut.forwardA;
    wire stall = dut.stall, redirect = dut.redirect, zeroE = dut.zeroE;
    wire storeE = dut.validE && dut.memWriteE, storeM = dut.storeEnable;
    wire writeW = dut.writeback;
    wire [4:0] rdW = dut.rdW;
`endif

    localparam NOP = 32'h00000013;
    string scenario;
    integer cases = 0, checks = 0, failures = 0;
    integer failed_cases = 0, start_failures = 0, cycle = 0;

    function automatic [31:0] immediate(input [6:0] opcode, input [4:0] rd, rs1,
                                        input [2:0] funct3, input [11:0] offset);
        immediate = {offset, rs1, funct3, rd, opcode};
    endfunction

    function automatic [31:0] addi(input [4:0] rd, rs1, input [11:0] value);
        addi = immediate(7'h13, rd, rs1, 0, value);
    endfunction

    function automatic [31:0] store(input [4:0] rs2, input [2:0] funct3, input [11:0] offset);
        store = {offset[11:5], rs2, 5'd0, funct3, offset[4:0], 7'h23};
    endfunction

    task automatic load_word(input integer word_index, input [31:0] word);
        `IMEM.my_ram0.my_mem[word_index] = word[7:0];
        `IMEM.my_ram1.my_mem[word_index] = word[15:8];
        `IMEM.my_ram2.my_mem[word_index] = word[23:16];
        `IMEM.my_ram3.my_mem[word_index] = word[31:24];
    endtask

    function automatic [31:0] imem_word(input integer word_index);
        imem_word = {`IMEM.my_ram3.my_mem[word_index], `IMEM.my_ram2.my_mem[word_index],
                     `IMEM.my_ram1.my_mem[word_index], `IMEM.my_ram0.my_mem[word_index]};
    endfunction

    task automatic check(input string id, input [31:0] actual, expected);
        checks++;
        if (actual !== expected) failures++;
        $display("CHECK,%s,%s,%0d,%0t,%08h,%08h,%s", scenario, id, cycle, $time,
                 expected, actual, actual === expected ? "PASS" : "FAIL");
    endtask

    task automatic prepare(input string name);
        @(negedge clk);
        reset = 1;
        loading = 0;
        for (int i = 0; i < 64; i++) load_word(i, NOP);
        repeat (6) @(negedge clk); // drain stale control even in the archived design
        for (int i = 1; i < 32; i++) `REGS[i] = 0;
        `RAM_WRITE(0,32'h11223344);
        `RAM_WRITE(16,32'h55667788);
        `RAM_WRITE(20,32'h99aabbcc);
        scenario = name;
        cycle = 0;
        start_failures = failures;
    endtask

    task automatic tick(input int count);
        repeat (count) begin
            @(negedge clk);
            cycle++;
            $display("STEP,%s,%0d,%0t,%b,%b,%08h,%08h,%08h,%08h,%b,%b,%08h,%b,%08h,%08h,%08h,%b,%08h,%08h,%b,%b,%02d,%08h",
                     scenario, cycle, $time, reset, loading, pcF, instructionD, operandD, baseE,
                     stall, redirect, targetE, zeroE, sourceE, aluE, forwardM, storeE, addressM,
                     readM, storeM, writeW, rdW, resultW);
        end
    endtask

    task automatic finish_case;
        cases++;
        if (failures != start_failures) failed_cases++;
        $display("CASE,%s,%s", scenario, failures == start_failures ? "PASS" : "FAIL");
    endtask

    task automatic cancel_pending(input bit with_reset);
        if (with_reset) prepare("reset_ocupado");
        else prepare("carga_ocupada");
        load_word(0, addi(12, 0, 9));
        load_word(1, store(0, 2, 16));
        reset = 0;
        tick(4);
        check("precondicion_W_x12", writeW && rdW == 12, 1);
        check("precondicion_M_store", storeM, 1);
        reset = with_reset;
        loading = !with_reset;
        tick(1);
        check("x12_conservado", `REGS[12], 0);
        check("RAM_conservada", `RAM_READ(16), 32'h55667788);
        finish_case();
    endtask

    initial begin
        $timeformat(-9, 0, "", 1);

        prepare("forwarding_prioridad");
        load_word(0, addi(1, 0, 3));
        load_word(1, addi(1, 0, 7));
        load_word(2, addi(2, 1, 1));
        load_word(3, store(2, 2, 16));
        reset = 0;
        tick(4);
        check("seleccion_M", selectA, 2);
        check("operando_E", sourceE, 7);
        tick(5);
        check("x2", `REGS[2], 8);
        check("dato_store", `RAM_READ(16), 8);
        check("x0", `REGS[0], 0);
        finish_case();

        prepare("forwarding_lui");
        load_word(0, 32'h000010b7); // lui x1,1
        load_word(1, addi(2, 1, 1));
        reset = 0;
        tick(3);
        check("seleccion_M", selectA, 2);
        check("dato_reenviado_M", forwardM, 32'h1000);
        tick(5);
        check("x1", `REGS[1], 32'h1000);
        check("x2", `REGS[2], 32'h1001);
        finish_case();

        prepare("lectura_regfile");
        `REGS[10] = 23;
        load_word(1, addi(11, 10, 1));
        reset = 0;
        tick(2);
        check("operando_D", operandD, 23);
        tick(1);
        check("operando_E", sourceE, 23);
        tick(5);
        check("x11", `REGS[11], 24);
        finish_case();

        prepare("lw_aislado");
        load_word(0, immediate(7'h03, 5, 0, 2, 16)); // lw x5,16(x0)
        reset = 0;
        tick(3);
        check("direccion_M", addressM, 16);
        check("dato_en_M", readM, 32'h55667788);
        tick(1);
        check("dato_en_W", resultW, 32'h55667788);
        tick(1);
        check("x5", `REGS[5], 32'h55667788);
        finish_case();

        prepare("load_use_real");
        load_word(0, immediate(7'h03, 5, 0, 2, 16));
        load_word(1, addi(6, 5, 1));
        reset = 0;
        tick(2);
        check("stall", stall, 1);
        tick(1);
        check("PCF_retenido", pcF, 8);
        check("D_retenida", instructionD, addi(6, 5, 1));
        check("stall_liberado", stall, 0);
        tick(6);
        check("x6", `REGS[6], 32'h55667789);
        finish_case();

        prepare("load_use_falso");
        load_word(0, immediate(7'h03, 5, 0, 2, 16));
        load_word(1, addi(6, 0, 5));
        reset = 0;
        tick(2);
        check("sin_stall", stall, 0);
        tick(1);
        check("PCF_avanza", pcF, 12);
        tick(5);
        check("x6", `REGS[6], 5);
        finish_case();

        prepare("predicado_beq");
        load_word(0, 32'h00000463); // beq x0,x0,+8
        reset = 0;
        tick(2);
        check("branch_tomado", redirect, 1);
        check("destino", targetE, 8);
        finish_case();

        prepare("predicado_bne");
        load_word(0, 32'h00001463); // bne x0,x0,+8
        reset = 0;
        tick(2);
        check("branch_no_tomado", redirect, 0);
        finish_case();

        prepare("base_branch");
        load_word(3, 32'h00000863); // pc=12, beq x0,x0,+16
        reset = 0;
        tick(5);
        check("destino", targetE, 28);
        finish_case();

        prepare("branch_signed_overflow");
        `REGS[10] = 32'h7fffffff;
        `REGS[11] = 32'hffffffff;
        load_word(0, 32'h00b50033); // add x0,x10,x11 primes the legacy reads
        load_word(1, 32'h00b54463); // blt x10,x11,+8
        reset = 0;
        tick(3);
        check("predicado_signed", aluE, 0);
        check("branch_no_tomado", redirect, 0);
        finish_case();

        prepare("branch_unsigned");
        `REGS[10] = 32'h7fffffff;
        `REGS[11] = 32'hffffffff;
        load_word(0, 32'h00b50033);
        load_word(1, 32'h00b57463); // bgeu x10,x11,+8
        reset = 0;
        tick(3);
        check("predicado_unsigned", aluE, 0);
        check("branch_no_tomado", redirect, 0);
        finish_case();

        prepare("flush_jal_store");
        load_word(0, 32'h00c002ef); // jal x5,+12
        load_word(1, store(0, 2, 16));
        load_word(2, addi(7, 0, 9));
        load_word(3, addi(8, 0, 11));
        reset = 0;
        tick(2);
        check("redirect", redirect, 1);
        check("destino", targetE, 12);
        tick(1);
        check("fetch_redirigido", pcF, 12);
        check("store_anulado_al_entrar_E", storeE, 0);
        tick(9);
        check("store_anulado_en_RAM", `RAM_READ(16), 32'h55667788);
        check("escritura_F_anulada", `REGS[7], 0);
        check("destino_ejecutado", `REGS[8], 11);
        check("link_x5", `REGS[5], 4);
        finish_case();

        prepare("flush_jal_registro");
        load_word(0, 32'h00c0006f); // jal x0,+12
        load_word(1, addi(7, 0, 9));
        reset = 0;
        tick(10);
        check("escritura_D_anulada", `REGS[7], 0);
        finish_case();

        prepare("jalr_base_dependiente");
        load_word(0, addi(1, 0, 16));
        load_word(1, immediate(7'h67, 5, 1, 0, 4));
        reset = 0;
        tick(3);
        check("base_reenviada_E", sourceE, 16);
        check("suma_ALU", aluE, 20);
        check("destino_usa_reenvio", targetE, 20);
        finish_case();

        prepare("jalr_bit_cero");
        load_word(0, immediate(7'h67, 5, 0, 0, 17));
        reset = 0;
        tick(2);
        check("suma_antes_de_mascara", aluE, 17);
        check("destino_bit0_limpio", targetE, 16);
        finish_case();

        prepare("ancho_pc");
        load_word(0, 32'h4000006f); // jal x0,+1024
`ifndef AUDIT_HISTORICO
        load_word(256, addi(7, 0, 1));
`endif
        reset = 0;
        tick(2);
        check("destino_completo", targetE, 1024);
        tick(1);
        check("PCF_completo", pcF, 1024);
        tick(6);
        check("instruccion_mas_alla_de_1KiB", `REGS[7], 1);
        finish_case();

        prepare("carga_byte");
        load_word(0, immediate(7'h03, 0, 0, 2, 16)); // prime the legacy registered read
        load_word(1, immediate(7'h03, 5, 0, 0, 16)); // lb x5,16(x0)
        reset = 0;
        tick(7);
        check("extension_signo", `REGS[5], 32'hffffff88);
        finish_case();

        prepare("store_byte");
        load_word(0, addi(6, 0, 165));
        load_word(1, store(6, 0, 16));
        reset = 0;
        tick(7);
        check("preserva_tres_bytes", `RAM_READ(16), 32'h556677a5);
        finish_case();

        prepare("auipc");
        load_word(1, 32'h00001297); // auipc x5,1 at pc=4
        reset = 0;
        tick(8);
        check("x5_suma_PC", `REGS[5], 32'h1004);
        finish_case();

        prepare("slt");
        load_word(0, addi(1, 0, 2));
        load_word(1, addi(2, 0, 5));
        load_word(2, 32'h0020a2b3); // slt x5,x1,x2
        reset = 0;
        tick(9);
        check("x5_comparacion", `REGS[5], 1);
        finish_case();

        prepare("alias_periferico");
        `REGS[10] = 32'hc00;
        load_word(0, addi(6, 0, 85));
        load_word(1, store(6, 2, 1024));
        load_word(2, addi(0, 10, 0)); // gives both versions rs1=x10 in D
        load_word(3, 32'h00052023); // sw x0,0(x10)
        reset = 0;
        tick(5);
        check("escritura_en_ventana_IO", {25'b0,pins}, 85);
        tick(1);
        check("direccion_completa_M", addressM, 32'hc00);
        tick(1);
        check("salida_IO_conservada", {25'b0,pins}, 85);
        finish_case();

        cancel_pending(1);
        cancel_pending(0);

        prepare("loader_y_periferico");
        reset = 0;
        loading = 1;
        loader_word = immediate(7'h03, 5, 0, 2, 1024);
        tick(1);
        loader_word = store(5, 2, 1024);
        tick(1);
        check("primera_palabra", imem_word(0), immediate(7'h03, 5, 0, 2, 1024));
        check("segunda_palabra", imem_word(1), store(5, 2, 1024));
        loading = 0;
        reset = 1;
        tick(6);
        reset = 0;
        tick(11);
        check("lectura_periferico", `REGS[5], 11);
        check("salida_periferico", {25'b0,pins}, 11);
        finish_case();

        $display("AUDIT_COMPLETE cases=%0d failed_cases=%0d checks=%0d failed=%0d",
                 cases, failed_cases, checks, failures);
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "AUDIT_TIMEOUT case=%s cycle=%0d", scenario, cycle);
    end

    `undef IMEM
    `undef REGS
    `undef RAM
    `undef RAM_INDEX
endmodule
