//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_alu.sv
//  Module:      mos_6502_alu
//  Description:
//      Lightweight behavioral 8-bit ALU for baseline CPU bring-up.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_alu
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 8                     // Datapath width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic [D-1:0] i_a,                   // ALU input A
    input  logic [D-1:0] i_b,                   // ALU input B
    input  logic         i_carry,               // Carry-in / borrow-not
    input  logic [3:0]   i_op,                  // ALU operation selector
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_y,                   // ALU result
    output logic         o_n,                   // Negative flag
    output logic         o_z,                   // Zero flag
    output logic         o_c,                   // Carry flag
    output logic         o_v                    // Overflow flag
);

    localparam logic [3:0] OP_PASS_A = 4'h0;
    localparam logic [3:0] OP_ADD    = 4'h1;
    localparam logic [3:0] OP_SUB    = 4'h2;
    localparam logic [3:0] OP_AND    = 4'h3;
    localparam logic [3:0] OP_OR     = 4'h4;
    localparam logic [3:0] OP_XOR    = 4'h5;
    localparam logic [3:0] OP_PASS_B = 4'h6;
    localparam logic [3:0] OP_CMP    = 4'h7;
    localparam logic [3:0] OP_ASL    = 4'h8;
    localparam logic [3:0] OP_LSR    = 4'h9;
    localparam logic [3:0] OP_ROL    = 4'hA;
    localparam logic [3:0] OP_ROR    = 4'hB;
    localparam logic [3:0] OP_INC    = 4'hC;
    localparam logic [3:0] OP_DEC    = 4'hD;

    logic [D:0] c_add_ext;
    logic [D:0] c_sub_ext;

    always @* begin : ALU_COMB
        c_add_ext = {1'b0, i_a} + {1'b0, i_b} + {{D{1'b0}}, i_carry};
        c_sub_ext = {1'b0, i_a} - {1'b0, i_b} - {{D{1'b0}}, ~i_carry};

        o_y = i_a;
        o_c = 1'b0;
        o_v = 1'b0;

        case (i_op)
            OP_PASS_A: begin
                o_y = i_a;
            end

            OP_ADD: begin
                o_y = c_add_ext[D-1:0];
                o_c = c_add_ext[D];
                o_v = (~(i_a[D-1] ^ i_b[D-1])) & (i_a[D-1] ^ c_add_ext[D-1]);
            end

            OP_SUB: begin
                o_y = c_sub_ext[D-1:0];
                o_c = ~c_sub_ext[D];
                o_v = (i_a[D-1] ^ i_b[D-1]) & (i_a[D-1] ^ c_sub_ext[D-1]);
            end

            OP_AND: begin
                o_y = i_a & i_b;
            end

            OP_OR: begin
                o_y = i_a | i_b;
            end

            OP_XOR: begin
                o_y = i_a ^ i_b;
            end

            OP_PASS_B: begin
                o_y = i_b;
            end

            OP_CMP: begin
                o_y = c_sub_ext[D-1:0];
                o_c = ~c_sub_ext[D];
            end

            OP_ASL: begin
                o_y = {i_a[D-2:0], 1'b0};
                o_c = i_a[D-1];
            end

            OP_LSR: begin
                o_y = {1'b0, i_a[D-1:1]};
                o_c = i_a[0];
            end

            OP_ROL: begin
                o_y = {i_a[D-2:0], i_carry};
                o_c = i_a[D-1];
            end

            OP_ROR: begin
                o_y = {i_carry, i_a[D-1:1]};
                o_c = i_a[0];
            end

            OP_INC: begin
                o_y = i_a + D'(1);
            end

            OP_DEC: begin
                o_y = i_a - D'(1);
            end

            default: begin
                o_y = i_a;
            end
        endcase
    end : ALU_COMB

    assign o_n = o_y[D-1];
    assign o_z = (o_y == '0);

endmodule : mos_6502_alu
`default_nettype wire
