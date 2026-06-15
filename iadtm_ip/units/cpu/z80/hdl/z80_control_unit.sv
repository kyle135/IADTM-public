//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_control_unit.sv
//  Module:      z80_control_unit
//  Description:
//      Phase-1 control sequencing for Z80 scaffold. Computes next-state and
//      next-latched control/context values.
//---------------------------------------------------------------------------------------
`default_nettype none
module z80_control_unit (
    input  wire [3:0] i_state,
    input  wire [4:0] i_exec,
    input  wire [7:0] i_ir,
    input  wire [7:0] i_prefix,
    input  wire [15:0] i_pc,
    input  wire [7:0] i_dat,
    input  wire [2:0] i_dst_sel,
    input  wire [2:0] i_src_sel,
    input  wire [1:0] i_op_bytes,
    input  wire        i_wait_stall,
    input  wire        i_busrq_request,
    input  wire        i_int_request,
    input  wire        i_nmi_request,
    input  wire [4:0]  i_dec_exec,
    input  wire [2:0]  i_dec_dst_sel,
    input  wire [2:0]  i_dec_src_sel,
    input  wire [1:0]  i_dec_op_bytes,
    input  wire [3:0]  i_dec_next_state,
    output logic [3:0] o_state_next,
    output logic [4:0] o_exec_next,
    output logic [7:0] o_ir_next,
    output logic [7:0] o_prefix_next,
    output logic [15:0] o_pc_next,
    output logic [2:0] o_dst_sel_next,
    output logic [2:0] o_src_sel_next,
    output logic [1:0] o_op_bytes_next
);

    localparam logic [3:0] S_FETCH     = 4'd0;
    localparam logic [3:0] S_PREFIX    = 4'd1;
    localparam logic [3:0] S_DECODE    = 4'd2;
    localparam logic [3:0] S_EXEC      = 4'd3;
    localparam logic [3:0] S_MEM_RD    = 4'd4;
    localparam logic [3:0] S_MEM_WR    = 4'd5;
    localparam logic [3:0] S_IO_RD     = 4'd6;
    localparam logic [3:0] S_IO_WR     = 4'd7;
    localparam logic [3:0] S_HALT      = 4'd8;
    localparam logic [3:0] S_OP_FETCH1 = 4'd9;
    localparam logic [3:0] S_OP_FETCH2 = 4'd10;

    localparam logic [4:0] X_HALT = 5'd1;
    localparam logic [4:0] X_LD_MEM_HL_IMM8 = 5'd22;

    logic w_is_prefix_opcode;

    assign w_is_prefix_opcode = (i_dat == 8'hDD) || (i_dat == 8'hFD) ||
                                (i_dat == 8'hED) || (i_dat == 8'hCB);

    always @* begin
        o_state_next = i_state;
        o_exec_next = i_exec;
        o_ir_next = i_ir;
        o_prefix_next = i_prefix;
        o_pc_next = i_pc;
        o_dst_sel_next = i_dst_sel;
        o_src_sel_next = i_src_sel;
        o_op_bytes_next = i_op_bytes;

        if (!i_busrq_request) begin
            unique case (i_state)
                S_FETCH: begin
                    if (!i_wait_stall) begin
                        o_ir_next = i_dat;
                        o_pc_next = i_pc + 16'd1;
                        if (w_is_prefix_opcode) begin
                            o_prefix_next = i_dat;
                            o_state_next = S_PREFIX;
                        end else begin
                            o_prefix_next = 8'h00;
                            o_state_next = S_DECODE;
                        end
                    end
                end

                S_PREFIX: begin
                    if (!i_wait_stall) begin
                        o_ir_next = i_dat;
                        o_pc_next = i_pc + 16'd1;
                        if (w_is_prefix_opcode) begin
                            o_prefix_next = i_dat;
                            o_state_next = S_PREFIX;
                        end else begin
                            o_prefix_next = 8'h00;
                            o_state_next = S_DECODE;
                        end
                    end
                end

                S_DECODE: begin
                    o_exec_next = i_dec_exec;
                    o_dst_sel_next = i_dec_dst_sel;
                    o_src_sel_next = i_dec_src_sel;
                    o_op_bytes_next = i_dec_op_bytes;
                    o_state_next = i_dec_next_state;
                end

                S_EXEC: begin
                    if (i_exec == X_HALT)
                        o_state_next = S_HALT;
                    else
                        o_state_next = S_FETCH;
                    o_prefix_next = 8'h00;
                end

                S_OP_FETCH1: begin
                    if (!i_wait_stall) begin
                        o_pc_next = i_pc + 16'd1;
                        if (i_op_bytes == 2'd2)
                            o_state_next = S_OP_FETCH2;
                        else if (i_exec == X_LD_MEM_HL_IMM8)
                            o_state_next = S_MEM_WR;
                        else
                            o_state_next = S_EXEC;
                    end
                end

                S_OP_FETCH2: begin
                    if (!i_wait_stall) begin
                        o_pc_next = i_pc + 16'd1;
                        o_state_next = S_EXEC;
                    end
                end

                S_MEM_RD: begin
                    if (!i_wait_stall)
                        o_state_next = S_FETCH;
                end

                S_MEM_WR: begin
                    if (!i_wait_stall)
                        o_state_next = S_FETCH;
                end

                S_IO_RD: begin
                    if (!i_wait_stall)
                        o_state_next = S_EXEC;
                end

                S_IO_WR: begin
                    if (!i_wait_stall)
                        o_state_next = S_EXEC;
                end

                S_HALT: begin
                    if (i_nmi_request || i_int_request) begin
                        o_prefix_next = 8'h00;
                        o_state_next = S_FETCH;
                    end
                end

                default: begin
                    o_state_next = S_FETCH;
                end
            endcase
        end
    end

endmodule : z80_control_unit
`default_nettype wire
