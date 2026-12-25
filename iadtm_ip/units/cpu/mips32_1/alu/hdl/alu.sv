//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// Design Name:  MIPS I 32-bit alu
// Module Name:  alu
// Description:  Top-Level alu for MIPS 32-bit CPU (v1)
// The alu computes the arithmetic and logic operations and performs rotation
// and shift operations. Moreover, it computes addresses for memory accesses of
// the memory access unit following next in the pipeline.
// Dependencies:
// · ALUAddSubtract.sv
// · ALUAddLogical.sv
// · ALUMultiplyDivide.sv
// · ALUShift.sv
//---------------------------------------------------------------------------------------
import mips32_1_hdl_pkg::*;
`default_nettype wire
import math_common_pkg::clog2;
module alu
#(  //--------------------------------------//--------------------------------------------
    // Parameters                           // Description(s)
    //--------------------------------------//--------------------------------------------
    parameter integer D = 32,               // Data path width in bits
    parameter integer A = 32,               // Address width in bits
    parameter integer I = 16,               // Immediate field width in bits
    parameter integer T = 26,               // Target field width in bits
    parameter integer R = 32,               // Number of GPR registers
    parameter integer O = clog2(R),        // GPR Address width in bits
    parameter bit     R2 = 1'b1,            // MIPS32 Release 2: ROTR/ROTRV, EXT/INS, SEB/SEH/WSBH
                                            // (0 in the R3000A mode, FEAT-051)
    parameter bit     MULTIPLY_PIPE = 1'b0, // 1: multiplies write nothing here (alu_multiply does)
    parameter bit     FAST_ADD = 1'b0       // 1: prefix adders in the add/subtract and compare units, a tree in the count unit
)  (//--------------------------------------//--------------------------------------------
    // Global Signals                       // Description(s)
    //--------------------------------------//--------------------------------------------
    input  wire         i_clk,                // Core Clock
    input  wire         i_rst_n,               // Asynchronous Reset, Synchronous Set (Active-Low)
    //--------------------------------------//--------------------------------------------
    // instruction Decode                   // Description(s)
    //--------------------------------------//--------------------------------------------
    input  wire [D-1:0] rd_instruction,     // The thing we are decoding.
    input  wire         rd_instruction_valid,// Indicates that the instruction is valid.    
    input  wire [O-1:0] rd_a_adr,           // GPR A Address
    input  wire [O-1:0] rd_b_adr,           // GPR B Address
    input  wire [O-1:0] rd_c_adr,           // GPR Write Address
    input  wire [I-1:0] rd_immediate,       // Immediate value
    input  wire [A-1:0] rd_program_counter,  // Program counter
    input  wire         rd_zero,            // instruction is zero
    input  wire         rd_jump,            // jump instruction
    input  wire [T-1:0] rd_target,          // Target address for jumps
    input  wire         rd_branch,          // branch instruction
    // input  Op_t         rd_Op,              // Operation code
    // input  Func_t       rd_Func,            // Function code    
    //--------------------------------------//-------------------------------------------
    // registers                            // Description(s)
    //--------------------------------------//-------------------------------------------
    input  wire [D-1:0] rd_a_dat,           // GPR a register read data.
    input  wire [D-1:0] rd_b_dat,           // GPR b register read data.
    input  wire [D-1:0] rd_c_dat,           // GPR c register read data.
    input  wire [D-1:0] rd_h_dat,           // GPR h register read data.
    input  wire [D-1:0] rd_l_dat,           // GPR l register read data.
    //--------------------------------------//-------------------------------------------
    //                                      // Description(s)
    //--------------------------------------//-------------------------------------------
    output reg  [O-1:0] ex_c_adr,           // GPR b register write back address.
    output reg  [D-1:0] ex_c_dat,           // GPR c register write back data.
    output reg          ex_c_val,           // GPR c register write back enable.
    output reg  [D-1:0] ex_h_dat,           // GPR h register write back data.
    output reg          ex_h_val,           // GPR h register write back enable.
    output reg  [D-1:0] ex_l_dat,           // GPR l register write back data
    output reg          ex_l_val,           // GPR l register write back enable
    output reg          ex_o_val,           // GPR OverFlow flag
    output reg          ex_z_val            // GPR zero flag
);

    //-----------------------------------------------------------------------------------
    // Wire and register declarations
    //-----------------------------------------------------------------------------------
    wire [D-1:0] muldiv_gpr_a_dat, addsub_gpr_a_dat, logical_gpr_a_dat, shift_gpr_a_dat, count_gpr_a_dat, compare_gpr_a_dat;
    wire         muldiv_gpr_a_val, addsub_gpr_a_val, logical_gpr_a_val, shift_gpr_a_val, count_gpr_a_val, compare_gpr_a_val;
    wire [D-1:0] muldiv_gpr_b_dat, addsub_gpr_b_dat, logical_gpr_b_dat, shift_gpr_b_dat, count_gpr_b_dat, compare_gpr_b_dat;
    wire         muldiv_gpr_b_val, addsub_gpr_b_val, logical_gpr_b_val, shift_gpr_b_val, count_gpr_b_val, compare_gpr_b_val;
    wire [D-1:0] muldiv_gpr_c_dat, addsub_gpr_c_dat, logical_gpr_c_dat, shift_gpr_c_dat, count_gpr_c_dat, compare_gpr_c_dat;
    wire         muldiv_gpr_c_val, addsub_gpr_c_val, logical_gpr_c_val, shift_gpr_c_val, count_gpr_c_val, compare_gpr_c_val;
    wire [D-1:0] muldiv_gpr_h_dat, addsub_gpr_h_dat, logical_gpr_h_dat, shift_gpr_h_dat, count_gpr_h_dat, compare_gpr_h_dat;
    wire         muldiv_gpr_h_val, addsub_gpr_h_val, logical_gpr_h_val, shift_gpr_h_val, count_gpr_h_val, compare_gpr_h_val;
    wire [D-1:0] muldiv_gpr_l_dat, addsub_gpr_l_dat, logical_gpr_l_dat, shift_gpr_l_dat, count_gpr_l_dat, compare_gpr_l_dat;
    wire         muldiv_gpr_l_val, addsub_gpr_l_val, logical_gpr_l_val, shift_gpr_l_val, count_gpr_l_val, compare_gpr_l_val;
    wire         muldiv_gpr_o_val, addsub_gpr_o_val, logical_gpr_o_val, shift_gpr_o_val, count_gpr_o_val, compare_gpr_o_val;
    wire         muldiv_gpr_z_val, addsub_gpr_z_val, logical_gpr_z_val, shift_gpr_z_val, count_gpr_z_val, compare_gpr_z_val;
    wire [  5:0] block_gpr_c_val;
    wire [  5:0] block_gpr_h_val;
    wire [  5:0] block_gpr_l_val;

    // I-type operations in the per-unit ALUs frequently target the B write port
    // (rt). Consolidate B/C write intents so top-level writeback observes both.
    wire [D-1:0] muldiv_w_dat, addsub_w_dat, logical_w_dat, shift_w_dat, count_w_dat, compare_w_dat;
    wire         muldiv_w_val, addsub_w_val, logical_w_val, shift_w_val, count_w_val, compare_w_val;
    wire [5:0]   rd_op;
    wire [4:0]   rd_rt;
    wire [5:0]   rd_funct;
    wire         link_write_val;
    wire [O-1:0] link_write_adr;
    wire [D-1:0] link_write_dat;

    //-----------------------------------------------------------------------------------
    // Combinational Logic
    //-----------------------------------------------------------------------------------
    assign muldiv_w_val = muldiv_gpr_c_val | muldiv_gpr_b_val;
    assign addsub_w_val = addsub_gpr_c_val | addsub_gpr_b_val;
    assign logical_w_val = logical_gpr_c_val | logical_gpr_b_val;
    assign shift_w_val = shift_gpr_c_val | shift_gpr_b_val;
    assign count_w_val = count_gpr_c_val | count_gpr_b_val;
    assign compare_w_val = compare_gpr_c_val | compare_gpr_b_val;

    assign muldiv_w_dat = muldiv_gpr_c_val ? muldiv_gpr_c_dat : muldiv_gpr_b_dat;
    assign addsub_w_dat = addsub_gpr_c_val ? addsub_gpr_c_dat : addsub_gpr_b_dat;
    assign logical_w_dat = logical_gpr_c_val ? logical_gpr_c_dat : logical_gpr_b_dat;
    assign shift_w_dat = shift_gpr_c_val ? shift_gpr_c_dat : shift_gpr_b_dat;
    assign count_w_dat = count_gpr_c_val ? count_gpr_c_dat : count_gpr_b_dat;
    assign compare_w_dat = compare_gpr_c_val ? compare_gpr_c_dat : compare_gpr_b_dat;

    assign rd_op = rd_instruction[31:26];
    assign rd_rt = rd_instruction[20:16];
    assign rd_funct = rd_instruction[5:0];
    assign link_write_val = rd_instruction_valid && (
                            (rd_op == JAL) ||
                            ((rd_op == SPECIAL) && (rd_funct == JALR_FUNC)) ||
                            // BLTZAL, BGEZAL, BLTZALL, BGEZALL: link whether or not they
                            // branch (BUG-055: the likely forms did not link).
                            ((rd_op == REGIMM) && (rd_rt[4:2] == 3'b100)));
    assign link_write_adr = ((rd_op == SPECIAL) && (rd_funct == JALR_FUNC)) ? rd_c_adr : 5'd31;
    // rd_program_counter is observed one cycle ahead of rd_instruction at this boundary.
    // Use +4 here so committed link value remains architectural PC+8.
    assign link_write_dat = rd_program_counter + 32'd4;

    assign block_gpr_c_val = {muldiv_w_val, addsub_w_val, logical_w_val, shift_w_val, count_w_val, compare_w_val};
    assign block_gpr_h_val = {muldiv_gpr_h_val, addsub_gpr_h_val, logical_gpr_h_val, shift_gpr_h_val, count_gpr_h_val, compare_gpr_h_val};
    assign block_gpr_l_val = {muldiv_gpr_l_val, addsub_gpr_l_val, logical_gpr_l_val, shift_gpr_l_val, count_gpr_l_val, compare_gpr_l_val};
    
    //-----------------------------------------------------------------------------------
    // Synchronous Logic
    //-----------------------------------------------------------------------------------

    always @(posedge i_clk) begin : gpr_c_block
        if (!i_rst_n) begin
            ex_c_adr <= {O{1'b0}};
            ex_c_val <= 1'b0;
            ex_c_dat <= {D{1'b0}};
        end
        else begin
            if (link_write_val)
                {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, link_write_dat, link_write_adr};
            else begin
                case(block_gpr_c_val)
                    6'b100000: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, muldiv_w_dat,  rd_c_adr};
                    6'b010000: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, addsub_w_dat,  rd_c_adr};
                    6'b001000: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, logical_w_dat, rd_c_adr};
                    6'b000100: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, shift_w_dat,   rd_c_adr};
                    6'b000010: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, count_w_dat,   rd_c_adr};
                    6'b000001: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, compare_w_dat, rd_c_adr};
                    6'b000000: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b0, rd_c_dat,          {O{1'b0}}};
                    default:   {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b0, {D{1'bx}},         {O{1'b0}}};
                endcase
            end
        end
    end : gpr_c_block

    always @(posedge i_clk) begin : gpr_h_block
        if (!i_rst_n) begin
            ex_h_val <= 1'b0;
            ex_h_dat <= {D{1'b0}};
        end
        else begin
            case(block_gpr_h_val)
                6'b100000: {ex_h_val, ex_h_dat} <= {1'b1, muldiv_gpr_h_dat};
                6'b010000: {ex_h_val, ex_h_dat} <= {1'b1, addsub_gpr_h_dat};
                6'b001000: {ex_h_val, ex_h_dat} <= {1'b1, logical_gpr_h_dat};
                6'b000100: {ex_h_val, ex_h_dat} <= {1'b1, shift_gpr_h_dat};
                6'b000010: {ex_h_val, ex_h_dat} <= {1'b1, count_gpr_h_dat};
                6'b000001: {ex_h_val, ex_h_dat} <= {1'b1, compare_gpr_h_dat};
                6'b000000: {ex_h_val, ex_h_dat} <= {1'b0, rd_h_dat};
                default:   {ex_h_val, ex_h_dat} <= {1'b0, {D{1'bx}}};
            endcase
        end
    end : gpr_h_block

    always @(posedge i_clk) begin : gpr_l_block
        if (!i_rst_n) begin
            ex_l_val <= 1'b0;
            ex_l_dat <= {D{1'b0}};
        end
        else begin
            case(block_gpr_l_val)
                6'b100000: {ex_l_val, ex_l_dat} <= {1'b1, muldiv_gpr_l_dat};
                6'b010000: {ex_l_val, ex_l_dat} <= {1'b1, addsub_gpr_l_dat};
                6'b001000: {ex_l_val, ex_l_dat} <= {1'b1, logical_gpr_l_dat};
                6'b000100: {ex_l_val, ex_l_dat} <= {1'b1, shift_gpr_l_dat};
                6'b000010: {ex_l_val, ex_l_dat} <= {1'b1, count_gpr_l_dat};
                6'b000001: {ex_l_val, ex_l_dat} <= {1'b1, compare_gpr_l_dat};
                6'b000000: {ex_l_val, ex_l_dat} <= {1'b0, rd_l_dat};
                default:   {ex_l_val, ex_l_dat} <= {1'b0, {D{1'bx}}};
            endcase
        end
    end : gpr_l_block

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            ex_o_val <= 1'b0;
            ex_z_val <= 1'b0;
        end
        else begin
            ex_o_val <= addsub_gpr_o_val | muldiv_gpr_o_val | logical_gpr_o_val | shift_gpr_o_val | count_gpr_o_val | compare_gpr_o_val;
            ex_z_val <= addsub_gpr_z_val | muldiv_gpr_z_val | logical_gpr_z_val | shift_gpr_z_val | count_gpr_z_val | compare_gpr_z_val;
        end
    end


    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    alu_add_subtract
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              ( D               ),  // Data Path width in bits.
        .FAST_ADD       ( FAST_ADD        ))  // Prefix adder
    u_alu_add_subtract                         //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Description(s)
        //------------------------------------//-----------------------------------------
        .instruction    ( rd_instruction   ), // [I][D] Encoded alu Operation Commands from alu Decoder
        .program_counter ( rd_program_counter), // [I][A] Current Program counter
        .gpr_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .gpr_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .gpr_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .gpr_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .gpr_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Description(s)
        //------------------------------------//-----------------------------------------
        .gpr_a_dat      ( addsub_gpr_a_dat ), // [O][D] GPR a register write back data.
        .gpr_a_val      ( addsub_gpr_a_val ), // [O][1] GPR a register write back enable.
        .gpr_b_dat      ( addsub_gpr_b_dat ), // [O][D] GPR b register write back data.
        .gpr_b_val      ( addsub_gpr_b_val ), // [O][1] GPR b register write back enable.
        .gpr_c_dat      ( addsub_gpr_c_dat ), // [O][D] GPR c register write back data.
        .gpr_c_val      ( addsub_gpr_c_val ), // [O][1] GPR c register write back enable.
        .gpr_h_dat      ( addsub_gpr_h_dat ), // [O][D] GPR h register write back data.
        .gpr_h_val      ( addsub_gpr_h_val ), // [O][1] GPR h register write back enable.
        .gpr_l_dat      ( addsub_gpr_l_dat ), // [O][D] GPR l register write back data
        .gpr_l_val      ( addsub_gpr_l_val ), // [O][1] GPR l register write back enable.
        .gpr_o_val      ( addsub_gpr_o_val ), // [O][1] GPR OverFlow flag.
        .gpr_z_val      ( addsub_gpr_z_val ));// [O][1] GPR zero flag.

    alu_multiply_divide
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              ( D                ), // Data Path width in bits.
        .MULTIPLY_PIPE  ( MULTIPLY_PIPE    )) // Multiplies are done by alu_multiply
    u_alu_multiply_divide                      //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .instruction    ( rd_instruction   ), // [I][D] Encoded alu Operation Commands from alu Decoder
        .program_counter ( rd_program_counter), // [I][A] Current Program counter
        .gpr_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .gpr_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .gpr_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .gpr_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .gpr_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .gpr_a_dat      ( muldiv_gpr_a_dat ), // [O][D] GPR a register write back data.
        .gpr_a_val      ( muldiv_gpr_a_val ), // [O][1] GPR a register write back enable.
        .gpr_b_dat      ( muldiv_gpr_b_dat ), // [O][D] GPR b register write back data.
        .gpr_b_val      ( muldiv_gpr_b_val ), // [O][1] GPR b register write back enable.
        .gpr_c_dat      ( muldiv_gpr_c_dat ), // [O][D] GPR c register write back data.
        .gpr_c_val      ( muldiv_gpr_c_val ), // [O][1] GPR c register write back enable.
        .gpr_h_dat      ( muldiv_gpr_h_dat ), // [O][D] GPR h register write back data.
        .gpr_h_val      ( muldiv_gpr_h_val ), // [O][1] GPR h register write back enable.
        .gpr_l_dat      ( muldiv_gpr_l_dat ), // [O][D] GPR l register write back data
        .gpr_l_val      ( muldiv_gpr_l_val ), // [O][1] GPR l register write back enable
        .gpr_o_val      ( muldiv_gpr_o_val ), // [O][1] GPR OverFlow flag
        .gpr_z_val      ( muldiv_gpr_z_val ));// [O][1] GPR zero flag

    alu_shift
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              ( D                ), // Data Path width in bits.
        .ROTATE         ( R2               )) // ROTR/ROTRV (Release 2)
    u_alu_shift                               //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .instruction    ( rd_instruction   ), // [I][D] Encoded alu Operation Commands from alu Decoder
        .program_counter ( rd_program_counter), // [I][A] Current Program counter
        .gpr_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .gpr_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .gpr_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .gpr_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .gpr_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .gpr_a_dat      ( shift_gpr_a_dat  ), // [O][D] GPR a register write back data.
        .gpr_a_val      ( shift_gpr_a_val  ), // [O][1] GPR a register write back enable.
        .gpr_b_dat      ( shift_gpr_b_dat  ), // [O][D] GPR b register write back data.
        .gpr_b_val      ( shift_gpr_b_val  ), // [O][1] GPR b register write back enable.
        .gpr_c_dat      ( shift_gpr_c_dat  ), // [O][D] GPR c register write back data.
        .gpr_c_val      ( shift_gpr_c_val  ), // [O][1] GPR c register write back enable.
        .gpr_h_dat      ( shift_gpr_h_dat  ), // [O][D] GPR h register write back data.
        .gpr_h_val      ( shift_gpr_h_val  ), // [O][1] GPR h register write back enable.
        .gpr_l_dat      ( shift_gpr_l_dat  ), // [O][D] GPR l register write back data
        .gpr_l_val      ( shift_gpr_l_val  ), // [O][1] GPR l register write back enable
        .gpr_o_val      ( shift_gpr_o_val  ), // [O][1] GPR OverFlow flag
        .gpr_z_val      ( shift_gpr_z_val  ));// [O][1] GPR zero flag

    alu_logical
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              (  D               ), // Data Path width in bits.
        .BIT_FIELD      (  R2              )) // EXT/INS/WSBH/SEB/SEH (Release 2)
    u_alu_logical                             //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .instruction    ( rd_instruction   ), // [I][D] Encoded alu Operation Commands from alu Decoder
        .program_counter ( rd_program_counter), // [I][A] Current Program counter
        .gpr_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .gpr_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .gpr_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .gpr_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .gpr_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .gpr_a_dat      ( logical_gpr_a_dat), // [O][D] GPR a register write back data.
        .gpr_a_val      ( logical_gpr_a_val), // [O][1] GPR a register write back enable.
        .gpr_b_dat      ( logical_gpr_b_dat), // [O][D] GPR b register write back data.
        .gpr_b_val      ( logical_gpr_b_val), // [O][1] GPR b register write back enable.
        .gpr_c_dat      ( logical_gpr_c_dat), // [O][D] GPR c register write back data.
        .gpr_c_val      ( logical_gpr_c_val), // [O][1] GPR c register write back enable.
        .gpr_h_dat      ( logical_gpr_h_dat), // [O][D] GPR h register write back data.
        .gpr_h_val      ( logical_gpr_h_val), // [O][1] GPR h register write back enable.
        .gpr_l_dat      ( logical_gpr_l_dat), // [O][D] GPR l register write back data.
        .gpr_l_val      ( logical_gpr_l_val), // [O][1] GPR l register write back enable.
        .gpr_o_val      ( logical_gpr_o_val), // [O][1] GPR OverFlow flag.
        .gpr_z_val      ( logical_gpr_z_val));// [O][1] GPR zero flag.

    alu_count
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              (  D               ),  // Data Path width in bits.
        .FAST_ADD       ( FAST_ADD         )) // Count in a tree
    u_alu_count                               //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .instruction    ( rd_instruction   ), // [I][D] Encoded alu Operation Commands from alu Decoder
        .program_counter ( rd_program_counter), // [I][A] Current Program counter
        .gpr_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .gpr_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .gpr_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .gpr_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .gpr_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .gpr_a_dat      ( count_gpr_a_dat  ), // [O][D] GPR a register write back data.
        .gpr_a_val      ( count_gpr_a_val  ), // [O][1] GPR a register write back enable.
        .gpr_b_dat      ( count_gpr_b_dat  ), // [O][D] GPR b register write back data.
        .gpr_b_val      ( count_gpr_b_val  ), // [O][1] GPR b register write back enable.
        .gpr_c_dat      ( count_gpr_c_dat  ), // [O][D] GPR c register write back data.
        .gpr_c_val      ( count_gpr_c_val  ), // [O][1] GPR c register write back enable.
        .gpr_h_dat      ( count_gpr_h_dat  ), // [O][D] GPR h register write back data.
        .gpr_h_val      ( count_gpr_h_val  ), // [O][1] GPR h register write back enable.
        .gpr_l_dat      ( count_gpr_l_dat  ), // [O][D] GPR l register write back data.
        .gpr_l_val      ( count_gpr_l_val  ), // [O][1] GPR l register write back enable.
        .gpr_o_val      ( count_gpr_o_val  ), // [O][1] GPR OverFlow flag.
        .gpr_z_val      ( count_gpr_z_val  ));// [O][1] GPR zero flag.

    alu_compare
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              ( D                ), // Data Path width in bits.
        .FAST_ADD       ( FAST_ADD         )) // Prefix adder
    u_alu_compare                             //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .instruction    ( rd_instruction   ), // [I][D] Encoded alu Operation Commands from alu Decoder
        .program_counter ( rd_program_counter), // [I][A] Current Program counter
        .gpr_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .gpr_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .gpr_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .gpr_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .gpr_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .gpr_a_dat      ( compare_gpr_a_dat), // [O][D] GPR a register write back data.
        .gpr_a_val      ( compare_gpr_a_val), // [O][1] GPR a register write back enable.
        .gpr_b_dat      ( compare_gpr_b_dat), // [O][D] GPR b register write back data.
        .gpr_b_val      ( compare_gpr_b_val), // [O][1] GPR b register write back enable.
        .gpr_c_dat      ( compare_gpr_c_dat), // [O][D] GPR c register write back data.
        .gpr_c_val      ( compare_gpr_c_val), // [O][1] GPR c register write back enable.
        .gpr_h_dat      ( compare_gpr_h_dat), // [O][D] GPR h register write back data.
        .gpr_h_val      ( compare_gpr_h_val), // [O][1] GPR h register write back enable.
        .gpr_l_dat      ( compare_gpr_l_dat), // [O][D] GPR l register write back data.
        .gpr_l_val      ( compare_gpr_l_val), // [O][1] GPR l register write back enable.
        .gpr_o_val      ( compare_gpr_o_val), // [O][1] GPR OverFlow flag.
        .gpr_z_val      ( compare_gpr_z_val));// [O][1] GPR zero flag.

endmodule : alu
`default_nettype wire
