module irq_formal;
    (* anyseq *) reg globalEnable;
    (* anyseq *) reg [2:0] enabled, pending;
    wire request;
    wire [1:0] causeHigh;
    wire [3:0] cause = {causeHigh, 2'b11};
    Machine_Interrupts dut(.*);
    reg expected;
    reg [3:0] expectedCause;
    always @* begin
        expected = 0;
        expectedCause = 0;
        if (globalEnable) begin
            if (pending[2] && enabled[2]) begin expected = 1; expectedCause = 11; end
            else if (pending[0] && enabled[0]) begin expected = 1; expectedCause = 3; end
            else if (pending[1] && enabled[1]) begin expected = 1; expectedCause = 7; end
        end
        assert(request == expected);
        if (request) assert(cause == expectedCause);
        cover(request && cause == 11 && pending == 7 && enabled == 7);
        cover(request && cause == 3 && pending == 7 && enabled == 3);
        cover(request && cause == 7);
        cover(!request && pending == 7 && !globalEnable);
        cover(!request && pending == 7 && enabled == 0 && globalEnable);
    end
endmodule

module hazards_formal;
    (* anyseq *) reg [4:0] rs1D, rs2D, rs1E, rs2E, rdE, rdM, rdW;
    (* anyseq *) reg use_rs1D, use_rs2D, loadE, writeM, writeW;
    wire stall;
    wire [1:0] forwardA, forwardB;
    Hazard_Unit dut(.*);
    reg [1:0] expectedA, expectedB;
    reg dependency;
    always @* begin
        expectedA = 0;
        expectedB = 0;
        if (writeW && rdW != 0) begin
            if (rdW == rs1E) expectedA = 1;
            if (rdW == rs2E) expectedB = 1;
        end
        if (writeM && rdM != 0) begin
            if (rdM == rs1E) expectedA = 2;
            if (rdM == rs2E) expectedB = 2;
        end
        dependency = 0;
        if (loadE && rdE != 0) begin
            if (use_rs1D && rs1D == rdE) dependency = 1;
            if (use_rs2D && rs2D == rdE) dependency = 1;
        end
        assert(forwardA == expectedA);
        assert(forwardB == expectedB);
        assert(stall == dependency);
        cover(writeM && writeW && rdM == rdW && rdM == rs1E && rdM != 0);
        cover(writeM && writeW && rdM == rdW && rdM == rs2E && rdM != 0);
        cover(stall && use_rs1D && !use_rs2D);
        cover(stall && use_rs2D && !use_rs1D);
        cover(loadE && rdE == 0 && !stall);
        cover(loadE && rs1D == rdE && !use_rs1D && !use_rs2D && !stall);
    end
endmodule
