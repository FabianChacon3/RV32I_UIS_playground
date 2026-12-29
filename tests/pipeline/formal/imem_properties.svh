    (* anyconst *) reg [N-3:0] chosenWordAddress;
    wire [31:0] chosenWord = {peek3,peek2,peek1,peek0};
    wire writeChosenWord = WE && A == { {(32-N){1'b0}}, chosenWordAddress, 2'b00 };
    reg [31:0] lastWrittenWord;
    reg knownWord = 0, imemPast = 0;
    always @(posedge clk) begin
        imemPast <= 1;
        if (writeChosenWord) begin
            knownWord <= 1;
            lastWrittenWord <= WD;
        end
        if (imemPast) begin
            if ($past(writeChosenWord)) assert(chosenWord == $past(WD));
            else assert(chosenWord == $past(chosenWord));
            if (knownWord) assert(chosenWord == lastWrittenWord);
            if ((SYNC_READ ? $past(RA) : A) == {{(32-N){1'b0}},chosenWordAddress,2'b00}) begin
                assert(RD == chosenWord);
                if (knownWord) assert(RD == lastWrittenWord);
            end
            cover(knownWord && (SYNC_READ ? $past(RA) : A) == {{(32-N){1'b0}},chosenWordAddress,2'b00} && !WE);
            cover(knownWord && WE && A >= (33'd1 << N) && A[N-1:2] == chosenWordAddress && A[1:0] == 0);
`ifndef REAL_IMEM
            // An unaligned loader address can only be supplied at the standalone memory port.
            cover(knownWord && WE && A < (33'd1 << N) && A[N-1:2] == chosenWordAddress && A[1:0] != 0);
`endif
        end
    end
