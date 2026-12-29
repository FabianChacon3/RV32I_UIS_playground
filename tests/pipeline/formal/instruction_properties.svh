`ifdef TRACK_INSTRUCTION
    // Choose one fetch occurrence, even if the same PC is executed again.
    (* anyseq *) reg chooseInstruction;
    reg chosen = 0;
    reg [31:0] chosenPc, chosenWord;
    reg [3:0] tag = 0, liveTag = 0; // D, E, M, W, from least to most significant
    reg trapTagM = 0, trapTagW = 0;
    reg completed = 0, stored = 0;
    reg [3:0] elapsed = 0;

    wire flushDecode = faultM || trapE || redirect;
    wire acceptFetch = active && !flushDecode && !stall && !earlyRedirectD;
    wire selectFetch = acceptFetch && chooseInstruction && !chosen;
    wire [6:0] selectedOpcode = chosenWord[6:0];
    wire selectedCsr = selectedOpcode == 7'h73 && chosenWord[13:12] != 0;
    wire writesRegister = selectedOpcode == 7'h03 || selectedOpcode == 7'h13 ||
                          selectedOpcode == 7'h17 || selectedOpcode == 7'h33 ||
                          selectedOpcode == 7'h37 || selectedOpcode == 7'h67 ||
                          selectedOpcode == 7'h6f || selectedCsr;
    wire writesCsr = chosenWord == 32'h30200073 ||
                     (selectedCsr && (chosenWord[13:12] == 1 || chosenWord[19:15] != 0));
    wire selectedStore = active && liveTag[2] && selectedOpcode == 7'h23 && f_span;

    always @(posedge clk) begin
        if (selectFetch) begin
            chosen <= 1;
            chosenPc <= pcF;
            chosenWord <= instrF;
        end
        if (!active) begin
            tag <= 0;
            liveTag <= 0;
            trapTagM <= 0;
            trapTagW <= 0;
        end else begin
            // The data registers can still carry the selected word after its valid bit is cleared.
            tag[3:1] <= tag[2:0];
            if (acceptFetch) tag[0] <= selectFetch;
            liveTag[0] <= selectFetch || (liveTag[0] && stall && !flushDecode);
            liveTag[1] <= liveTag[0] && !flushDecode && !stall;
            liveTag[2] <= liveTag[1] && !faultM && !trapE;
            liveTag[3] <= liveTag[2] && !faultM;
            trapTagM <= liveTag[1] && trapE && !faultM;
            trapTagW <= (trapTagM && !faultM) || (liveTag[2] && faultM);
        end
        if (active && (liveTag[3] || trapTagW)) completed <= 1;
        if (selectedStore) stored <= 1;
        if (active && (|liveTag || trapTagM || trapTagW))
            elapsed <= elapsed + 1;
        else
            elapsed <= 0;

        if (f_past) begin
            assert(!( |tag || completed || stored) || chosen);
            assert((liveTag & ~tag) == 0);
            assert(!trapTagM || tag[2]);
            assert(!trapTagW || tag[3]);
            assert($onehot0({liveTag,trapTagM,trapTagW}));
            if (completed) assert(!(|liveTag || trapTagM || trapTagW));
            if (stored) assert(liveTag[2:0] == 0 && !trapTagM);
            if (tag[0]) begin
                assert({pcD,instrD} == {chosenPc,chosenWord});
                assert(validD == liveTag[0]);
            end
            if (tag[1]) begin
                assert({pcE,instrE} == {chosenPc,chosenWord});
                assert(validE == liveTag[1]);
            end
            if (tag[2]) begin
                assert({pcM,instrM} == {chosenPc,chosenWord});
                assert(validM == liveTag[2]);
                assert(trapM == trapTagM);
                assert(observedRamWrite == (selectedStore && !ioM));
                assert(observedIoWrite == (selectedStore && ioM));
            end
            if (tag[3]) begin
                assert({pcW,instrW} == {chosenPc,chosenWord});
                assert(validW == liveTag[3]);
                assert(trapW == trapTagW);
                assert(observedRegWrite == (active && liveTag[3] && writesRegister && chosenWord[11:7] != 0));
                assert(observedCsrWrite == (active && liveTag[3] && writesCsr));
                assert(observedTrapWrite == (active && trapTagW));
            end

            assert(elapsed <= 6);
            if (active && (liveTag[3] || trapTagW)) assert(!completed);
            if (selectedStore) assert(!stored && !completed);

            cover(active && liveTag[0] && stall && !flushDecode);
            cover(active && liveTag[0] && redirect && selectedOpcode == 7'h23);
            cover(active && liveTag[1] && faultM && selectedCsr);
            cover(active && liveTag[1] && interruptE && writesRegister);
            cover(active && liveTag[2] && faultM && selectedOpcode == 7'h23);
            cover(active && trapTagW && !interruptW);
            cover(active && trapTagW && interruptW);
            cover(active && liveTag[3] && observedRegWrite);
            cover(active && liveTag[3] && observedCsrWrite);
            cover(observedRamWrite && selectedStore);
            cover(observedIoWrite && selectedStore);
            cover(Reset && liveTag[2] && selectedOpcode == 7'h23);
            cover(WE_mem && liveTag[3] && writesRegister);
            cover(Reset && liveTag[3] && stored && selectedOpcode == 7'h23);
            cover(acceptFetch && completed && pcF == chosenPc);
        end
    end
`endif
