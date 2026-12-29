`timescale 1ns / 1ps
// Comparison system with the same memory capacities and external loader as UIS.
// The Ibex bus is granted immediately and receives one response per clock.
module ibex_system #(parameter WB = 1, parameter MEM_ADDR_BITS = 16)(
    input clk, WE_mem,
    input [31:0] WD_mem,
    input Reset,
    input [3:0] INPUTSP1,
    input irqSoftware, irqTimer, irqExternal,
    output reg [6:0] READINGP1
);
    localparam WORDS = 1 << (MEM_ADDR_BITS-2);
    localparam [31:0] BYTES = 32'd1 << MEM_ADDR_BITS;
    reg [31:0] imem [0:WORDS-1];
    reg [31:0] dmem [0:WORDS-1];
    reg [MEM_ADDR_BITS-3:0] loader_address;
    wire active = !Reset && !WE_mem;
    wire instr_req, data_req, data_we;
    wire [31:0] instr_addr, data_addr, data_wdata;
    wire [3:0] data_be;
    reg instr_rvalid, instr_err, data_rvalid, data_err, io_read;
    reg [31:0] instr_rdata, ram_read;
    reg [3:0] io_value;
    wire io = data_addr >= 32'h400 && data_addr < 32'h800;
    wire instr_gnt = active && instr_req;
    wire data_gnt = active && data_req;
    wire ram_write = data_gnt && data_we && !io && data_addr < BYTES;
    always @(posedge clk) begin
        if (Reset) loader_address <= 0;
        else if (WE_mem) loader_address <= loader_address + 1'b1;
        if (WE_mem) imem[loader_address] <= WD_mem;
        instr_rvalid <= instr_gnt;
        if (instr_gnt) begin
            instr_rdata <= imem[instr_addr[MEM_ADDR_BITS-1:2]];
            instr_err <= instr_addr >= BYTES || instr_addr[1:0] != 0;
        end
        data_rvalid <= data_gnt;
        if (data_gnt) begin
            ram_read <= dmem[data_addr[MEM_ADDR_BITS-1:2]];
            io_read <= io;
            io_value <= INPUTSP1;
            data_err <= !io && data_addr >= BYTES;
            if (io && data_we && data_be[0]) READINGP1 <= data_wdata[6:0];
        end
    end
    for (genvar lane = 0; lane < 4; lane = lane + 1) begin : write_byte
        always @(posedge clk)
            if (ram_write && data_be[lane])
                dmem[data_addr[MEM_ADDR_BITS-1:2]][8*lane +: 8] <= data_wdata[8*lane +: 8];
    end
    ibex_fpga #(.WB(WB)) cpu(
        .clk(clk), .reset(!active), .irqSoftware(irqSoftware), .irqTimer(irqTimer), .irqExternal(irqExternal),
        .instr_gnt(instr_gnt), .instr_rvalid(instr_rvalid), .instr_err(instr_err),
        .instr_rdata(instr_rdata), .instr_req(instr_req), .instr_addr(instr_addr),
        .data_gnt(data_gnt), .data_rvalid(data_rvalid), .data_err(data_err),
        .data_rdata(io_read ? {28'b0,io_value} : ram_read),
        .data_req(data_req), .data_we(data_we), .data_be(data_be),
        .data_addr(data_addr), .data_wdata(data_wdata)
    );
endmodule
