    // Compiled inside the real pipeline module only for formal verification.
    reg f_past = 0;
    reg [3:0] f_quiet = 0;
    always @(posedge clk) begin
        if (!active || validW || trapW)
            f_quiet <= 0;
        else
            f_quiet <= f_quiet + 1;
        if (f_past) assert(f_quiet <= 6);
    end
`ifdef IRQ_LATENCY
    reg [3:0] f_irq_age = 0;
    always @(posedge clk) begin
        if (f_past) begin
            assume(active);
            assume(!faultM && !(validE && exceptionE));
            if (!irqRequestE || interruptW)
                f_irq_age <= 0;
            else
                f_irq_age <= f_irq_age + 1;
            assert(f_irq_age <= 4);
            cover(interruptW && trapW && f_irq_age == 4);
        end
    end
`endif
    reg f_span;
    reg [32:0] f_byte;
    integer f_i, f_width;
    always @* begin
        f_span = 1;
        case (instrM[13:12])
            0: f_width = 1;
            1: f_width = 2;
            default: f_width = 4;
        endcase
        f_byte = 0;
        for (f_i = 0; f_i < 4; f_i = f_i + 1) begin
            if (f_i < f_width) begin
                f_byte = {1'b0, aluM} + f_i;
                if (aluM >= 32'h400 && aluM < 32'h800)
                    f_span = f_span && f_byte >= 33'h400 && f_byte < 33'h800;
                else
                    f_span = f_span && f_byte < MEMORY_BYTES &&
                             !(f_byte >= 33'h400 && f_byte < 33'h800);
            end
        end
    end
    always @(posedge clk) begin
        f_past <= 1;
        if (!f_past) assume(Reset);
        if (f_past) begin
            if ($past(Reset || WE_mem)) begin
                assert(!validD && !validE && !validM && !validW);
                assert(!trapM && !trapW);
            end
            if (Reset || WE_mem) begin
                assert(!storeEnable && !writeback);
            end
            if ($past(active) && !Reset && !WE_mem) begin
                if ($past(faultM)) begin
                    assert(!validD && !validE && !validM && !validW && trapW);
                    assert(pcF == $past(trapVectorE));
                    assert(pcW == $past(pcM));
                    assert(trapCauseW == ($past(memWriteM) ? 7 : 5));
                    assert(trapValueW == $past(faultAddressM));
                end
                if ($past(trapE)) begin
                    assert(!validD && !validE && !validM && trapM);
                    assert(pcF == $past(trapVectorE));
                end
                if ($past(redirect)) begin
                    assert(!validD && !validE);
                    assert(pcF == $past(targetE));
                end
                if ($past(stall && !faultM && !trapE && !redirect)) begin
                    assert(pcF == $past(pcF));
                    assert(pcD == $past(pcD));
                    assert(instrD == $past(instrD));
                    assert(validD == $past(validD));
                    assert(!validE);
                end
                assert(validW == $past(validM && !faultM));
            end
            if (active && validE && branchE && !decodeTrapE && !fetchFaultE)
                assert(branchTakenE == !zeroE);
            if (WE_mem && pcF < MEMORY_BYTES && pcF[1:0] == 0)
                assert((Reset && pcF == 0) == (pcF[MEM_ADDR_BITS-1:2] == fetchAddress[MEM_ADDR_BITS-1:2]));
            if (FAST_DMEM && active && validE && (resultSrcE == 1 || memWriteE) && !decodeTrapE && !fetchFaultE)
                assert(dataReadAddressE == aluE);
            if (EARLY_BRANCH) begin
                if (active && validE && earlyE && !trapE && !faultM)
                    assert(takenE && pcF == targetE);
                if ($past(earlyRedirectD)) begin
                    assert(validE && !validD && earlyE);
                    assert(pcF == $past(earlyTargetD));
                end
                cover(earlyRedirectD && branchD);
                cover(earlyRedirectD && opD == 7'h6f);
                cover(active && validE && earlyE && trapE);
                cover(active && validE && earlyE && faultM);
            end
            if (active && faultM) assert(!storeEnable && !redirect && !trapE);
            if (active && validM && (memWriteM || resultSrcM == 1)) begin
                assert(faultM == !f_span);
                if (!f_span) assert(!storeEnable);
            end
            if (active && trapE && exceptionE) assert(!interruptE);
            if (active && trapW) assert(!validW && !writeback);
            if (active) begin
                assert(raw1D == 0 || rs1D != 0);
                assert(raw2D == 0 || rs2D != 0);
            end
`ifndef IRQ_LATENCY
`ifndef IRQ_HANDLER_LATENCY
            cover(active && faultM && validE && exceptionE && irqRequestE);
            cover(active && faultM && validE && transferE);
            cover(active && redirect && validD && memWriteD);
            cover(active && stall);
            cover(active && interruptE);
            cover(active && trapW && interruptW);
            cover((Reset || WE_mem) && validM && memWriteM && validW && regWriteW);
`endif
`endif
        end
    end
