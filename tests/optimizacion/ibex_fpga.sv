// Synthesis wrapper for the pinned Ibex reference; memories remain external.
module ibex_fpga #(parameter bit WB = 0)(
    input logic clk, reset,
    input logic irqSoftware, irqTimer, irqExternal,
    input logic instr_gnt, instr_rvalid, instr_err,
    input logic [31:0] instr_rdata,
    output logic instr_req,
    output logic [31:0] instr_addr,
    input logic data_gnt, data_rvalid, data_err,
    input logic [31:0] data_rdata,
    output logic data_req, data_we,
    output logic [3:0] data_be,
    output logic [31:0] data_addr, data_wdata
);
    import ibex_pkg::*;
    ibex_top #(
        .WritebackStage(WB), .BranchTargetALU(1'b1),
        .RV32M(RV32MNone), .RV32B(RV32BNone), .RV32E(1'b0),
        .RegFile(RegFileFPGA), .PMPEnable(1'b0), .MHPMCounterNum(0),
        .ICache(1'b0), .BranchPredictor(1'b0), .DbgTriggerEn(1'b0),
        .SecureIbex(1'b0)
    ) dut(
        .clk_i(clk), .rst_ni(!reset), .test_en_i(1'b0), .ram_cfg_i('0),
        .hart_id_i('0), .boot_addr_i('0), .fetch_enable_i(IbexMuBiOn),
        .instr_req_o(instr_req), .instr_gnt_i(instr_gnt), .instr_rvalid_i(instr_rvalid),
        .instr_addr_o(instr_addr), .instr_rdata_i(instr_rdata), .instr_err_i(instr_err),
        .instr_rdata_intg_i('0),
        .data_req_o(data_req), .data_gnt_i(data_gnt), .data_rvalid_i(data_rvalid),
        .data_we_o(data_we), .data_be_o(data_be), .data_addr_o(data_addr),
        .data_wdata_o(data_wdata), .data_rdata_i(data_rdata), .data_err_i(data_err),
        .data_rdata_intg_i('0),
        .irq_software_i(irqSoftware), .irq_timer_i(irqTimer), .irq_external_i(irqExternal),
        .irq_fast_i('0), .irq_nm_i(1'b0), .debug_req_i(1'b0), .scan_rst_ni(1'b1),
        .scramble_key_valid_i(1'b0), .scramble_key_i('0), .scramble_nonce_i('0)
    );
endmodule
