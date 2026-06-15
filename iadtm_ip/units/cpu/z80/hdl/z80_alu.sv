//---------------------------------------------------------------------------------------
//  File:        z80_alu.sv
//  Module:      z80_alu
//  Description:
//      Phase-1 ALU/flag helper for Z80 scaffold execution classes.
//---------------------------------------------------------------------------------------
`default_nettype none
module z80_alu (
    input  wire [4:0] i_exec,
    input  wire [7:0] i_a,
    input  wire [7:0] i_src,
    input  wire [7:0] i_dst,
    input  wire [7:0] i_f,
    output logic [7:0] o_result,
    output logic [7:0] o_flags,
    output logic       o_write_a,
    output logic       o_write_flags
);

    localparam logic [4:0] X_ADD_A_R = 5'd4;
    localparam logic [4:0] X_SUB_R   = 5'd5;
    localparam logic [4:0] X_AND_R   = 5'd6;
    localparam logic [4:0] X_XOR_R   = 5'd7;
    localparam logic [4:0] X_OR_R    = 5'd8;
    localparam logic [4:0] X_CP_R    = 5'd9;
    localparam logic [4:0] X_INC_R   = 5'd10;
    localparam logic [4:0] X_DEC_R   = 5'd11;
    localparam logic [4:0] X_ADD_A_IMM8 = 5'd16;
    localparam logic [4:0] X_SUB_IMM8   = 5'd17;
    localparam logic [4:0] X_AND_IMM8   = 5'd18;
    localparam logic [4:0] X_XOR_IMM8   = 5'd19;
    localparam logic [4:0] X_OR_IMM8    = 5'd20;
    localparam logic [4:0] X_CP_IMM8    = 5'd21;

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

            X_INC_R, X_DEC_R: begin
                o_result = (i_exec == X_INC_R) ? (i_dst + 8'd1) : (i_dst - 8'd1);
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = (i_exec == X_INC_R) ? ((i_dst[3:0] + 4'd1) > 4'hF)
                                                 : (i_dst[3:0] == 4'h0);
                o_flags[3] = o_result[3];
                o_flags[2] = (i_exec == X_INC_R) ? (i_dst == 8'h7F)
                                                 : (i_dst == 8'h80);
                o_flags[1] = (i_exec == X_DEC_R);
                // Carry preserved on INC/DEC.
                o_flags[0] = i_f[0];
            end

            default: begin
            end
        endcase
    end

endmodule : z80_alu
`default_nettype wire
