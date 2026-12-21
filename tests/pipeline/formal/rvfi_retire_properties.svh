`ifdef RVFI_RETIRE
    (* anyconst *) reg [4:0] watchedRegister;
    wire [31:0] watchedRegisterValue;

    wire [6:0] retiredOpcode = instrW[6:0];
    wire retiredCsrRegister = retiredOpcode == 7'h73 && instrW[14:12] >= 1 && instrW[14:12] <= 3;
    wire readsRs1 = retiredOpcode == 7'h03 || retiredOpcode == 7'h13 ||
                     retiredOpcode == 7'h23 || retiredOpcode == 7'h33 ||
                     retiredOpcode == 7'h63 || retiredOpcode == 7'h67 || retiredCsrRegister;
    wire readsRs2 = retiredOpcode == 7'h23 || retiredOpcode == 7'h33 || retiredOpcode == 7'h63;
    reg [3:0] expectedMask;
    always @* begin
        case (instrW[14:12])
            0, 4: expectedMask = 4'b0001;
            1, 5: expectedMask = 4'b0011;
            2:    expectedMask = 4'b1111;
            default: expectedMask = 0;
        endcase
    end
    wire readMemoryM = active && validM && instrM[6:0] == 7'h03 && !faultM;

    always @(posedge clk) begin
        if (f_past && active && rvfi_valid) begin
            assert(rvfi_mode == 3 && rvfi_ixl == 1 && !rvfi_halt);
            if (rvfi_trap && (trapCauseW == 1 || trapCauseW == 2)) begin
                assert(rvfi_rs1_addr == 0 && rvfi_rs2_addr == 0);
            end else begin
                assert(rvfi_rs1_addr == (readsRs1 ? instrW[19:15] : 5'b0));
                assert(rvfi_rs2_addr == (readsRs2 ? instrW[24:20] : 5'b0));
            end
            if (rvfi_rs1_addr == 0) assert(rvfi_rs1_rdata == 0);
            if (rvfi_rs2_addr == 0) assert(rvfi_rs2_rdata == 0);
            if (watchedRegister != 0 && rvfi_rs1_addr == watchedRegister)
                assert(rvfi_rs1_rdata == watchedRegisterValue);
            if (watchedRegister != 0 && rvfi_rs2_addr == watchedRegister)
                assert(rvfi_rs2_rdata == watchedRegisterValue);

            if (!rvfi_trap) begin
                assert(rvfi_insn == instrW);
                assert(rvfi_rd_addr == (observedRegWrite ? rdW : 5'b0));
                assert(rvfi_rd_wdata == (observedRegWrite ? resultW : 32'b0));
                assert(rvfi_mem_rmask == (retiredOpcode == 7'h03 ? expectedMask : 4'b0));
                assert(rvfi_mem_wmask == (retiredOpcode == 7'h23 ? expectedMask : 4'b0));
                if (rvfi_mem_rmask != 0 || rvfi_mem_wmask != 0) assert(rvfi_mem_addr == $past(aluM));
                if (rvfi_mem_rmask != 0) assert($past(readMemoryM));
                if (rvfi_mem_wmask != 0) assert($past(observedRamWrite || observedIoWrite));
                if ($past(observedIoWrite)) assert(READINGP1 == $past(storeM[6:0]));
            end
            cover(rvfi_rs1_addr == watchedRegister && watchedRegister != 0 && watchedRegisterValue != 0);
            cover(rvfi_rs2_addr == watchedRegister && watchedRegister != 0 && watchedRegisterValue != 0);
            cover(rvfi_mem_rmask == 4'b0011 && rvfi_mem_addr[1:0] == 3);
            cover(rvfi_mem_wmask == 4'b1111 && rvfi_mem_addr[1:0] != 0 && $past(observedRamWrite));
            cover(rvfi_mem_wmask != 0 && $past(observedIoWrite));
            cover(rvfi_trap && trapCauseW == 2 && (instrW[19:15] != 0 || instrW[24:20] != 0));
        end
    end

    for (genvar lane = 0; lane < 4; lane = lane + 1) begin
        always @(posedge clk) begin
            if (f_past && rvfi_valid && rvfi_mem_rmask[lane])
                assert(rvfi_mem_rdata[8*lane +: 8] == $past(loadDataM[8*lane +: 8]));
            if (f_past && rvfi_valid && rvfi_mem_wmask[lane])
                assert(rvfi_mem_wdata[8*lane +: 8] == $past(storeM[8*lane +: 8]));
        end
    end
`endif
