//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name:  MIPS I 32-bit alu
// Module Name:  alu_logical
// Description:  All of the logical instructions, and the MIPS32 Release 2
//               bit-field and byte instructions (SPECIAL3, FEAT-051 step 2):
//                 EXT  rt, rs, pos, size   rt = rs[pos+size-1:pos], zero-extended
//                 INS  rt, rs, pos, size   rt[pos+size-1:pos] = rs[size-1:0]
//                 WSBH rd, rt              swap the bytes in each halfword of rt
//                 SEB  rd, rt              sign-extend rt[7:0]
//                 SEH  rd, rt              sign-extend rt[15:0]
//               EXT encodes size-1 in rd and pos in sa; INS encodes pos+size-1 in
//               rd and pos in sa. Their UNPREDICTABLE forms (EXT with pos+size > 32,
//               INS with pos+size-1 < pos) give what the same masks give: EXT reads
//               the bits above bit 31 as zero, INS leaves rt unchanged. Every other
//               SPECIAL3 encoding writes nothing (the core raises Reserved
//               Instruction for it); with BIT_FIELD = 0 (the R3000A mode) none does.
// Dependencies:
// · BitWiseAND.sv
// · BitWiseNAND.sv
// · BitWiseNOR.sv
// · BitWiseOR.sv
// · BitWiseXNOR.sv
// · BitWiseXOR.sv
//-----------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module alu_logical
#(  //----------------------------------//-------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-------------------------------------
    parameter integer   D = 32,         // Data Path width in bits.
    parameter integer   A = 32,         // Address width
    parameter integer   R = 32,         // Register Count
    parameter integer   O = clog2(R),  // Register Address width
    parameter bit       BIT_FIELD = 1'b1 // Decode EXT/INS/WSBH/SEB/SEH (Release 2)
)  (//----------------------------------//-------------------------------------
    // Inputs                           // Description(s)
    //----------------------------------//-------------------------------------
    input  wire [D-1:0] instruction,    // Current instruction
    input  wire [A-1:0] program_counter, // Current Program counter
    input  wire [D-1:0] gpr_a,          // Current General Purpose Register index A's data.
    input  wire [D-1:0] gpr_b,          // Current General Purpose Register index B's data.
    input  wire [D-1:0] gpr_c,          // Current General Purpose Register index C's data.
    input  wire [D-1:0] gpr_h,          // Current Special Purpose Register Hi data.
    input  wire [D-1:0] gpr_l,          // Current Special Purpose Register Lo data.
    //----------------------------------//-------------------------------------
    // Outputs                          // Description(s)
    //----------------------------------//-------------------------------------
    output reg  [D-1:0] gpr_a_dat,      // Next General Purpose Register index A's data.
    output reg          gpr_a_val,      // Next General Purpose Register index A's valid bit.
    output reg  [D-1:0] gpr_b_dat,      // Next General Purpose Register index B's data.
    output reg          gpr_b_val,      // Next General Purpose Register index B's valid bit.
    output reg  [D-1:0] gpr_c_dat,      // Next General Purpose Register index C's data.
    output reg          gpr_c_val,      // Next General Purpose Register index C's valid bit.
    output reg  [D-1:0] gpr_h_dat,      // Next Special Purpose Register Hi data.
    output reg          gpr_h_val,      // Next Special Purpose Register Hi valid bit.
    output reg  [D-1:0] gpr_l_dat,      // Next Special Purpose Register Lo data.
    output reg          gpr_l_val,      // Next Special Purpose Register Lo valid bit.
    output reg          gpr_o_val,      // Next Overflow
    output reg          gpr_z_val       // Next zero
);

    import mips32_1_hdl_pkg::*;


    //-------------------------------------------------------------------------
    // Local Net Declarations.
    //-------------------------------------------------------------------------


    wire [ 15:0] Imm16;
    reg  [D-1:0] AND_a, AND_b;
    wire [D-1:0] AND_c;
    reg  [D-1:0] NOR_a, NOR_b;
    wire [D-1:0] NOR_c;
    reg  [D-1:0] OR_a, OR_b;
    wire [D-1:0] OR_c;
    reg  [D-1:0] XOR_a, XOR_b;
    wire [D-1:0] XOR_c;
    // Bit-field and byte instructions (SPECIAL3)
    wire [  5:0] BF_op    = instruction[31:26];
    wire [  4:0] BF_rs    = instruction[25:21];
    wire [  4:0] BF_msb   = instruction[15:11];       // EXT: size-1; INS: pos+size-1
    wire [  4:0] BF_lsb   = instruction[10:6];        // pos (EXT, INS); BSHFL selector
    wire [  5:0] BF_funct = instruction[5:0];
    wire [D-1:0] BF_low_mask  = {D{1'b1}} >> (5'd31 - BF_msb);   // bits msb..0
    wire [D-1:0] BF_high_mask = {D{1'b1}} << BF_lsb;             // bits 31..lsb
    wire [D-1:0] BF_ins_mask  = BF_low_mask & BF_high_mask;
    reg  [D-1:0] BF_c;
    reg          BF_val;

    //-------------------------------------------------------------------------
    // Combinational Logic
    //-------------------------------------------------------------------------
    assign Imm16 = instruction[15:0];

    //    31    26 25   21 20   16 15   11 10    6 5      0
    //   .--------.-------.-------.-------.-------.--------.
    //   | 011111 | aaaaa | bbbbb | msb   | lsb   | 000000 | EXT  b, a, lsb, msb+1
    //   | 011111 | aaaaa | bbbbb | msb   | lsb   | 000100 | INS  b, a, lsb, msb-lsb+1
    //   | 011111 | 00000 | bbbbb | ccccc | 00010 | 100000 | WSBH c, b
    //   | 011111 | 00000 | bbbbb | ccccc | 10000 | 100000 | SEB  c, b
    //   | 011111 | 00000 | bbbbb | ccccc | 11000 | 100000 | SEH  c, b
    //   '--------'-------'-------'-------'-------'--------'
    // instruction_decoder gives rt as the write address for EXT and INS, rd for BSHFL.
    always_comb begin
        BF_c   = {D{1'b0}};
        BF_val = 1'b0;
        if (BIT_FIELD && (BF_op == SPECIAL3_OP)) begin
            case (BF_funct)
                6'h00: begin                                    // EXT
                    BF_c   = (gpr_a >> BF_lsb) & BF_low_mask;
                    BF_val = 1'b1;
                end
                6'h04: begin                                    // INS
                    BF_c   = (gpr_b & ~BF_ins_mask) | ((gpr_a << BF_lsb) & BF_ins_mask);
                    BF_val = 1'b1;
                end
                BSHFL_FUNC: begin
                    if (BF_rs == 5'd0) begin
                        case (BF_lsb)
                            5'h02: begin                        // WSBH
                                BF_c   = {gpr_b[23:16], gpr_b[31:24], gpr_b[7:0], gpr_b[15:8]};
                                BF_val = 1'b1;
                            end
                            5'h10: begin                        // SEB
                                BF_c   = {{(D-8){gpr_b[7]}}, gpr_b[7:0]};
                                BF_val = 1'b1;
                            end
                            5'h18: begin                        // SEH
                                BF_c   = {{(D-16){gpr_b[15]}}, gpr_b[15:0]};
                                BF_val = 1'b1;
                            end
                            default: ;
                        endcase
                    end
                end
                default: ;
            endcase
        end
    end

    // Case Z definition
    // In the casez the don't-care value can represented by the question mark (?)
    // while the High-Impedence value is represented by the letter z (z).
    always_comb begin
        AND_a  = {D{1'b0}};
        AND_b  = {D{1'b0}};
        NOR_a  = {D{1'b0}};
        NOR_b  = {D{1'b0}};
        OR_a   = {D{1'b0}};
        OR_b   = {D{1'b0}};
        XOR_a  = {D{1'b0}};
        XOR_b  = {D{1'b0}};
        {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
        {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
        {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
        {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
        {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
        {gpr_o_val, gpr_z_val} = {1'b0,  1'b0};
        casez(instruction) // synthesis full_case
            {AND_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, AND_FUNC}: begin : AND_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100100 | AND
                //   '--------'-------'-------'-------'-------'--------'
                //      |6|      |5|     |5|     |5|     |5|      |6|
                // [Name]         AND
                // [Assembly]     AND c, a, b
                // [Operation]    GPR[c] ← GPR[a] AND GPR[b]
                // [Description]  The contents of GPR[a] are combined with the
                // contents of GPR[b] in a bitwise logical AND operation. The
                // result is placed into GPR[c]
                AND_a  = gpr_a;
                AND_b  = gpr_b;
                {gpr_c_val, gpr_c_dat} = {1'b1, AND_c};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(AND_c == 0)};
            end : AND_INSTRUCTION
            {ANDI_OP,  5'b?????, 5'b?????, 16'b????????????????}: begin : AND_IMMEDIATE_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15               0
                //   .--------.-------.-------.------------------.
                // I | 001100 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | ANDI
                //   '--------'-------'-------'------------------'
                //      |6|      |5|     |5|         |16|
                // [Name]         ANDI
                // [Assembly]     ANDI b, a, immediate
                // [Operation]    GPR[c] ← GPR[a] AND zero_extend(immediate)
                // [Description]  The 16-bit immediate is zero-extended to the
                // left and combined with the contents of GPR rs in a bitwise
                // logical AND operation. The result is placed into GPR[b]
                AND_a  = gpr_a;
                AND_b  = {16'd0, Imm16};
                {gpr_b_val, gpr_b_dat} = {1'b1, AND_c};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(AND_c == 0)};
            end : AND_IMMEDIATE_INSTRUCTION
            {NOR_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, NOR_FUNC}: begin : NOR_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100111 | NOR
                //   '--------'-------'-------'-------'-------'--------'
                //      |6|      |5|     |5|     |5|     |5|      |6|
                // [Name]         NOR
                // [Assembly]     NOR c, a, b
                // [Operation]    GPR[c] ← GPR[a] NOR GPR[b]
                // [Description]  The contents of GPR[a] are combined with the
                // contents of GPR[b] in a bitwise logical NOR operation. The
                // result is placed into GPR[c]
                NOR_a  = gpr_a;
                NOR_b  = gpr_b;
                {gpr_c_val, gpr_c_dat} = {1'b1, NOR_c};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(NOR_c == 0)};
            end : NOR_INSTRUCTION
            {OR_OP,    5'b?????, 5'b?????, 5'b?????, 5'b?????, OR_FUNC}: begin : OR_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100101 | OR
                //   '--------'-------'-------'-------'-------'--------'
                //      |6|      |5|     |5|     |5|     |5|     |6|
                // [Name]         OR
                // [Assembly]     OR c, a, b
                // [Operation]    GPR[c] ← GPR[a] OR GPR[b]
                // [Description]  The contents of GPR[a] are combined with the
                // contents of GPR[b] in a bitwise logical OR operation. The
                // result is placed into GPR[c].
                OR_a   = gpr_a;
                OR_b   = gpr_b;
                {gpr_c_val, gpr_c_dat} = {1'b1, OR_c};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(OR_c == 0)};
            end : OR_INSTRUCTION
            {ORI_OP,   5'b?????, 5'b?????, 16'b????_????_????_????}: begin : OR_IMMEDIATE_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15               0
                //   .--------.-------.-------.------------------.
                // I | 001101 | aaaaa | bbbbb | iiiiiiiiiiiiiiii |
                //   '--------'-------'-------'------------------'
                //      |6|      |5|     |5|         |16|
                // [Name]         ORI
                // [Assembly]     ORI b, a, immediate
                // [Operation]    GPR[c] ← GPR[a] OR zero_extend(immediate)
                // [Description]  The 16-bit immediate is zero-extended to the
                // left and combined with the contents of GPR[a] in a bitwise
                // logical OR operation. The result is placed into GPR[b].
                OR_a   = gpr_a;
                OR_b   = {16'd0, Imm16};
                {gpr_b_val, gpr_b_dat} = {1'b1, OR_c};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(OR_c == 0)};
            end : OR_IMMEDIATE_INSTRUCTION
            {XOR_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, XOR_FUNC}: begin : XOR_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100110 |
                //   '--------'-------'-------'-------'-------'--------'
                //      |6|      |5|     |5|     |5|     |5|      |6|
                // [Name]         XOR
                // [Assembly]     XOR c, a, b
                // [Operation]    GPR[c] ← GPR[a] XOR GPR[b]
                // [Description]  Combine the contents of GPR[a] and GPR[b] in
                // a bitwise logical Exclusive OR operation and place the
                // result into GPR[c].
                XOR_a  = gpr_a;
                XOR_b  = gpr_b;
                {gpr_c_val, gpr_c_dat} = {1'b1, XOR_c};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(XOR_c == 0)};
            end : XOR_INSTRUCTION
            {XORI_OP,   5'b?????, 5'b?????, 16'b????????????????}: begin : XOR_IMMEDIATE_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15               0
                //   .--------.-------.-------.------------------.
                // I | 001110 | aaaaa | bbbbb | iiiiiiiiiiiiiiii |
                //   '--------'-------'-------'------------------'
                //      |6|      |5|     |5|         |16|
                // [Name]         XORI
                // [Assembly]     XORI b, a, immediate
                // [Operation]    GPR[c] ← GPR[a] XOR zero_extend(immediate)
                // [Description]  The 16-bit immediate is zero-extended to
                // the left and combined with the contents of GPR[a] in a
                // bitwise logical XOR operation. The result is placed into
                // GPR[b].
                XOR_a  = gpr_a;
                XOR_b  = {16'd0, Imm16};
                {gpr_b_val, gpr_b_dat} = {1'b1, XOR_c};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(XOR_c == 0)};
            end : XOR_IMMEDIATE_INSTRUCTION
            {MOVZ_OP,  5'b?????, 5'b?????, 5'b?????, 5'b?????, MOVZ_FUNC}: begin : MOVE_ON_ZERO_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 001010 | MOVZ
                //   '--------'-------'-------'-------'-------'--------'
                //      |6|      |5|     |5|     |5|     |5|      |6|
                // [Name]         Move Conditional on Zero
                // [Assembly]     MOVZ c, a, b
                // [Operation]    if GPR[b] = 0 then GPR[c] ← GPR[a]
                // [Description]  If GPR[b] is zero, GPR[a] is placed into
                // GPR[c]; otherwise nothing is written.
                {gpr_c_val, gpr_c_dat} = (gpr_b == {D{1'b0}}) ? {1'b1, gpr_a} : {1'b0, gpr_c};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0};
            end : MOVE_ON_ZERO_INSTRUCTION
            {MOVN_OP,  5'b?????, 5'b?????, 5'b?????, 5'b?????, MOVN_FUNC}: begin : MOVE_ON_NOT_ZERO_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 001011 | MOVN
                //   '--------'-------'-------'-------'-------'--------'
                //      |6|      |5|     |5|     |5|     |5|      |6|
                // [Name]         Move Conditional on Not Zero
                // [Assembly]     MOVN c, a, b
                // [Operation]    if GPR[b] ≠ 0 then GPR[c] ← GPR[a]
                // [Description]  If GPR[b] is not zero, GPR[a] is placed into
                // GPR[c]; otherwise nothing is written.
                {gpr_c_val, gpr_c_dat} = (gpr_b != {D{1'b0}}) ? {1'b1, gpr_a} : {1'b0, gpr_c};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0};
            end : MOVE_ON_NOT_ZERO_INSTRUCTION
            default: begin
                AND_a  = {D{1'b0}};
                AND_b  = {D{1'b0}};
                NOR_a  = {D{1'b0}};
                NOR_b  = {D{1'b0}};
                OR_a   = {D{1'b0}};
                OR_b   = {D{1'b0}};
                XOR_a  = {D{1'b0}};
                XOR_b  = {D{1'b0}};
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
                {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
                {gpr_o_val, gpr_z_val} = {1'b0,  1'b0};
            end
        endcase
        // SPECIAL3 matches no case above
        if (BF_val)
            {gpr_c_val, gpr_c_dat} = {1'b1, BF_c};
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    behavioral_bit_wise_and
    #(  //---------------------//--------------------------------------------------------
        // Parameter(s)        // Description(s)
        //---------------------//--------------------------------------------------------
        .n ( D              )  // Width of data in bits.
    )                          //
    u_bit_wise_and               //
    (   //---------------------//--------------------------------------------------------
        // Register Data       // Direction, Size & Description(s)
        //---------------------//--------------------------------------------------------
        .a ( AND_a          ), // [I][N] (rs) Source register data
        .b ( AND_b          ), // [I][N] (rd) Destination register data
        //---------------------//--------------------------------------------------------
        // Arithmetic ALUOut   // Direction, Size & Description(s)
        //---------------------//--------------------------------------------------------
        .c ( AND_c          )  // [O][N]
    );

    behavioral_bit_wise_nor
    #(  //---------------------//--------------------------------------------------------
        // Parameter(s)        // Description(s)
        //---------------------//--------------------------------------------------------
        .n ( D              )  // Width of data in bits.
    )                          //
    u_bit_wise_nor               //
    (   //---------------------//--------------------------------------------------------
        // Register Data       // Direction, Size & Description(s)
        //---------------------//--------------------------------------------------------
        .a ( NOR_a          ), // [I][N] (rs) Source register data
        .b ( NOR_b          ), // [I][N] (rd) Destination register data
        //---------------------//--------------------------------------------------------
        // Arithmetic Result   // Direction, Size & Description(s)
        //---------------------//--------------------------------------------------------
        .c ( NOR_c          )  // [O][N]
    );

    behavioral_bit_wise_or
    #(  //---------------------//--------------------------------------------------------
        // Parameter(s)        // Description(s)
        //---------------------//--------------------------------------------------------
        .n ( D              )  // Width of data in bits.
    )                          //
    u_bit_wise_or                //
    (   //---------------------//--------------------------------------------------------
        // Register Data       // Direction, Size & Description(s)
        //---------------------//--------------------------------------------------------
        .a ( OR_a           ), // [I][N] (rs) Source register data
        .b ( OR_b           ), // [I][N] (rd) Destination register data
        //---------------------//--------------------------------------------------------
        // Arithmetic Result   // Direction, Size & Description(s)
        //---------------------//--------------------------------------------------------
        .c ( OR_c           )  // [O][N]
    );

    behavioral_bit_wise_xor
    #(  //---------------------//--------------------------------------------------------
        // Parameter(s)        // Description(s)
        //---------------------//--------------------------------------------------------
        .n ( D              )  // Width of data in bits.
    )                          //
    u_bit_wise_xor               //
    (   //---------------------//--------------------------------------------------------
        // Register Data       // Direction, Size & Description(s)
        //---------------------//--------------------------------------------------------
        .a  ( XOR_a         ), // [I][N] (rs) Source register data
        .b  ( XOR_b         ), // [I][N] (rd) Destination register data
        //---------------------//--------------------------------------------------------
        // Arithmetic Result   // Direction, Size & Description(s)
        //---------------------//--------------------------------------------------------
        .c ( XOR_c          )  // [O][N]
    );

endmodule : alu_logical
`default_nettype wire
