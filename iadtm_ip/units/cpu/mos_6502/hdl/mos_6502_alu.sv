//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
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
    // Operand mux control                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [4:0]   i_ctrl_state,          // Control FSM state
    input  wire          i_dec_is_branch,       // Branch instruction flag
    input  wire  [2:0]   i_dec_reg_dest,        // Decoded register destination
    input  wire          i_is_tax,              // TAX instruction
    input  wire          i_is_tay,              // TAY instruction
    input  wire          i_is_txa,              // TXA instruction
    input  wire          i_is_tya,              // TYA instruction
    input  wire          i_is_tsx,              // TSX instruction
    input  wire          i_is_txs,              // TXS instruction
    input  wire          i_is_inx,              // INX instruction
    input  wire          i_is_iny,              // INY instruction
    input  wire          i_is_dex,              // DEX instruction
    input  wire          i_is_dey,              // DEY instruction
    //------------------------------------------//---------------------------------------
    // Register values for operand mux          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_reg_a,              // Accumulator
    input  wire  [D-1:0] i_reg_x,              // X register
    input  wire  [D-1:0] i_reg_y,              // Y register
    input  wire  [D-1:0] i_reg_sp,             // Stack pointer
    input  wire  [D-1:0] i_op_lo,              // Latched operand low byte
    input  wire  [D-1:0] i_bus_rdata,          // Latched bus read data
    input  wire  [D-1:0] i_rmw_q,              // Latched RMW result (unofficial SLO..ISB second op)
    //------------------------------------------//---------------------------------------
    // ALU control                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_carry,               // Carry-in / borrow-not
    input  wire          i_decimal,             // Decimal mode (BCD) enable for ADC/SBC
    input  wire  [3:0]   i_op,                  // ALU operation selector
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_y,                   // ALU result
    output logic         o_n,                   // Negative flag
    output logic         o_z,                   // Zero flag
    output logic         o_c,                   // Carry flag
    output logic         o_v                    // Overflow flag
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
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
    localparam logic [3:0] OP_BIT    = 4'hE;
    localparam logic [3:0] OP_NOP    = 4'hF;

    //-----------------------------------------------------------------------------------
    // Internal operand mux signals
    //-----------------------------------------------------------------------------------
    logic [D-1:0] i_a;                  // ALU A operand (muxed)
    logic [D-1:0] i_b;                  // ALU B operand (muxed)

    // RHS (B operand) mux
    always_comb begin : RHS_MUX
        if      (i_is_tax || i_is_tay)                       i_b = i_reg_a;
        else if (i_is_txa || i_is_txs || i_is_inx || i_is_dex) i_b = i_reg_x;
        else if (i_is_tya || i_is_iny || i_is_dey)           i_b = i_reg_y;
        else if (i_is_tsx)                                    i_b = i_reg_sp;
        else if ((i_ctrl_state == 5'd2) || (i_ctrl_state == 5'd5) ||
                 ((i_ctrl_state == 5'd6) && !i_dec_is_branch) ||
                 (i_ctrl_state == 5'd30))                     i_b = i_bus_rdata;
        else if (i_ctrl_state == 5'd23)                       i_b = i_bus_rdata;
        else if (i_ctrl_state == 5'd24)                       i_b = i_rmw_q;   // RMW write
        else                                                   i_b = i_op_lo;
    end : RHS_MUX

    // LHS (A operand) mux
    always_comb begin : LHS_MUX
        if      (i_ctrl_state == 5'd23)                              i_a = i_bus_rdata;  // RMW
        else if (i_is_tax || i_is_tay || i_is_txa || i_is_tya || i_is_txs ||
             i_is_tsx || i_is_inx || i_is_iny || i_is_dex || i_is_dey)
                                                                     i_a = i_b;
        else if (i_op == 4'h7 && i_dec_reg_dest == 3'd1)            i_a = i_reg_x;  // CPX
        else if (i_op == 4'h7 && i_dec_reg_dest == 3'd2)            i_a = i_reg_y;  // CPY
        else                                                         i_a = i_reg_a;
    end : LHS_MUX

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Wire / connectivity signals (library module outputs)
    wire  [D-1:0] w_add_result;         // ADC binary sum
    wire          w_add_co;             // ADC binary carry-out

    wire  [D-1:0] w_sub_result;         // SBC binary difference
    wire          w_sub_co;             // SBC binary carry-out (borrow-not)

    wire  [D-1:0] w_cmp_result;         // CMP difference (a - b)
    wire          w_cmp_co;             // CMP carry-out

    wire  [D-1:0] w_inc_result;         // INC result (a + 1)
    wire          w_inc_co;             // INC carry-out

    wire  [D-1:0] w_dec_result;         // DEC result (a - 1)
    wire          w_dec_co;             // DEC carry-out

    wire  [D-1:0] w_asl_result;         // ASL shifted result
    wire  [D-1:0] w_lsr_result;         // LSR shifted result

    // Combinational signals (driven in always_comb)
    logic [D-1:0] c_add_decimal_result; // ADC decimal-adjusted sum
    logic [D-1:0] c_sub_decimal_result; // SBC decimal-adjusted difference
    logic         c_add_decimal_co;     // ADC decimal carry-out
    logic         c_sub_decimal_co;     // SBC decimal carry-out

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Decimal (BCD) adjust path for ADC/SBC
    always_comb begin : DECIMAL_COMB
        logic [4:0] l_add;
        logic [4:0] l_add_adj;
        logic [4:0] h_add;
        logic [4:0] h_add_adj;

        logic signed [5:0] l_sub;
        logic signed [5:0] h_sub;
        logic              l_sub_borrow;
        logic              h_sub_borrow;

        l_add = {1'b0, i_a[3:0]} + {1'b0, i_b[3:0]} + {4'b0000, i_carry};
        l_add_adj = (l_add > 5'd9) ? (l_add + 5'd6) : l_add;
        h_add = {1'b0, i_a[7:4]} + {1'b0, i_b[7:4]} + {4'b0000, l_add_adj[4]};
        h_add_adj = (h_add > 5'd9) ? (h_add + 5'd6) : h_add;

        c_add_decimal_result = {h_add_adj[3:0], l_add_adj[3:0]};
        c_add_decimal_co = h_add_adj[4];

        l_sub = $signed({1'b0, i_a[3:0]}) - $signed({1'b0, i_b[3:0]}) -
                $signed({5'd0, ~i_carry});
        if (l_sub < 0) begin
            l_sub = l_sub - 6'sd6;
            l_sub_borrow = 1'b1;
        end else begin
            l_sub_borrow = 1'b0;
        end

        h_sub = $signed({1'b0, i_a[7:4]}) - $signed({1'b0, i_b[7:4]}) -
                $signed({5'd0, l_sub_borrow});
        if (h_sub < 0) begin
            h_sub = h_sub - 6'sd6;
            h_sub_borrow = 1'b1;
        end else begin
            h_sub_borrow = 1'b0;
        end

        c_sub_decimal_result = {h_sub[3:0], l_sub[3:0]};
        c_sub_decimal_co = ~h_sub_borrow;
    end : DECIMAL_COMB

    // Result mux
    always_comb begin : ALU_COMB
        o_y = i_a;
        o_c = 1'b0;
        o_v = 1'b0;

        case (i_op)
            OP_PASS_A: begin
                o_y = i_a;
            end

            OP_ADD: begin
                o_y = i_decimal ? c_add_decimal_result : w_add_result;
                o_c = i_decimal ? c_add_decimal_co     : w_add_co;
                o_v = (~(i_a[D-1] ^ i_b[D-1])) & (i_a[D-1] ^ w_add_result[D-1]);
            end

            OP_SUB: begin
                o_y = i_decimal ? c_sub_decimal_result : w_sub_result;
                o_c = i_decimal ? c_sub_decimal_co     : w_sub_co;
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

            OP_BIT: begin
                o_y = i_a & i_b;
            end

            OP_NOP: begin
                o_y = i_a;
            end

            default: begin
                o_y = i_a;
            end
        endcase
    end : ALU_COMB

    assign o_n = o_y[D-1];
    assign o_z = (o_y == '0);

    // Sink unread library carry-outs to silence UNUSED lint (no functional effect)
    wire w_unused = &{1'b0, w_inc_co, w_dec_co};

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // fixed_point_add_subtract: ADD  (subtract=0, ci=i_carry)
    fixed_point_add_subtract
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D               ( D                    ), // Datapath width in bits
        .TOP             ( "block_carry_look_ahead_add" )) // Adder architecture
    u_add                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Adder ports                             // Direction, width, description
        //-----------------------------------------//------------------------------------
        .subtract        ( 1'b0                 ), // [I][1]   0 = add
        .a               ( i_a                  ), // [I][D]   Operand A
        .b               ( i_b                  ), // [I][D]   Operand B
        .ci              ( i_carry              ), // [I][1]   Carry-in
        .signed_unsigned ( 1'b0                 ), // [I][1]   Unsigned arithmetic
        .c               ( w_add_result         ), // [O][D]   Sum
        .co              ( w_add_co             )); // [O][1]   Carry-out

    // fixed_point_add_subtract: SUB  (subtract=1)
    //   library: ci_internal = subtract ^ ci = 1 ^ ci
    //   6502 SBC needs: a + ~b + carry  so pass ci=~i_carry -> 1 ^ ~carry = carry
    fixed_point_add_subtract
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D               ( D                    ), // Datapath width in bits
        .TOP             ( "block_carry_look_ahead_add" )) // Adder architecture
    u_sub                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Adder ports                             // Direction, width, description
        //-----------------------------------------//------------------------------------
        .subtract        ( 1'b1                 ), // [I][1]   1 = subtract
        .a               ( i_a                  ), // [I][D]   Operand A
        .b               ( i_b                  ), // [I][D]   Operand B
        .ci              ( ~i_carry             ), // [I][1]   Carry-in (polarity correction)
        .signed_unsigned ( 1'b0                 ), // [I][1]   Unsigned arithmetic
        .c               ( w_sub_result         ), // [O][D]   Difference
        .co              ( w_sub_co             )); // [O][1]   Carry-out

    // fixed_point_add_subtract: CMP  (subtract=1, no borrow: a - b)
    //   library: ci_internal = subtract ^ ci = 1 ^ 0 = 1 -> a + ~b + 1 = a - b
    fixed_point_add_subtract
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D               ( D                    ), // Datapath width in bits
        .TOP             ( "block_carry_look_ahead_add" )) // Adder architecture
    u_cmp                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Adder ports                             // Direction, width, description
        //-----------------------------------------//------------------------------------
        .subtract        ( 1'b1                 ), // [I][1]   1 = subtract
        .a               ( i_a                  ), // [I][D]   Operand A
        .b               ( i_b                  ), // [I][D]   Operand B
        .ci              ( 1'b0                 ), // [I][1]   No borrow
        .signed_unsigned ( 1'b0                 ), // [I][1]   Unsigned arithmetic
        .c               ( w_cmp_result         ), // [O][D]   Difference
        .co              ( w_cmp_co             )); // [O][1]   Carry-out

    // fixed_point_add_subtract: INC  (a + 1)
    fixed_point_add_subtract
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D               ( D                    ), // Datapath width in bits
        .TOP             ( "block_carry_look_ahead_add" )) // Adder architecture
    u_inc                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Adder ports                             // Direction, width, description
        //-----------------------------------------//------------------------------------
        .subtract        ( 1'b0                 ), // [I][1]   0 = add
        .a               ( i_a                  ), // [I][D]   Operand A
        .b               ( {{(D-1){1'b0}}, 1'b1} ), // [I][D]   Constant one
        .ci              ( 1'b0                 ), // [I][1]   No carry-in
        .signed_unsigned ( 1'b0                 ), // [I][1]   Unsigned arithmetic
        .c               ( w_inc_result         ), // [O][D]   Sum
        .co              ( w_inc_co             )); // [O][1]   Carry-out

    // fixed_point_add_subtract: DEC  (a - 1)
    //   ci=0 -> ci_internal = 1^0 = 1 -> a + ~1 + 1 = a - 1  correct
    fixed_point_add_subtract
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D               ( D                    ), // Datapath width in bits
        .TOP             ( "block_carry_look_ahead_add" )) // Adder architecture
    u_dec                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Adder ports                             // Direction, width, description
        //-----------------------------------------//------------------------------------
        .subtract        ( 1'b1                 ), // [I][1]   1 = subtract
        .a               ( i_a                  ), // [I][D]   Operand A
        .b               ( {{(D-1){1'b0}}, 1'b1} ), // [I][D]   Constant one
        .ci              ( 1'b0                 ), // [I][1]   ci_internal = 1^0 = 1 -> a-1
        .signed_unsigned ( 1'b0                 ), // [I][1]   Unsigned arithmetic
        .c               ( w_dec_result         ), // [O][D]   Difference
        .co              ( w_dec_co             )); // [O][1]   Carry-out

    // fixed_point_shift_rotate: ASL  (logical left shift by 1)
    fixed_point_shift_rotate
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D               ( D                    ), // Datapath width in bits
        .S               ( 1                    )) // Shift-amount width in bits
    u_asl                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Shifter ports                           // Direction, width, description
        //-----------------------------------------//------------------------------------
        .a               ( i_a                  ), // [I][D]   Operand
        .shift_direction ( 1'b0                 ), // [I][1]   0 = left
        .shift_amount    ( 1'b1                 ), // [I][S]   Shift by 1
        .shift_type      ( 2'b00                ), // [I][2]   Logical shift
        .c               ( w_asl_result         )); // [O][D]   Shifted result

    // fixed_point_shift_rotate: LSR  (logical right shift by 1)
    fixed_point_shift_rotate
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D               ( D                    ), // Datapath width in bits
        .S               ( 1                    )) // Shift-amount width in bits
    u_lsr                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Shifter ports                           // Direction, width, description
        //-----------------------------------------//------------------------------------
        .a               ( i_a                  ), // [I][D]   Operand
        .shift_direction ( 1'b1                 ), // [I][1]   1 = right
        .shift_amount    ( 1'b1                 ), // [I][S]   Shift by 1
        .shift_type      ( 2'b00                ), // [I][2]   Logical shift
        .c               ( w_lsr_result         )); // [O][D]   Shifted result

endmodule : mos_6502_alu
`default_nettype wire
