    reg f_past = 0;
`ifdef CSR_INSTRUCTIONS
    function [31:0] visibleCsr;
        input [11:0] address;
        input [31:0] committed;
        input [31:0] mask;
        reg [31:0] value;
        begin
            value = committed;
            if (writeW && address == addrW) value = dataW;
            if (writeM && address == addrM) value = dataM;
            visibleCsr = value & mask;
        end
    endfunction
    always @(posedge clk) begin
        if (f_past) begin
            case (addrE)
                MSTATUS: assert(readE == (32'h1800 | visibleCsr(MSTATUS, mstatus, 32'h88)));
                MIE: assert(readE == visibleCsr(MIE, interrupt_bits(interruptEnable), 32'h888));
                MTVEC: assert(readE == visibleCsr(MTVEC, mtvec, 32'hfffffffc));
                MEPC: assert(readE == visibleCsr(MEPC, mepc, 32'hfffffffc));
                MCAUSE: assert(readE == visibleCsr(MCAUSE, mcause, 32'hffffffff));
                MTVAL: assert(readE == visibleCsr(MTVAL, mtval, 32'hffffffff));
                MIP: assert(readE == interrupt_bits(pendingInterrupts));
                default: assert(readE == 0);
            endcase
            assert(returnPcE == visibleCsr(MEPC, mepc, 32'hfffffffc));
            assert(vectorE == visibleCsr(MTVEC, mtvec, 32'hfffffffc));
            assert(globalInterruptE == ((visibleCsr(MSTATUS, mstatus, 32'h8)) != 0));
            if (!$past(reset)) begin
                if (!$past(trapW || (writeW && addrW == MSTATUS))) assert({mie,mpie} == $past({mie,mpie}));
                if (!$past(!trapW && writeW && addrW == MIE)) assert(interruptEnable == $past(interruptEnable));
                if (!$past(!trapW && writeW && addrW == MTVEC)) assert(mtvec == $past(mtvec));
                if (!$past(trapW || (writeW && addrW == MEPC))) assert(mepc == $past(mepc));
                if (!$past(trapW || (writeW && addrW == MCAUSE))) assert(mcause == $past(mcause));
                if (!$past(trapW || (writeW && addrW == MTVAL))) assert(mtval == $past(mtval));
            end
        end
    end
`endif
    always @(posedge clk) begin
        f_past <= 1;
        if (f_past) begin
            if ($past(reset)) begin
                assert(!mie && !mpie && interruptEnable == 0);
                assert(mtvec == 0 && mepc == 0 && mcause == 0 && mtval == 0);
            end else if ($past(trapW)) begin
                assert(mepc == ($past(pcW) & 32'hfffffffc));
                assert(mcause == {$past(interruptW),27'b0,$past(causeW)});
                assert(mtval == $past(valueW));
                assert(mpie == $past(mie) && !mie);
            end else if ($past(writeW)) begin
                case ($past(addrW))
                    MSTATUS: assert({mpie,mie} == {$past(dataW[7]),$past(dataW[3])});
                    MIE: assert(interruptEnable == {$past(dataW[11]),$past(dataW[7]),$past(dataW[3])});
                    MTVEC: assert(mtvec == ($past(dataW) & 32'hfffffffc));
                    MEPC: assert(mepc == ($past(dataW) & 32'hfffffffc));
                    MCAUSE: assert(mcause == $past(dataW));
                    MTVAL: assert(mtval == $past(dataW));
                endcase
            end
            if (addrE == MIP) assert(readE == interrupt_bits(pendingInterrupts));
`ifdef CSR_UNIT
            cover(trapW && writeW && addrW == MSTATUS);
            cover(writeM && writeW && addrM == MTVEC && addrW == MTVEC && dataM != dataW);
`endif
        end
    end
