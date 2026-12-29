`ifdef REAL_IMEM
    always @(posedge clk) begin
        if (f_past) begin
            if (SYNC_MEM) assert(pcF == $past(fetchAddress));
            if ($past(Reset)) assert(pcF == 0);
            else if ($past(WE_mem)) assert(pcF == $past(pcF) + 4);
            if ($past(active && !stall && !faultM && !trapE && !redirect && !earlyRedirectD)) begin
                assert(validD);
                assert(pcD == $past(pcF));
                if ($past(pcF) < MEMORY_BYTES) assert(instrD == $past(instrF));
                assert(fetchFaultD == ($past(pcF) >= MEMORY_BYTES));
            end
            if ($past(active && validD && !stall && !faultM && !trapE && !redirect)) begin
                assert(validE && pcE == $past(pcD));
                assert(fetchFaultE == ($past(pcD) >= MEMORY_BYTES));
                if ($past(pcD) < MEMORY_BYTES) assert(instrE == $past(instrD));
            end
            assert(pcF[1:0] == 0);
            if (validD) begin
                assert(pcD[1:0] == 0);
                assert(fetchFaultD == (pcD >= MEMORY_BYTES));
            end
            if (validE) begin
                assert(pcE[1:0] == 0);
                assert(fetchFaultE == (pcE >= MEMORY_BYTES));
            end
            cover($past(WE_mem && !Reset && pcF == 0) && Reset && !WE_mem);
        end
    end
`endif
