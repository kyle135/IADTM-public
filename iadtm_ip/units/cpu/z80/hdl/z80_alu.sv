//---------------------------------------------------------------------------------------
//  File:        z80_alu.sv
//  Module:      z80_alu
//  Description:
//      Phase-1 ALU/flag helper for Z80 scaffold execution classes.
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;
module z80_alu (
    input  wire [5:0] i_exec,
    input  wire [7:0] i_a,
    input  wire [7:0] i_src,
    input  wire [7:0] i_dst,
    input  wire [7:0] i_f,
    output logic [7:0] o_result,
    output logic [7:0] o_flags,
    output logic       o_write_a,
    output logic       o_write_flags
);

    function automatic logic f_parity_even(input logic [7:0] value);
        f_parity_even = ~^value;
    endfunction

    logic [8:0] v_sum;
    logic [8:0] v_sub;

    always @* begin
        o_result = i_a;
        o_flags = i_f;
        o_write_a = 1'b0;
        o_write_flags = 1'b0;

        case (i_exec)
            X_ADD_A_R, X_ADD_A_IMM8: begin
                v_sum = {1'b0, i_a} + {1'b0, i_src};
                o_result = v_sum[7:0];
                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = ((i_a[3:0] + i_src[3:0]) > 4'hF);
                o_flags[3] = o_result[3];
                o_flags[2] = (~(i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]));
                o_flags[1] = 1'b0;
                o_flags[0] = v_sum[8];
            end

            X_SUB_R, X_CP_R, X_SUB_IMM8, X_CP_IMM8: begin
                v_sub = {1'b0, i_a} - {1'b0, i_src};
                o_result = v_sub[7:0];
                o_write_a = (i_exec == X_SUB_R) || (i_exec == X_SUB_IMM8);
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = (i_a[3:0] < i_src[3:0]);
                o_flags[3] = o_result[3];
                o_flags[2] = ((i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]));
                o_flags[1] = 1'b1;
                o_flags[0] = v_sub[8];
            end

            X_AND_R, X_XOR_R, X_OR_R, X_AND_IMM8, X_XOR_IMM8, X_OR_IMM8: begin
                if ((i_exec == X_AND_R) || (i_exec == X_AND_IMM8))
                    o_result = i_a & i_src;
                else if ((i_exec == X_XOR_R) || (i_exec == X_XOR_IMM8))
                    o_result = i_a ^ i_src;
                else
                    o_result = i_a | i_src;

                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = (i_exec == X_AND_R) || (i_exec == X_AND_IMM8);
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
                o_flags[0] = 1'b0;
            end

            X_INC_R, X_DEC_R, X_INC_MEM_HL, X_DEC_MEM_HL: begin
                o_result = ((i_exec == X_INC_R) || (i_exec == X_INC_MEM_HL)) ? (i_dst + 8'd1)
                                                                             : (i_dst - 8'd1);
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = ((i_exec == X_INC_R) || (i_exec == X_INC_MEM_HL)) ? ((i_dst[3:0] + 4'd1) > 4'hF)
                                                                                  : (i_dst[3:0] == 4'h0);
                o_flags[3] = o_result[3];
                o_flags[2] = ((i_exec == X_INC_R) || (i_exec == X_INC_MEM_HL)) ? (i_dst == 8'h7F)
                                                                                  : (i_dst == 8'h80);
                o_flags[1] = (i_exec == X_DEC_R) || (i_exec == X_DEC_MEM_HL);
                // Carry preserved on INC/DEC.
                o_flags[0] = i_f[0];
            end

            // 16-bit register operations (handled in writeback; ALU is pass-through)
            X_INC_RR, X_DEC_RR, X_LD_RR_IMM16, X_LD_SP_HL, X_ADD_HL_RR: begin
                o_result = i_dst;  // Pass through for now; writeback handles updates
                o_write_a = 1'b0;
                o_write_flags = 1'b0;
            end

            // Stack and control operations (handled in writeback/pc_control)
            X_PUSH_RR, X_POP_RR, X_CALL, X_RET: begin
                o_result = i_a;
                o_write_a = 1'b0;
                o_write_flags = 1'b0;
            end

            // Shift/Rotate operations (to be implemented)
            X_RLCA, X_RRCA, X_RLA, X_RRA: begin
                o_result = i_a;
                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                // Simplified: preserve flags for now
                o_flags = i_f;
            end

            // Register exchange and other ops (stubs)
            X_EX_DE_HL, X_EXX, X_RST, X_IN, X_OUT: begin
                o_result = i_a;
                o_write_a = 1'b0;
                o_write_flags = 1'b0;
            end

            default: begin
            end
        endcase
    end

endmodule : z80_alu
`default_nettype wire
