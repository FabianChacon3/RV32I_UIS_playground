    reg [63:0] rvfi_index;
    reg [31:0] rvfi_aM, rvfi_bM, rvfi_aW, rvfi_bW, rvfi_storeW, rvfi_loadW;
    reg rvfi_handler;
    reg [31:0] rvfi_vectorM, rvfi_vectorW;
    reg rvfi_use1E, rvfi_use2E, rvfi_use1M, rvfi_use2M, rvfi_use1W, rvfi_use2W;
    wire rvfi_sync = trapW && !interruptW;
    assign rvfi_valid = active && (validW || rvfi_sync);
    assign rvfi_order = rvfi_index;
    wire rvfi_fetch_fault = rvfi_sync && trapCauseW == 1;
    wire rvfi_reads_operands = !rvfi_sync || (trapCauseW != 1 && trapCauseW != 2);
    assign rvfi_insn = rvfi_fetch_fault ? 0 : instrW;
    assign rvfi_trap = rvfi_sync;
    assign rvfi_halt = 0;
    assign rvfi_intr = rvfi_handler;
    assign rvfi_mode = 3;
    assign rvfi_ixl = 1;
    assign rvfi_rs1_addr = rvfi_use1W && rvfi_reads_operands ? instrW[19:15] : 0;
    assign rvfi_rs2_addr = rvfi_use2W && rvfi_reads_operands ? instrW[24:20] : 0;
    assign rvfi_rs1_rdata = rvfi_rs1_addr == 0 ? 0 : rvfi_aW;
    assign rvfi_rs2_rdata = rvfi_rs2_addr == 0 ? 0 : rvfi_bW;
    assign rvfi_rd_addr = writeback ? rdW : 0;
    assign rvfi_rd_wdata = writeback ? resultW : 0;
    assign rvfi_pc_rdata = pcW;
    assign rvfi_pc_wdata = rvfi_sync ? rvfi_vectorW : nextPcW;
    assign rvfi_mem_addr = addressW;
    wire [3:0] rvfi_mask = instrW[13:12] == 0 ? 1 : instrW[13:12] == 1 ? 3 : 15;
    assign rvfi_mem_rmask = validW && instrW[6:0] == 7'h03 ? rvfi_mask : 0;
    assign rvfi_mem_wmask = validW && memWriteW ? rvfi_mask : 0;
    assign rvfi_mem_wdata = rvfi_storeW;
    assign rvfi_mem_rdata = rvfi_loadW;
    always @(posedge clk) begin
        if (Reset || WE_mem) begin
            rvfi_index <= 0;
            rvfi_handler <= 0;
        end else begin
            if (rvfi_valid) begin
                rvfi_index <= rvfi_index + 1;
                rvfi_handler <= 0;
            end
            if (trapW) rvfi_handler <= 1;
            rvfi_vectorM <= trapVectorE;
            rvfi_vectorW <= faultM ? trapVectorE : rvfi_vectorM;
            rvfi_aM <= srcA;
            rvfi_bM <= srcBreg;
            rvfi_aW <= rvfi_aM;
            rvfi_bW <= rvfi_bM;
            rvfi_storeW <= storeM;
            rvfi_loadW <= loadDataM;
            rvfi_use1E <= use_rs1D;
            rvfi_use2E <= use_rs2D;
            rvfi_use1M <= rvfi_use1E;
            rvfi_use2M <= rvfi_use2E;
            rvfi_use1W <= rvfi_use1M;
            rvfi_use2W <= rvfi_use2M;
        end
    end
