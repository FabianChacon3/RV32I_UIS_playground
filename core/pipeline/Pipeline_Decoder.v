`timescale 1ns / 1ps

// Encoding checks specific to this core. The shared decoders still select the datapath.
module Pipeline_Decoder(
    input [31:0] instruction,
    input csrImplemented,
    output reg trap,
    output reg [3:0] cause,
    output reg csrAccess, mret,
    output reg useRs1, useRs2
);
    wire [6:0] opcode = instruction[6:0];
    wire [2:0] funct3 = instruction[14:12];
    wire [6:0] funct7 = instruction[31:25];

    always @(*) begin
        trap = 0;
        cause = 4'd2;
        csrAccess = 0;
        mret = 0;
        useRs1 = 0;
        useRs2 = 0;
        case (opcode)
            7'h33: begin // register ALU
                useRs1 = 1;
                useRs2 = 1;
                trap = funct7 != 0 && !(funct7 == 7'h20 && (funct3 == 0 || funct3 == 5));
            end
            7'h13: begin // immediate ALU
                useRs1 = 1;
                case (funct3)
                    3'd1: trap = funct7 != 0;
                    3'd5: trap = funct7 != 0 && funct7 != 7'h20;
                    default: trap = 0;
                endcase
            end
            7'h03: begin // load
                useRs1 = 1;
                trap = !(funct3 <= 2 || funct3 == 4 || funct3 == 5);
            end
            7'h23: begin // store
                useRs1 = 1;
                useRs2 = 1;
                trap = funct3 > 2;
            end
            7'h63: begin // conditional branch
                useRs1 = 1;
                useRs2 = 1;
                trap = funct3 == 2 || funct3 == 3;
            end
            7'h67: begin // JALR
                useRs1 = 1;
                trap = funct3 != 0;
            end
            7'h17, 7'h37, 7'h6f: trap = 0; // AUIPC, LUI, JAL
            7'h0f: trap = funct3 != 0;    // FENCE
            7'h73: begin
                case (instruction)
                    32'h00000073: begin // ECALL in M-mode
                        trap = 1;
                        cause = 4'd11;
                    end
                    32'h00100073: begin // EBREAK
                        trap = 1;
                        cause = 4'd3;
                    end
                    32'h30200073: mret = 1;
                    default: begin
                        csrAccess = csrImplemented && funct3[1:0] != 0;
                        useRs1 = csrAccess && !funct3[2];
                        trap = !csrAccess;
                    end
                endcase
            end
            default: trap = 1;
        endcase
    end
endmodule
