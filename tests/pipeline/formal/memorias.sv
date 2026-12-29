// Arbitrary read responses overapproximate all RAM contents. These tasks prove
// control safety. Coherence and instruction semantics require separate tasks.
`ifndef REAL_IMEM
module Instruction_memory #(parameter N = 16, SYNC_READ = 0, LOADER_COLLISION = 0)(
    input clk, WE, input [31:0] A, WD, output [31:0] RD, input [31:0] RA, input LOADER_HIT
);
    (* anyseq *) reg [31:0] data;
    assign RD = data;
`ifdef COHERENT_IMEM
    // Only used in bounded tasks with the loader disabled. Keep every fetch
    // in the verification window so a repeated address yields the same word.
    localparam HISTORY = `IMEM_HISTORY;
    reg [HISTORY-1:0] fetched = 0;
    reg [31:0] addresses [0:HISTORY-1];
    reg [31:0] words [0:HISTORY-1];
    wire addressValid = A[1:0] == 0 && {1'b0,A} < (33'd1 << N);
    always @(posedge clk) begin
        if (fetched[HISTORY-1]) assert(0);
        fetched <= {fetched[HISTORY-2:0], addressValid};
        addresses[0] <= A;
        words[0] <= data;
    end
    for (genvar sample = 0; sample < HISTORY; sample = sample + 1) begin
        always @(posedge clk) begin
            if (addressValid && fetched[sample] && A == addresses[sample])
                assume(data == words[sample]);
        end
        if (sample > 0) begin
            always @(posedge clk) begin
                addresses[sample] <= addresses[sample-1];
                words[sample] <= words[sample-1];
            end
        end
    end
`endif
endmodule
`endif
`ifndef REAL_DATA_MEMORY
module Data_memory #(parameter N = 16, M = 32, SYNC_READ = 0)(
    input clk, WE, input [31:0] A, input [M-1:0] WD,
    output [M-1:0] RD, input [2:0] funct3, input [31:0] RA, input [2:0] RFUNCT3
);
    (* anyseq *) reg [M-1:0] data;
    assign RD = data;
endmodule
`endif
