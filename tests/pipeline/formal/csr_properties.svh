    reg f_past = 0;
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
