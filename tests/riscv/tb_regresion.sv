`timescale 1ns / 1ps
// Contrato: operandos y datos de carga disponibles dentro del ciclo monociclo.
// Las precargas jerarquicas aislan escenarios; no alteran el RTL auditado.
module tb_regresion;
    reg clk = 0;
    integer checks = 0, failures = 0;
    reg we = 0;
    reg [4:0] a1 = 0, a2 = 0, a3 = 0;
    reg [31:0] wd = 0;
    wire [31:0] rd1, rd2;
    regfile rf(clk, we, a1, a2, a3, wd, rd1, rd2);

    reg mwe = 0;
    reg [9:0] ma = 0;
    reg [31:0] mwd = 0;
    wire [31:0] mrd;
    Data_memory #(.N(10)) dm(clk, mwe, {22'b0, ma}, mwd, mrd, 3'b010, 32'b0, 3'b0);

    reg [6:0] op = 7'b0110011;
    reg [2:0] f3 = 0;
    reg f7 = 0;
    reg [31:0] aa = 0, ab = 0;
    wire rw, asrc, mw, pcs, zero;
    wire [1:0] isrc, rsrc;
    wire [2:0] actrl;
    wire [31:0] ar;
    Control_Unit cu(op, f3, f7, zero, rw, isrc, asrc, mw, rsrc, pcs, actrl);
    alu_top alu(aa, ab, f3, f7, actrl, ar, zero, , );

    reg cpu_clk = 0, reset = 1;
    wire [31:0] result_core, result_loader;
    RV32I core(cpu_clk, 1'b0, 32'b0, reset, result_core);
    RV32_loader loader(cpu_clk, 1'b0, 32'b0, reset, 1'b0, result_loader);
    integer i, sh, sample;
    reg [31:0] value;

    task check(input [8*100-1:0] label_text,
               input [31:0] actual, input [31:0] expected);
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                failures = failures + 1;
                $display("CHECK_FAIL %0s t=%0t actual=%08h expected=%08h",
                         label_text, $time, actual, expected);
            end
        end
    endtask

    task tick;
        begin clk = 0; #5; clk = 1; #1; clk = 0; #4; end
    endtask
    task cpu_tick;
        begin cpu_clk = 0; #5; cpu_clk = 1; #1; cpu_clk = 0; #4; end
    endtask
    task instruction(input integer address, input [31:0] word_value);
        begin
            core.ins_mem.my_ram0.my_mem[address] = word_value[7:0];
            core.ins_mem.my_ram1.my_mem[address] = word_value[15:8];
            core.ins_mem.my_ram2.my_mem[address] = word_value[23:16];
            core.ins_mem.my_ram3.my_mem[address] = word_value[31:24];
            loader.ins_mem.my_ram0.my_mem[address] = word_value[7:0];
            loader.ins_mem.my_ram1.my_mem[address] = word_value[15:8];
            loader.ins_mem.my_ram2.my_mem[address] = word_value[23:16];
            loader.ins_mem.my_ram3.my_mem[address] = word_value[31:24];
        end
    endtask
    task branch_check(input [2:0] func, input [31:0] a, input [31:0] b,
                      input expected, input [8*100-1:0] name_text);
        begin op = 7'b1100011; f3 = func; aa = a; ab = b; #1;
            check(name_text, {31'b0, pcs}, {31'b0, expected});
        end
    endtask

    initial begin
        #1;
        tick();
        a1 = 5; a3 = 5; wd = 32'h12345678; we = 1;
        tick(); we = 0;
        check("regfile_escritura_interna", rf.r[5], 32'h12345678);
        check("regfile_lectura_despues_escritura", rd1, 32'h12345678);
        tick(); a1 = 6; #1;
        check("regfile_cambio_direccion_sin_flanco", rd1, 0);
        a1 = 0; a3 = 0; wd = 32'hffffffff; we = 1; tick(); we = 0;
        check("x0_lectura", rd1, 0);
        check("x0_no_escribible", rf.r[0], 0);

        dm.write_word(0, 32'h11111111); dm.write_word(1, 32'h22222222);
        ma = 0; tick();
        check("dmem_lectura_tras_flanco", mrd, 32'h11111111);
        ma = 4; #1;
        check("dmem_datos_dentro_del_ciclo", mrd, 32'h22222222);

        branch_check(3'b000, 5, 5, 1, "BEQ_iguales_tomado");
        branch_check(3'b000, 5, 6, 0, "BEQ_distintos_no_tomado");
        branch_check(3'b001, 5, 6, 1, "BNE_distintos_tomado");
        branch_check(3'b001, 5, 5, 0, "BNE_iguales_no_tomado");
        branch_check(3'b100, 1, 2, 1, "BLT_menor_tomado");
        branch_check(3'b101, 2, 1, 1, "BGE_mayor_tomado");
        branch_check(3'b110, 2, 1, 0, "BLTU_mayor_no_tomado");
        branch_check(3'b111, 1, 2, 0, "BGEU_menor_no_tomado");
        // El comparador expone un predicado; el signo de la resta desborda aqui.
        op = 7'b1100011; f3 = 3'b100; aa = 32'h7fffffff; ab = 32'hffffffff; #1;
        check("comparacion_signed_con_overflow", ar, 0);

        op = 7'b0110011; f3 = 0; f7 = 0; aa = 7; ab = 3; #1;
        check("ADD", ar, 10);
        f7 = 1; #1; check("SUB", ar, 4);
        f7 = 0; f3 = 2; aa = 1; ab = 2; #1; check("SLT", ar, 1);
        f3 = 3; #1; check("SLTU", ar, 1);
        op = 7'b0010011; #1; check("SLTIU", ar, 1);
        f3 = 2; #1; check("SLTI", ar, 1);

        op = 7'b0110011;
        for (sample = 0; sample < 4; sample = sample + 1) begin
            case (sample)
                0: value = 32'h80000001;
                1: value = 32'h7fffffff;
                2: value = 32'hffffffff;
                3: value = 32'h12345678;
            endcase
            for (sh = 0; sh < 32; sh = sh + 1) begin
                aa = value; ab = sh; f3 = 1; f7 = 0; #1;
                check("SLL_32_desplazamientos", ar, value << sh);
                f3 = 5; #1; check("SRL_32_desplazamientos", ar, value >> sh);
                f7 = 1; #1; check("SRA_32_desplazamientos", ar, $signed(value) >>> sh);
            end
        end

        // Caso de integracion: dos instrucciones dependientes sin NOP.
        for (i = 0; i < 256; i = i + 1) instruction(i, 32'h00000013);
        cpu_tick(); cpu_tick(); reset = 0;
        instruction(0, 32'h00500093); // addi x1,x0,5
        instruction(1, 32'h00108113); // addi x2,x1,1
        #1; cpu_tick();
        check("RV32I_primer_ADDI_x1", core.RegFile.r[1], 5);
        check("loader_primer_ADDI_x1", loader.RegFile.r[1], 5);
        cpu_tick();
        check("RV32I_dependencia_x2", core.RegFile.r[2], 6);
        check("loader_dependencia_x2", loader.RegFile.r[2], 6);

        // LW aislado: memoria con dato conocido antes de emitir la carga.
        core.DataMem.write_word(0, 32'haabbccdd);
        loader.DataMem.write_word(0, 32'haabbccdd);
        instruction(0, 32'h00000013); reset = 1; cpu_tick(); reset = 0;
        core.DataMem.write_word(1, 32'h12345678);
        loader.DataMem.write_word(1, 32'h12345678);
        instruction(0, 32'h00402283); // lw x5,4(x0), cambia direccion durante ciclo
        #1; cpu_tick();
        check("RV32I_LW_x5", core.RegFile.r[5], 32'h12345678);
        check("loader_LW_x5", loader.RegFile.r[5], 32'h12345678);

        // BEQ en PC=16: destino relativo debe ser 24 aun antes de decidir tomarlo.
        instruction(0, 32'h00000013); reset = 1; cpu_tick(); reset = 0;
        cpu_tick(); cpu_tick(); cpu_tick(); cpu_tick();
        instruction(4, 32'h00000463); // beq x0,x0,+8
        #1;
        check("RV32I_Branch_destino_PC_mas_8", core.PCTarget, 24);
        check("loader_Branch_destino_PC_mas_8", loader.PCTarget, 24);

        // JALR x0,1(x0): limpia bit 0, destino 0.
        instruction(4, 32'h00100067); #1;
        check("RV32I_JALR_bit0", core.PCTarget, 0);
        check("loader_JALR_bit0", loader.PCTarget, 0);

        // Reset controla PC pero no deshabilita escritura arquitectonica.
        instruction(4, 32'h00900393); // addi x7,x0,9
        reset = 1; #1; cpu_tick();
        check("RV32I_Reset_sin_escritura", core.RegFile.r[7], 0);
        // Reset asincrono del loader ya selecciono PC=0 antes del flanco.
        instruction(0, 32'h00900393); #1; cpu_tick();
        check("loader_Reset_sin_escritura", loader.RegFile.r[7], 0);

        $display("AUDIT_SUMMARY checks=%0d passed=%0d failed=%0d", checks, checks-failures, failures);
        if (failures != 0) $fatal(1, "TEST_FAIL: contrato monociclo incumplido");
        $display("TEST_PASS");
        $finish;
    end
    initial begin #10000; $fatal(1, "AUDIT_TIMEOUT"); end
endmodule
