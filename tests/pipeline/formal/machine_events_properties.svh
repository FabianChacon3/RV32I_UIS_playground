`ifdef MACHINE_EVENTS
    wire [31:0] committedStatus, committedEnable, committedVector;
    wire [31:0] committedEpc, committedCause, committedTval;

    function [31:0] olderCsrValue;
        input [11:0] address;
        input [31:0] committed;
        begin
            olderCsrValue = committed;
            if (observedCsrWrite && csrAddrW == address) olderCsrValue = csrDataW;
            if (validM && csrWriteM && csrAddrM == address) olderCsrValue = csrDataM;
        end
    endfunction
    wire [31:0] effectiveStatus = olderCsrValue(12'h300,committedStatus);
    wire [31:0] effectiveEnable = olderCsrValue(12'h304,committedEnable);
    wire [31:0] expectedVector = olderCsrValue(12'h305,committedVector) & 32'hfffffffc;
    wire [31:0] expectedReturn = olderCsrValue(12'h341,committedEpc) & 32'hfffffffc;
    wire extEligible = irqExternal && effectiveEnable[11];
    wire softEligible = irqSoftware && effectiveEnable[3];
    wire timerEligible = irqTimer && effectiveEnable[7];
    wire expectedIrq = effectiveStatus[3] && (extEligible || softEligible || timerEligible);
    wire [3:0] expectedIrqCause = extEligible ? 4'd11 : softEligible ? 4'd3 : 4'd7;

    function [1:0] region;
        input [32:0] address;
        begin
            if (address >= 33'h400 && address < 33'h800) region = 2;
            else if (address < MEMORY_BYTES) region = 1;
            else region = 0;
        end
    endfunction
    reg expectedFaultM;
    reg [31:0] firstBadAddress;
    reg [32:0] testByte;
    integer byteCount, offset;
    wire memoryOperationM = instrM[6:0] == 7'h03 || instrM[6:0] == 7'h23;
    wire storeOperationM = instrM[6:0] == 7'h23;
    always @* begin
        case (instrM[14:12])
            0,4: byteCount = 1;
            1,5: byteCount = 2;
            default: byteCount = 4;
        endcase
        expectedFaultM = 0;
        firstBadAddress = 0;
        testByte = 0;
        for (offset = 0; offset < 4; offset = offset + 1) begin
            testByte = {1'b0,aluM} + offset;
            if (offset < byteCount && !expectedFaultM &&
                (region(testByte) == 0 || region(testByte) != region({1'b0,aluM}))) begin
                expectedFaultM = 1;
                firstBadAddress = testByte[31:0];
            end
        end
    end
    wire memoryFaultExpected = active && validM && memoryOperationM && expectedFaultM;
    wire storeExpected = active && validM && storeOperationM && !expectedFaultM;

    // The core implements RV32I and the listed machine CSRs. Other SYSTEM
    // encodings and extensions are illegal in this configuration.
    function supportedCsr;
        input [11:0] address;
        begin
            case (address)
                12'h300,12'h304,12'h305,12'h341,12'h342,12'h343,12'h344: supportedCsr = 1;
                default: supportedCsr = 0;
            endcase
        end
    endfunction
    function legalInstruction;
        input [31:0] word;
        reg [2:0] funct3;
        reg [6:0] funct7;
        begin
            funct3 = word[14:12];
            funct7 = word[31:25];
            case (word[6:0])
                7'h33: legalInstruction = (funct7 == 0) ||
                        (funct7 == 7'h20 && (funct3 == 0 || funct3 == 5));
                7'h13: legalInstruction = (funct3 != 1 && funct3 != 5) ||
                        funct7 == 0 || (funct3 == 5 && funct7 == 7'h20);
                7'h03: legalInstruction = (funct3 == 0 || funct3 == 1 || funct3 == 2 || funct3 == 4 || funct3 == 5);
                7'h23: legalInstruction = (funct3 == 0 || funct3 == 1 || funct3 == 2);
                7'h63: legalInstruction = (funct3 == 0 || funct3 == 1 || funct3 >= 4);
                7'h67,7'h0f: legalInstruction = funct3 == 0;
                7'h17,7'h37,7'h6f: legalInstruction = 1;
                7'h73: legalInstruction = word == 32'h00000073 || word == 32'h00100073 || word == 32'h30200073 ||
                        (supportedCsr(word[31:20]) && (funct3 == 1 || funct3 == 2 || funct3 == 3 || funct3 >= 5));
                default: legalInstruction = 0;
            endcase
        end
    endfunction

    reg expectedTransfer;
    reg [31:0] expectedTarget;
    always @* begin
        expectedTransfer = 0;
        expectedTarget = pcE + 4;
        case (instrE[6:0])
            7'h63: begin
                case (instrE[14:12])
                    0: expectedTransfer = srcA == srcBreg;
                    1: expectedTransfer = srcA != srcBreg;
                    4: expectedTransfer = $signed(srcA) < $signed(srcBreg);
                    5: expectedTransfer = $signed(srcA) >= $signed(srcBreg);
                    6: expectedTransfer = srcA < srcBreg;
                    7: expectedTransfer = srcA >= srcBreg;
                    default: expectedTransfer = 0;
                endcase
                expectedTarget = pcE + {{19{instrE[31]}},instrE[31],instrE[7],instrE[30:25],instrE[11:8],1'b0};
            end
            7'h6f: begin
                expectedTransfer = 1;
                expectedTarget = pcE + {{11{instrE[31]}},instrE[31],instrE[19:12],instrE[20],instrE[30:21],1'b0};
            end
            7'h67: begin
                expectedTransfer = 1;
                expectedTarget = (srcA + {{20{instrE[31]}},instrE[31:20]}) & 32'hfffffffe;
            end
            7'h73: if (instrE == 32'h30200073) begin
                expectedTransfer = 1;
                expectedTarget = expectedReturn;
            end
        endcase
    end
    reg [3:0] synchronousCause;
    reg [31:0] synchronousValue;
    always @* begin
        synchronousCause = 8; // No synchronous exception.
        synchronousValue = 0;
        if ({1'b0,pcE} >= MEMORY_BYTES) begin
            synchronousCause = 1;
            synchronousValue = pcE;
        end else if (!legalInstruction(instrE)) begin
            synchronousCause = 2;
            synchronousValue = instrE;
        end else if (instrE == 32'h00000073) begin
            synchronousCause = 11;
        end else if (instrE == 32'h00100073) begin
            synchronousCause = 3;
            synchronousValue = pcE;
        end else if (expectedTransfer && expectedTarget[1:0] != 0) begin
            synchronousCause = 0;
            synchronousValue = expectedTarget;
        end
    end
    wire takeExpectedE = active && validE && !memoryFaultExpected && (synchronousCause != 8 || expectedIrq);
    wire expectedInterruptE = takeExpectedE && synchronousCause == 8;
    wire expectedRedirect = active && validE && !memoryFaultExpected && !takeExpectedE && expectedTransfer;

    reg eventM = 0, eventW = 0;
    reg eventInterruptM, eventInterruptW;
    reg [3:0] eventCauseM, eventCauseW;
    reg [31:0] eventPcM, eventPcW, eventValueM, eventValueW;
    always @(posedge clk) begin
        eventM <= takeExpectedE;
        eventInterruptM <= expectedInterruptE;
        eventCauseM <= expectedInterruptE ? expectedIrqCause : synchronousCause;
        eventValueM <= expectedInterruptE ? 0 : synchronousValue;
        eventPcM <= pcE;
        eventW <= active && (eventM || memoryFaultExpected);
        eventInterruptW <= !memoryFaultExpected && eventInterruptM;
        eventCauseW <= memoryFaultExpected ? (storeOperationM ? 4'd7 : 4'd5) : eventCauseM;
        eventPcW <= memoryFaultExpected ? pcM : eventPcM;
        eventValueW <= memoryFaultExpected ? firstBadAddress : eventValueM;

        if (f_past) begin
            assert(pcF[1:0] == 0);
            if (validD) begin
                assert(pcD[1:0] == 0);
                assert(fetchFaultD == ({1'b0,pcD} >= MEMORY_BYTES));
            end
            if (validE) assert(fetchFaultE == ({1'b0,pcE} >= MEMORY_BYTES));
            if (validM || trapM) assert(pcM[1:0] == 0);
            if (validW || trapW) assert(pcW[1:0] == 0);
            assert(!(validM && trapM));
            assert(faultM == memoryFaultExpected);
            assert(observedRamWrite == (storeExpected && region({1'b0,aluM}) == 1));
            assert(observedIoWrite == (storeExpected && region({1'b0,aluM}) == 2));
            if (memoryFaultExpected) assert(faultAddressM == firstBadAddress);
            if (active && validE) begin
                assert(pcE[1:0] == 0);
                assert(irqRequestE == expectedIrq);
                assert(trapE == takeExpectedE && interruptE == expectedInterruptE);
                if (!memoryFaultExpected) assert(redirect == expectedRedirect);
                if (expectedRedirect) assert(targetE == expectedTarget);
            end
            assert(trapM == eventM && trapW == eventW);
            if (eventM) begin
                assert(pcM == eventPcM && trapValueM == eventValueM);
                if (eventInterruptM) assert(trapCodeM == {2'b11,eventCauseM[3:2]});
                else assert(trapCodeM == eventCauseM);
            end
            if (eventW) begin
                assert(pcW == eventPcW && interruptW == eventInterruptW);
                assert(trapCauseW == eventCauseW && trapValueW == eventValueW);
                assert(!validW);
                assert(observedTrapWrite == active);
            end
            if ($past(active && eventW)) begin
                assert(committedEpc == $past(eventPcW));
                assert(committedCause == {$past(eventInterruptW),27'b0,$past(eventCauseW)});
                assert(committedTval == $past(eventValueW));
                assert(!committedStatus[3] && committedStatus[7] == $past(committedStatus[3]));
            end
            if ($past(memoryFaultExpected || takeExpectedE)) assert(pcF == $past(expectedVector));
            if ($past(observedIoWrite)) assert(READINGP1 == $past(storeM[6:0]));
            else assert(READINGP1 == $past(READINGP1));
            if (active && $past(active && validM && instrM[6:0] == 7'h03 && !faultM && ioM))
                assert(validW && resultW == {28'b0,$past(INPUTSP1)});

            cover(memoryFaultExpected && firstBadAddress == 32'h400 && storeOperationM);
            cover(memoryFaultExpected && firstBadAddress == 32'h800 && storeOperationM);
            cover(memoryFaultExpected && aluM < MEMORY_BYTES && firstBadAddress == MEMORY_BYTES && !storeOperationM);
            cover(memoryFaultExpected && aluM == 32'hffffffff && firstBadAddress == aluM);
            cover(memoryFaultExpected && validE && synchronousCause == 11 && expectedIrq);
            cover(takeExpectedE && synchronousCause == 11 && expectedIrq);
            cover(takeExpectedE && synchronousCause == 1);
            cover(active && validD && pcD >= MEMORY_BYTES && expectedRedirect);
            cover(expectedInterruptE && extEligible && softEligible && timerEligible);
            cover(expectedInterruptE && irqExternal && !effectiveEnable[11] && softEligible && timerEligible);
            cover(expectedInterruptE && timerEligible && !extEligible && !softEligible);
            cover(active && validE && expectedInterruptE && validM && csrWriteM && csrAddrM == 12'h300 && !committedStatus[3]);
            cover(active && validE && expectedInterruptE && validM && csrWriteM && csrAddrM == 12'h304 &&
                  committedEnable == 0);
            cover(active && validE && !expectedIrq && validM && csrWriteM && csrAddrM == 12'h300 &&
                  committedStatus[3] && (extEligible || softEligible || timerEligible));
            cover(expectedInterruptE && $past(active && validW && instrW == 32'h30200073) &&
                  $past(!effectiveStatus[3],3) &&
                  ((extEligible && $past(irqExternal) && $past(irqExternal,2) && $past(irqExternal,3)) ||
                   (!extEligible && softEligible && $past(irqSoftware) && $past(irqSoftware,2) && $past(irqSoftware,3)) ||
                   (!extEligible && !softEligible && timerEligible && $past(irqTimer) && $past(irqTimer,2) && $past(irqTimer,3))));
            cover(takeExpectedE && validM && csrWriteM && csrAddrM == 12'h305 &&
                  validW && csrWriteW && csrAddrW == 12'h305 && csrDataM != csrDataW);
        end
    end
`endif
