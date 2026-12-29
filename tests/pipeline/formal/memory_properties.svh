    (* anyconst *) reg [31:0] f_address;
    wire [31:0] f_word = {bank3[f_address[N-1:2]],bank2[f_address[N-1:2]],bank1[f_address[N-1:2]],bank0[f_address[N-1:2]]};
    reg f_known = 0;
    reg [7:0] f_value;
    integer f_j, f_bytes;
    always @* begin
        assume(f_address < (33'd1 << N));
        case (funct3)
            0: f_bytes = 1;
            1: f_bytes = 2;
            2: f_bytes = 4;
            default: f_bytes = 0;
        endcase
    end
    always @(posedge clk) begin
        if (f_known) begin
            assert(f_word[8*f_address[1:0] +: 8] == f_value);
            if ({1'b0,read_address} == {1'b0,f_address}) assert(b0 == f_value);
            if ({1'b0,read_address} + 1 == {1'b0,f_address}) assert(b1 == f_value);
            if ({1'b0,read_address} + 2 == {1'b0,f_address}) assert(b2 == f_value);
            if ({1'b0,read_address} + 3 == {1'b0,f_address}) assert(b3 == f_value);
`ifdef REAL_DATA_MEMORY
            // Sign/zero extension is specified by the instruction, independent of the stored byte.
            if (read_address == f_address) assert(RD[7:0] == f_value);
            if ({1'b0,read_address} + 1 == {1'b0,f_address} &&
                    (read_funct3 == 1 || read_funct3 == 5 || read_funct3 == 2))
                assert(RD[15:8] == f_value);
            if ({1'b0,read_address} + 2 == {1'b0,f_address} && read_funct3 == 2) assert(RD[23:16] == f_value);
            if ({1'b0,read_address} + 3 == {1'b0,f_address} && read_funct3 == 2) assert(RD[31:24] == f_value);
`endif
        end
`ifdef REAL_DATA_MEMORY
        if ({1'b0,read_address} < (33'd1 << N)) begin
            if (read_funct3 == 0) assert(RD == {{24{b0[7]}},b0});
            if (read_funct3 == 4) assert(RD == {24'b0,b0});
            if ({1'b0,read_address}+1 < (33'd1 << N)) begin
                if (read_funct3 == 1) assert(RD == {{16{b1[7]}},b1,b0});
                if (read_funct3 == 5) assert(RD == {16'b0,b1,b0});
            end
        end
`endif
        if (WE && f_bytes != 0 && {1'b0,A} + f_bytes <= (33'd1 << N)) begin
            for (f_j = 0; f_j < 4; f_j = f_j + 1) begin
                if (f_j < f_bytes && {1'b0,A} + f_j == {1'b0,f_address}) begin
                    f_known <= 1;
                    f_value <= WD[8*f_j +: 8];
                end
            end
        end
        cover(f_known && A == f_address && WE && funct3 == 0);
        if (SYNC_READ) cover(f_known && read_address == f_address && WE && RA == A);
    end
