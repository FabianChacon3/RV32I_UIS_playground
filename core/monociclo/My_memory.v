`timescale 1ns / 1ps

module My_memory #(
    parameter N = 10,         // tamaño de dirección
    parameter M = 8,
    parameter FILENAME = "",
    parameter SYNC_READ = 0,
    parameter LOADER_COLLISION = 0
)(
    input clk, WE,
    input [N-1:0] A,
    input [M-1:0] WD,
    output reg [M-1:0] RD,
    input [N-1:0] RA,
    input LOADER_HIT
);

    // Memoria
    reg [M-1:0] my_mem [0:(1<<N)-1];

    // Carga inicial del archivo
    initial begin
        if (FILENAME != "") begin
            $display("Cargando %s ...", FILENAME);
            $readmemh(FILENAME, my_mem);
        end
    end

    generate if (SYNC_READ) begin : synchronous
        reg [M-1:0] raw, forwarded;
        reg collision;
        always @(posedge clk) begin
            raw <= my_mem[RA];
            collision <= WE && (LOADER_COLLISION ? LOADER_HIT : A == RA);
            forwarded <= WD;
        end
        always @(*) RD = collision ? forwarded : raw;
    end else begin : asynchronous
        always @(*) RD = my_mem[A];
    end endgenerate

    // Escritura sincrónica
    always @(posedge clk) begin
        if (WE)
            my_mem[A] <= WD;
    end

endmodule 
