    (* anyconst *) reg [31:0] f_address;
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
            assert(my_mem[f_address >> 2][8*f_address[1:0] +: 8] == f_value);
            if ({1'b0,A} == {1'b0,f_address}) assert(b0 == f_value);
            if ({1'b0,A} + 1 == {1'b0,f_address}) assert(b1 == f_value);
            if ({1'b0,A} + 2 == {1'b0,f_address}) assert(b2 == f_value);
            if ({1'b0,A} + 3 == {1'b0,f_address}) assert(b3 == f_value);
`ifdef REAL_DATA_MEMORY
            if (A == f_address) assert(RD[7:0] == f_value);
            if ({1'b0,A} + 1 == {1'b0,f_address} &&
                    (funct3 == 1 || funct3 == 5 || funct3 == 2))
                assert(RD[15:8] == f_value);
            if ({1'b0,A} + 2 == {1'b0,f_address} && funct3 == 2) assert(RD[23:16] == f_value);
            if ({1'b0,A} + 3 == {1'b0,f_address} && funct3 == 2) assert(RD[31:24] == f_value);
`endif
        end
        if (WE && f_bytes != 0 && {1'b0,A} + f_bytes <= (33'd1 << N)) begin
            for (f_j = 0; f_j < 4; f_j = f_j + 1) begin
                if (f_j < f_bytes && {1'b0,A} + f_j == {1'b0,f_address}) begin
                    f_known <= 1;
                    f_value <= WD[8*f_j +: 8];
                end
            end
        end
        cover(f_known && A == f_address && WE && funct3 == 0);
    end
