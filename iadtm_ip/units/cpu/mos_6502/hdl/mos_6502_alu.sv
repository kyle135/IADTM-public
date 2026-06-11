//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_alu.sv
//  Module:      mos_6502_alu
//  Description:
//      8-bit ALU for the MOS 6502 core.  Arithmetic and subtraction are
//      implemented using the fixed_point_add_subtract library module so the
//      same verified adder architecture is shared across the design.
//      Logical shifts (ASL/LSR) use the fixed_point_shift_rotate library.
//      Carry-in rotations (ROL/ROR) are hand-coded because the library rotate
//      is a pure D-bit ring rotate with no carry-in/out port.
//
//  Date:        2026-06-11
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

    // -----------------------------------------------------------------------
    // Library module outputs
    // -----------------------------------------------------------------------
    wire [D-1:0] w_add_result;
    wire         w_add_co;

    wire [D-1:0] w_sub_result;
    wire         w_sub_co;

    wire [D-1:0] w_cmp_result;
    wire         w_cmp_co;

    wire [D-1:0] w_inc_result;
    wire         w_inc_co;

    wire [D-1:0] w_dec_result;
    wire         w_dec_co;

    wire [D-1:0] w_asl_result;
    wire [D-1:0] w_lsr_result;

    // -----------------------------------------------------------------------
    // fixed_point_add_subtract: ADD  (subtract=0, ci=i_carry)
    // -----------------------------------------------------------------------
    fixed_point_add_subtract
    #(  .D   ( D                          ),
        .TOP ( "block_carry_look_ahead_add"))
    u_add (
        .subtract       ( 1'b0       ),
        .a              ( i_a        ),
        .b              ( i_b        ),
        .ci             ( i_carry    ),
        .signed_unsigned( 1'b0       ),
        .c              ( w_add_result ),
        .co             ( w_add_co   )
    );

    // -----------------------------------------------------------------------
    // fixed_point_add_subtract: SUB  (subtract=1)
    //   library: ci_internal = subtract ^ ci = 1 ^ ci
    //   6502 SBC needs: a + ~b + carry  so pass ci=~i_carry -> 1 ^ ~carry = carry
    // -----------------------------------------------------------------------
    fixed_point_add_subtract
    #(  .D   ( D                          ),
        .TOP ( "block_carry_look_ahead_add"))
    u_sub (
        .subtract       ( 1'b1        ),
        .a              ( i_a         ),
        .b              ( i_b         ),
        .ci             ( ~i_carry    ),   // polarity correction
        .signed_unsigned( 1'b0        ),
        .c              ( w_sub_result ),
        .co             ( w_sub_co    )
    );

    // -----------------------------------------------------------------------
    // fixed_point_add_subtract: CMP  (subtract=1, ci=1 — no borrow input)
    // -----------------------------------------------------------------------
    fixed_point_add_subtract
    #(  .D   ( D                          ),
        .TOP ( "block_carry_look_ahead_add"))
    u_cmp (
        .subtract       ( 1'b1       ),
        .a              ( i_a        ),
        .b              ( i_b        ),
        .ci             ( 1'b1       ),
        .signed_unsigned( 1'b0       ),
        .c              ( w_cmp_result ),
        .co             ( w_cmp_co   )
    );

    // -----------------------------------------------------------------------
    // fixed_point_add_subtract: INC  (a + 1)
    // -----------------------------------------------------------------------
    fixed_point_add_subtract
    #(  .D   ( D                          ),
        .TOP ( "block_carry_look_ahead_add"))
    u_inc (
        .subtract       ( 1'b0       ),
        .a              ( i_a        ),
        .b              ( {{(D-1){1'b0}}, 1'b1} ),
        .ci             ( 1'b0       ),
        .signed_unsigned( 1'b0       ),
        .c              ( w_inc_result ),
        .co             ( w_inc_co   )
    );

    // -----------------------------------------------------------------------
    // fixed_point_add_subtract: DEC  (a - 1)
    //   ci=0 -> ci_internal = 1^0 = 1 -> a + ~1 + 1 = a - 1  correct
    // -----------------------------------------------------------------------
    fixed_point_add_subtract
    #(  .D   ( D                          ),
        .TOP ( "block_carry_look_ahead_add"))
    u_dec (
        .subtract       ( 1'b1        ),
        .a              ( i_a         ),
        .b              ( {{(D-1){1'b0}}, 1'b1} ),
        .ci             ( 1'b0        ),   // ci_internal = 1^0 = 1 -> a-1
        .signed_unsigned( 1'b0        ),
        .c              ( w_dec_result ),
        .co             ( w_dec_co    )
    );

    // -----------------------------------------------------------------------
    // fixed_point_shift_rotate: ASL  (logical left shift by 1)
    // -----------------------------------------------------------------------
    fixed_point_shift_rotate
    #(  .D   ( D     ),
        .S   ( 1     ))
    u_asl (
        .a              ( i_a        ),
        .shift_direction( 1'b0       ),   // left
        .shift_amount   ( 1'b1       ),   // by 1
        .shift_type     ( 2'b00      ),   // logical
        .c              ( w_asl_result )
    );

    // -----------------------------------------------------------------------
    // fixed_point_shift_rotate: LSR  (logical right shift by 1)
    // -----------------------------------------------------------------------
    fixed_point_shift_rotate
    #(  .D   ( D     ),
        .S   ( 1     ))
    u_lsr (
        .a              ( i_a        ),
        .shift_direction( 1'b1       ),   // right
        .shift_amount   ( 1'b1       ),   // by 1
        .shift_type     ( 2'b00      ),   // logical
        .c              ( w_lsr_result )
    );

    // -----------------------------------------------------------------------
    // Result mux
    // -----------------------------------------------------------------------
    always @* begin : ALU_COMB
        o_y = i_a;
        o_c = 1'b0;
        o_v = 1'b0;

        case (i_op)
            OP_PASS_A: begin
                o_y = i_a;
            end

            OP_ADD: begin
                o_y = w_add_result;
                o_c = w_add_co;
                o_v = (~(i_a[D-1] ^ i_b[D-1])) & (i_a[D-1] ^ w_add_result[D-1]);
            end

            OP_SUB: begin
                o_y = w_sub_result;
                o_c = w_sub_co;
                o_v = (i_a[D-1] ^ i_b[D-1]) & (i_a[D-1] ^ w_sub_result[D-1]);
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
                o_y = w_cmp_result;
                o_c = w_cmp_co;
            end

            OP_ASL: begin
                o_y = w_asl_result;
                o_c = i_a[D-1];            // bit shifted out
            end

            OP_LSR: begin
                o_y = w_lsr_result;
                o_c = i_a[0];              // bit shifted out
            end

            OP_ROL: begin
                // 9-bit rotate through carry — library circular rotate is D-bit ring only
                o_y = {i_a[D-2:0], i_carry};
                o_c = i_a[D-1];
            end

            OP_ROR: begin
                o_y = {i_carry, i_a[D-1:1]};
                o_c = i_a[0];
            end

            OP_INC: begin
                o_y = w_inc_result;
            end

            OP_DEC: begin
                o_y = w_dec_result;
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
