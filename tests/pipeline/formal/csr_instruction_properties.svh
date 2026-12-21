`ifdef CSR_INSTRUCTIONS
    function [31:0] expectedCsrData;
        input [2:0] operation;
        input [31:0] oldValue, registerValue;
        input [4:0] immediate;
        reg [31:0] operand;
        begin
            operand = operation[2] ? {27'b0,immediate} : registerValue;
            case (operation)
                3'b001, 3'b101: expectedCsrData = operand;
                3'b010, 3'b110: expectedCsrData = oldValue | operand;
                3'b011, 3'b111: expectedCsrData = oldValue & ~operand;
                default: expectedCsrData = 0;
            endcase
        end
    endfunction

    wire csrExecute = active && validE && !faultM && !trapE && instrE[6:0] == 7'h73;
    wire csrOperation = csrExecute && (funct3E[1:0] != 0);
    wire returnOperation = csrExecute && (instrE == 32'h30200073);
    wire fenceExecute = active && validE && !faultM && !fetchFaultE &&
                        !irqRequestE && instrE[6:0] == 7'h0f && funct3E == 0;
    wire callOrBreak = active && validE && !faultM && !fetchFaultE &&
                       (instrE == 32'h00000073 || instrE == 32'h00100073);
    reg csrExpectedM = 0, csrExpectedW = 0;
    reg returnExpectedM = 0, returnExpectedW = 0;
    reg [31:0] expectedDataM, expectedDataW, previousValueM, previousValueW;
    reg [11:0] expectedAddressM, expectedAddressW;
    reg [4:0] csrDestinationM, csrDestinationW;
    reg expectedWriteM, expectedWriteW;
    reg fenceM = 0, fenceW = 0;
    reg callOrBreakM = 0, callOrBreakW = 0;
    reg [3:0] expectedCauseM, expectedCauseW;
    reg [31:0] expectedValueM, expectedValueW;
    always @(posedge clk) begin
        csrExpectedM <= csrOperation;
        csrExpectedW <= active && csrExpectedM;
        returnExpectedM <= returnOperation;
        returnExpectedW <= active && returnExpectedM;
        expectedDataM <= returnOperation ? (csrReadE[7] ? 32'h88 : 32'h80) :
                         expectedCsrData(funct3E,csrReadE,srcA,instrE[19:15]);
        expectedDataW <= expectedDataM;
        previousValueM <= csrReadE;
        previousValueW <= previousValueM;
        csrDestinationM <= instrE[11:7];
        csrDestinationW <= csrDestinationM;
        expectedAddressM <= returnOperation ? 12'h300 : instrE[31:20];
        expectedAddressW <= expectedAddressM;
        expectedWriteM <= returnOperation || funct3E == 3'b001 || funct3E == 3'b101 || instrE[19:15] != 0;
        expectedWriteW <= expectedWriteM;
        fenceM <= fenceExecute;
        fenceW <= active && fenceM;
        callOrBreakM <= callOrBreak;
        callOrBreakW <= active && callOrBreakM;
        expectedCauseM <= instrE[20] ? 4'd3 : 4'd11;
        expectedCauseW <= expectedCauseM;
        expectedValueM <= instrE[20] ? pcE : 0;
        expectedValueW <= expectedValueM;
        if (f_past) begin
            if (returnOperation) begin
                assert(redirect && nextPcE == returnPcE);
                assert(!returnPcE[1:0]);
            end
            if (active && (csrExpectedW || returnExpectedW)) begin
                assert(validW && !trapW);
                assert(observedCsrWrite == expectedWriteW);
                if (expectedWriteW) begin
                    assert(csrAddrW == expectedAddressW);
                    assert(csrDataW == expectedDataW);
                end
                assert(observedRegWrite == (csrExpectedW && csrDestinationW != 0));
                if (observedRegWrite) begin
                    assert(rdW == csrDestinationW);
                    assert(resultW == previousValueW);
                end
            end
            if (fenceExecute) assert(!redirect && !trapE);
            if (active && fenceM) assert(validM && !observedRamWrite && !observedIoWrite);
            if (active && fenceW) assert(validW && !observedRegWrite && !observedCsrWrite && !trapW);
            if (callOrBreak) assert(trapE && !interruptE);
            if (active && callOrBreakW) begin
                assert(observedTrapWrite && !validW && !interruptW);
                assert(trapCauseW == expectedCauseW && trapValueW == expectedValueW);
                assert(!observedRegWrite && !observedCsrWrite);
            end
        end
    end

    for (genvar operation = 1; operation < 8; operation = operation + 1) begin
        if (operation != 4) begin
            always @(posedge clk)
                cover(f_past && csrOperation && funct3E == operation);
        end
    end
    always @(posedge clk) begin
        cover(f_past && returnOperation && validM && csrWriteM && csrAddrM == 12'h341);
        cover(f_past && active && returnExpectedW && observedCsrWrite && csrDataW == 32'h88);
        cover(f_past && fenceExecute && observedRamWrite);
        cover(f_past && active && callOrBreakW && trapCauseW == 11);
        cover(f_past && active && callOrBreakW && trapCauseW == 3);
    end
`endif
