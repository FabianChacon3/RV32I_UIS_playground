    reg waitingForHandler = 0;
    reg [31:0] handlerAddress;
    reg [63:0] expectedOrder = 0;
    always @(posedge clk) begin
        if (!active) begin
            waitingForHandler <= 0;
            expectedOrder <= 0;
        end else begin
            if (validW || (trapW && !interruptW)) begin
                waitingForHandler <= 0;
                expectedOrder <= expectedOrder + 1;
            end
            if (trapW) begin
                handlerAddress <= $past(faultM) ? pcF : $past(pcF);
                waitingForHandler <= 1;
            end
        end
        if (f_past && active) begin
            assert(rvfi_valid == (validW || (trapW && !interruptW)));
            assert(rvfi_order == expectedOrder);
            if (rvfi_valid) begin
                assert(rvfi_pc_rdata == pcW);
                assert(rvfi_intr == waitingForHandler);
                if (waitingForHandler) assert(rvfi_pc_rdata == handlerAddress);
            end
            if (trapW && interruptW) assert(!rvfi_valid);
            if (trapW && !interruptW) begin
                assert(rvfi_trap);
                assert(rvfi_pc_wdata == ($past(faultM) ? pcF : $past(pcF)));
                assert(rvfi_rd_addr == 0 && rvfi_rd_wdata == 0);
                assert(rvfi_mem_rmask == 0 && rvfi_mem_wmask == 0);
                if (trapCauseW == 1) begin
                    assert(rvfi_insn == 0);
                    assert(rvfi_rs1_addr == 0 && rvfi_rs2_addr == 0);
                end else begin
                    assert(rvfi_insn == instrW);
                end
            end
`ifndef IRQ_HANDLER_LATENCY
            cover(rvfi_valid && rvfi_trap && trapCauseW == 1);
            cover(rvfi_valid && rvfi_trap && trapCauseW == 7);
            cover(trapW && interruptW);
            cover(rvfi_valid && rvfi_intr && !rvfi_trap);
            cover(rvfi_valid && rvfi_intr && rvfi_trap);
`endif
        end
    end

`ifdef IRQ_HANDLER_LATENCY
    reg measuringHandler = 0;
    reg [2:0] handlerCycles = 0;
    always @(posedge clk) begin
        if (f_past && active && trapW && interruptW) begin
            measuringHandler <= 1;
            handlerCycles <= 1;
        end else if (measuringHandler) begin
            if (validW) measuringHandler <= 0;
            handlerCycles <= handlerCycles + 1;
        end
        if (measuringHandler) begin
            assume(active && !faultM && !(validE && (exceptionE || irqRequestE)));
            assert(handlerCycles <= 3);
            if (validW) assert(rvfi_valid && rvfi_intr && !rvfi_trap);
            cover(validW && handlerCycles == 3);
        end
    end
`endif
