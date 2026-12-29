`timescale 1ns / 1ps

module tb_ibex_config #(parameter bit WB = 0) (
    input logic clk, rst_n,
    output bit done
);
    import ibex_pkg::*;

    localparam logic [31:0] BOOT_PC = 32'he080;
    localparam logic [31:0] BOOT_JAL = 32'hf81f106f; // jal x0,0 from BOOT_PC
    logic [31:0] imem [0:16383], dmem [0:16383];
    string image;
    string stem = WB ? "ibex3" : "ibex2";
    integer trace_file, cycle_file;

    logic instr_req, instr_rvalid, instr_err;
    logic [31:0] instr_addr, instr_rdata;
    logic data_req, data_rvalid, data_err, data_we;
    logic [3:0] data_be;
    logic [31:0] data_addr, data_wdata, data_rdata;
    logic rvfi_valid, rvfi_trap;
    logic [63:0] rvfi_order;
    logic [31:0] insn, pc, next_pc, rd_value, mem_addr, mem_wdata;
    logic [4:0] rd;
    logic [3:0] rmask, wmask;

`ifdef IBEX_FPGA_RF
    localparam regfile_e RF = RegFileFPGA;
`else
    localparam regfile_e RF = RegFileFF;
`endif
    ibex_top #(.WritebackStage(WB), .BranchTargetALU(1'b1), .RV32M(RV32MNone), .RegFile(RF)) dut (
        .clk_i(clk), .rst_ni(rst_n), .test_en_i(1'b0), .ram_cfg_i('0),
        .hart_id_i('0), .boot_addr_i(32'he000), .fetch_enable_i(IbexMuBiOn),
        .instr_req_o(instr_req), .instr_gnt_i(instr_req), .instr_rvalid_i(instr_rvalid),
        .instr_addr_o(instr_addr), .instr_rdata_i(instr_rdata), .instr_err_i(instr_err),
        .instr_rdata_intg_i('0),
        .data_req_o(data_req), .data_gnt_i(data_req), .data_rvalid_i(data_rvalid),
        .data_we_o(data_we), .data_be_o(data_be), .data_addr_o(data_addr),
        .data_wdata_o(data_wdata), .data_rdata_i(data_rdata), .data_err_i(data_err),
        .data_rdata_intg_i('0),
        .irq_software_i(1'b0), .irq_timer_i(1'b0), .irq_external_i(1'b0), .irq_fast_i('0),
        .irq_nm_i(1'b0), .debug_req_i(1'b0), .scan_rst_ni(1'b1),
        .scramble_key_valid_i(1'b0), .scramble_key_i('0), .scramble_nonce_i('0),
        .rvfi_valid(rvfi_valid), .rvfi_order(rvfi_order), .rvfi_insn(insn), .rvfi_trap(rvfi_trap),
        .rvfi_rd_addr(rd), .rvfi_rd_wdata(rd_value), .rvfi_pc_rdata(pc), .rvfi_pc_wdata(next_pc),
        .rvfi_mem_addr(mem_addr), .rvfi_mem_rmask(rmask), .rvfi_mem_wmask(wmask),
        .rvfi_mem_wdata(mem_wdata)
    );

    initial begin
        if (!$value$plusargs("image=%s", image)) $fatal(1, "Missing +image");
        $readmemh(image, imem);
        $readmemh(image, dmem);
        imem[BOOT_PC >> 2] = BOOT_JAL;
        trace_file = $fopen({stem, ".csv"}, "w");
        cycle_file = $fopen({stem, "_cycles.csv"}, "w");
        if (trace_file == 0 || cycle_file == 0) $fatal(1, "Could not open Ibex traces");
        $fdisplay(trace_file, "pc,insn,next_pc,rd,rd_value,mem_kind,mem_addr,mem_size,mem_value");
        $fdisplay(cycle_file, "cycle,load_hazard,memory_wait,branch_wait,rvfi_next_pc,rvfi_rmask,rvfi_wmask");
    end

    // Ibex is granted requests immediately and receives a response one cycle later.
    always @(posedge clk) begin
        instr_rvalid <= rst_n && instr_req;
        data_rvalid <= rst_n && data_req;
        if (rst_n && instr_req) begin
            instr_err <= instr_addr >= 32'h10000 || instr_addr[1:0] != 0;
            instr_rdata <= imem[instr_addr[15:2]];
        end
        if (rst_n && data_req) begin
            data_err <= data_addr >= 32'h10000 || data_addr[1:0] != 0;
            data_rdata <= dmem[data_addr[15:2]];
            if (data_we && data_addr < 32'h10000)
                for (int lane = 0; lane < 4; lane++)
                    if (data_be[lane]) dmem[data_addr[15:2]][8*lane +: 8] <= data_wdata[8*lane +: 8];
        end
    end

    int cycle = 0, retired = 0, load_hazard = 0, memory_wait = 0, branch_wait = 0;
    bit boot_seen;
    logic [31:0] expected_pc;
    always @(posedge clk) begin : observe
        int kind, size;
        logic [31:0] store_value, architectural_next_pc;
        if (rst_n && !done) begin
            cycle++;
            load_hazard += int'(dut.u_ibex_core.id_stage_i.stall_ld_hz);
            memory_wait += int'(dut.u_ibex_core.id_stage_i.stall_mem);
            branch_wait += int'(dut.u_ibex_core.id_stage_i.stall_branch);
            if (rvfi_valid) begin
                if (rvfi_trap) $fatal(1, "%s trap pc=%08h insn=%08h", stem, pc, insn);
                if (!boot_seen) begin
                    // Ibex v2.1 increments the RVFI order before reporting its first retirement.
                    if (pc != BOOT_PC || insn != BOOT_JAL || next_pc != 0 || rvfi_order != 1)
                        $fatal(1, "%s invalid reset trampoline pc=%08h next=%08h order=%0d",
                               stem, pc, next_pc, rvfi_order);
                    boot_seen = 1;
                    expected_pc = 0;
                end else begin
                    retired++;
                    if (rvfi_order != 64'(retired) + 1) $fatal(1, "%s RVFI order gap", stem);
                    // Ibex reports the raw target from EX. IF clears JALR bit 0.
                    architectural_next_pc = insn[6:0] == 7'h67 ? {next_pc[31:1], 1'b0} : next_pc;
                    if (pc != expected_pc)
                        $fatal(1, "%s retired at %08h instead of %08h", stem, pc, expected_pc);
                    expected_pc = architectural_next_pc;
                    // In this release rmask carries the decoded width even on non-memory opcodes.
                    kind = insn[6:0] == 7'h23 ? 2 : insn[6:0] == 7'h03 ? 1 : 0;
                    size = kind == 2 ? $countones(wmask) : kind == 1 ? $countones(rmask) : 0;
                    case (size)
                        1: store_value = {24'b0, mem_wdata[7:0]};
                        2: store_value = {16'b0, mem_wdata[15:0]};
                        default: store_value = mem_wdata;
                    endcase
                    $fdisplay(trace_file, "%08h,%08h,%08h,%0d,%08h,%0d,%08h,%0d,%08h",
                              pc, insn, architectural_next_pc, rd, rd == 0 ? 32'b0 : rd_value,
                              kind, kind == 0 ? 32'b0 : mem_addr, size, kind == 2 ? store_value : 32'b0);
                    $fdisplay(cycle_file, "%0d,%0d,%0d,%0d,%08h,%h,%h",
                              cycle, load_hazard, memory_wait, branch_wait, next_pc, rmask, wmask);
                    if (kind == 2 && mem_addr == 32'hf000) begin
                        if (size != 4 || store_value != 1 || dmem[32'hf000 >> 2] != 1)
                            $fatal(1, "%s invalid tohost=%08h", stem, store_value);
                        $display("IBEX_PASS %s retired=%0d cycles=%0d", stem, retired, cycle);
                        $fclose(trace_file);
                        $fclose(cycle_file);
                        done = 1;
                    end
                end
            end
        end
    end
endmodule

module tb_ibex;
    bit clk = 0, rst_n = 0;
    wire done2, done3;
    always #5 clk = ~clk;

    tb_ibex_config #(.WB(0)) ibex2(clk, rst_n, done2);
    tb_ibex_config #(.WB(1)) ibex3(clk, rst_n, done3);

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1;
        wait (done2 && done3);
        @(negedge clk);
        $finish;
    end

    initial begin
        #250000;
        $fatal(1, "Ibex simulation timeout");
    end
endmodule
