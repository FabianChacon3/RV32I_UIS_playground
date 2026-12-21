`ifdef REAL_DATA_MEMORY
    wire ramLoadM = active && validM && instrM[6:0] == 7'h03 && !faultM && !ioM;
    always @(posedge clk) begin
        if (f_past && $past(ramLoadM) && active) begin
            assert(validW);
            assert(resultW == $past(ramDataM));
        end
        cover(f_past && $past(observedRamWrite) && ramLoadM && aluM == $past(aluM));
    end
`endif
