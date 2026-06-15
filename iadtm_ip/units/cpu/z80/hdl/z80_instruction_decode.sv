//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_instruction_decode.sv
//  Module:      z80_instruction_decode
//  Description:
//      Phase-1 instruction decode for the Z80 scaffold. This module classifies
//      a starter opcode subset and returns execution class, operand fetch needs,
//      and decode-next-state control.
//---------------------------------------------------------------------------------------
`default_nettype none
module z80_instruction_decode (
    input  wire [7:0] i_opcode,
    input  wire [7:0] i_prefix,
    output logic [4:0] o_exec,
    output logic [2:0] o_dst_sel,
    output logic [2:0] o_src_sel,
    output logic [1:0] o_op_bytes,
    output logic [3:0] o_next_state
);

    // Keep these encodings aligned with z80.sv typedef values.
    localparam logic [3:0] S_PREFIX    = 4'd1;
    localparam logic [3:0] S_EXEC      = 4'd3;
    localparam logic [3:0] S_MEM_RD    = 4'd4;
    localparam logic [3:0] S_MEM_WR    = 4'd5;
    localparam logic [3:0] S_OP_FETCH1 = 4'd9;

    localparam logic [4:0] X_NOP          = 5'd0;
    localparam logic [4:0] X_HALT         = 5'd1;
    localparam logic [4:0] X_LD_R_R       = 5'd2;
    localparam logic [4:0] X_LD_R_IMM8    = 5'd3;
    localparam logic [4:0] X_ADD_A_R      = 5'd4;
    localparam logic [4:0] X_SUB_R        = 5'd5;
    localparam logic [4:0] X_AND_R        = 5'd6;
    localparam logic [4:0] X_XOR_R        = 5'd7;
    localparam logic [4:0] X_OR_R         = 5'd8;
    localparam logic [4:0] X_CP_R         = 5'd9;
    localparam logic [4:0] X_INC_R        = 5'd10;
    localparam logic [4:0] X_DEC_R        = 5'd11;
    localparam logic [4:0] X_JP           = 5'd12;
    localparam logic [4:0] X_JR           = 5'd13;
    localparam logic [4:0] X_LD_A_MEM_HL  = 5'd14;
    localparam logic [4:0] X_LD_MEM_HL_A  = 5'd15;
    localparam logic [4:0] X_ADD_A_IMM8   = 5'd16;
    localparam logic [4:0] X_SUB_IMM8     = 5'd17;
    localparam logic [4:0] X_AND_IMM8     = 5'd18;
    localparam logic [4:0] X_XOR_IMM8     = 5'd19;
    localparam logic [4:0] X_OR_IMM8      = 5'd20;
    localparam logic [4:0] X_CP_IMM8      = 5'd21;
    localparam logic [4:0] X_LD_MEM_HL_IMM8 = 5'd22;

    logic w_is_prefix_opcode;

    assign w_is_prefix_opcode = (i_opcode == 8'hDD) || (i_opcode == 8'hFD) ||
                                (i_opcode == 8'hED) || (i_opcode == 8'hCB);

    always @* begin
        o_exec = X_NOP;
        o_op_bytes = 2'd0;
        o_dst_sel = i_opcode[5:3];
        o_src_sel = i_opcode[2:0];
        o_next_state = S_EXEC;

        // Prefix bytes chain until non-prefix opcode arrives.
        if (w_is_prefix_opcode) begin
            o_next_state = S_PREFIX;
        end else if (i_opcode == 8'h00) begin
            o_exec = X_NOP;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h76) begin
            o_exec = X_HALT;
            o_next_state = S_EXEC;
        end else if ((i_opcode[7:6] == 2'b01) && (i_opcode != 8'h76) &&
                     (i_opcode[5:3] != 3'd6) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_LD_R_R;
            o_next_state = S_EXEC;
        end else if ((i_opcode == 8'h3E) || (i_opcode == 8'h06) || (i_opcode == 8'h0E) ||
                     (i_opcode == 8'h16) || (i_opcode == 8'h1E) || (i_opcode == 8'h26) ||
                     (i_opcode == 8'h2E)) begin
            o_exec = X_LD_R_IMM8;
            o_op_bytes = 2'd1;
            o_dst_sel = i_opcode[5:3];
            o_next_state = S_OP_FETCH1;
        end else if ((i_opcode >= 8'h80) && (i_opcode <= 8'h87) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_ADD_A_R;
            o_next_state = S_EXEC;
        end else if ((i_opcode >= 8'h90) && (i_opcode <= 8'h97) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_SUB_R;
            o_next_state = S_EXEC;
        end else if ((i_opcode >= 8'hA0) && (i_opcode <= 8'hA7) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_AND_R;
            o_next_state = S_EXEC;
        end else if ((i_opcode >= 8'hA8) && (i_opcode <= 8'hAF) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_XOR_R;
            o_next_state = S_EXEC;
        end else if ((i_opcode >= 8'hB0) && (i_opcode <= 8'hB7) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_OR_R;
            o_next_state = S_EXEC;
        end else if ((i_opcode >= 8'hB8) && (i_opcode <= 8'hBF) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_CP_R;
            o_next_state = S_EXEC;
        end else if ((i_opcode == 8'h04) || (i_opcode == 8'h0C) || (i_opcode == 8'h14) ||
                     (i_opcode == 8'h1C) || (i_opcode == 8'h24) || (i_opcode == 8'h2C) ||
                     (i_opcode == 8'h3C)) begin
            o_exec = X_INC_R;
            o_dst_sel = i_opcode[5:3];
            o_next_state = S_EXEC;
        end else if ((i_opcode == 8'h05) || (i_opcode == 8'h0D) || (i_opcode == 8'h15) ||
                     (i_opcode == 8'h1D) || (i_opcode == 8'h25) || (i_opcode == 8'h2D) ||
                     (i_opcode == 8'h3D)) begin
            o_exec = X_DEC_R;
            o_dst_sel = i_opcode[5:3];
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'hC3) begin
            o_exec = X_JP;
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'h18) begin
            o_exec = X_JR;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hC6) begin
            o_exec = X_ADD_A_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hD6) begin
            o_exec = X_SUB_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hE6) begin
            o_exec = X_AND_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hEE) begin
            o_exec = X_XOR_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hF6) begin
            o_exec = X_OR_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hFE) begin
            o_exec = X_CP_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'h36) begin
            o_exec = X_LD_MEM_HL_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'h7E) begin
            o_exec = X_LD_A_MEM_HL;
            o_next_state = S_MEM_RD;
        end else if (i_opcode == 8'h77) begin
            o_exec = X_LD_MEM_HL_A;
            o_next_state = S_MEM_WR;
        end

        // For Phase-1, prefixed families default to NOP-equivalent behavior.
        if ((i_prefix == 8'hCB) || (i_prefix == 8'hED) || (i_prefix == 8'hDD) || (i_prefix == 8'hFD)) begin
            if (!w_is_prefix_opcode &&
                (o_exec == X_NOP) &&
                (i_opcode != 8'h00) &&
                (i_opcode != 8'h76)) begin
                o_exec = X_NOP;
                o_next_state = S_EXEC;
            end
        end
    end

endmodule : z80_instruction_decode
`default_nettype wire
