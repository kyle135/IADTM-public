//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
//
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     registers
// Description:     General Purpose registers for MIPS 32-bit CPU (HDL)
//
//                  Shadow register sets (FEAT-051 step 4): with SETS = 2 or 4 the file
//                  holds SETS banks of R registers, entry {set, register}, so set 0 is
//                  entries 0..R-1 as with SETS = 1. The three operand reads use rd_set
//                  (SRSCtl.CSS); the write goes to wb_c_set; a fourth read, ss_adr in
//                  set ss_set, serves RDPGPR in EX. With SETS = 1 every set input is
//                  ignored and ss_dat reads 0.
//---------------------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module registers
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Description(s)
    //---------------------------------------//------------------------------------------
    parameter integer   D = 32,              // Data path width in bits
    parameter integer   A = 32,              // Address width in bits
    parameter integer   I = 16,              // Immediate field width in bits
    parameter integer   T = 26,              // Target field width in bits
    parameter integer   R = 32,              // Number of GPR registers
    parameter integer   O = clog2(R),       // GPR Address width in bits
    parameter integer   SETS = 1             // Shadow register sets: 1 (none), 2 or 4
)  (//---------------------------------------//------------------------------------------
    // Global Signals                        // Description(s) 
    //---------------------------------------//------------------------------------------
    input  wire         i_clk,                 // Core Clock
    input  wire         i_rst_n,                // Asynchronous Reset, Synchronous Set (Active-Low)
    //---------------------------------------//--------------------------------------
    // Pipeline Control                      // Direction, Size & Description(s)
    //---------------------------------------//----------------------------------------
    output wire         id_stall,            // Stall the ID/RD Pipeline Register
    output wire         id_flush,            // Flush the ID/RD Pipeline Register
    input  wire         rd_stall,            // Stall the ID/RD Pipeline Register
    input  wire         rd_flush,            // Flush the ID/RD Pipeline Register
    //---------------------------------------//------------------------------------------
    // Decoded instruction Inputs            // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire [D-1:0] id_instruction,      // The thing we are decoding.
    input  wire         id_instruction_valid, // Indicates that the instruction is valid.    
    input  wire [O-1:0] id_a_adr,            // GPR A Address
    input  wire [O-1:0] id_b_adr,            // GPR B Address
    input  wire [O-1:0] id_c_adr,            // GPR Write Address
    input  wire [I-1:0] id_immediate,        // Immediate value
    input  wire [A-1:0] id_program_counter,   // Program counter
    input  wire         id_zero,             // instruction is zero
    input  wire         id_jump,             // jump instruction
    input  wire [T-1:0] id_target,           // Target address for jumps
    input  wire         id_branch,           // branch instruction
    //---------------------------------------//------------------------------------------
    // Decoded instruction Outputs           // Description(s)
    //---------------------------------------//------------------------------------------
    output reg  [D-1:0] rd_instruction,      // The thing we are decoding.
    output reg          rd_instruction_valid, // Indicates that the instruction is valid.    
    output reg  [O-1:0] rd_a_adr,            // GPR A Address
    output reg  [O-1:0] rd_b_adr,            // GPR B Address
    output reg  [O-1:0] rd_c_adr,            // GPR Write Address
    output reg  [I-1:0] rd_immediate,        // Immediate value
    output reg  [A-1:0] rd_program_counter,   // Program counter
    output reg          rd_zero,             // instruction is zero
    output reg          rd_jump,             // jump instruction
    output reg  [T-1:0] rd_target,           // Target address for jumps
    output reg          rd_branch,           // branch instruction   
    //---------------------------------------//------------------------------------------
    // Current                               // Description(s)
    //---------------------------------------//------------------------------------------
    output reg  [D-1:0] rd_a_dat,            // First alu operand
    output reg  [D-1:0] rd_b_dat,            // Second alu Operand
    output reg  [D-1:0] rd_c_dat,            // Third alu Operand
    output reg  [D-1:0] rd_h_dat,            // Register Hi
    output reg  [D-1:0] rd_l_dat,            // Register L
    //---------------------------------------//------------------------------------------
    // Next                                  // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire [O-1:0] wb_c_adr,            // Next GPR C Register Address
    input  wire [D-1:0] wb_c_dat,            // Next GPR C Register Data
    input  wire         wb_c_val,            // Next GPR C Register Write Enable
    input  wire [  3:0] wb_c_sel,            // Byte Selects for register writes.
    input  wire [D-1:0] wb_h_dat,            // Special Purpose Register Hi Data
    input  wire         wb_h_val,            // Special Purpose Register Hi Valid
    input  wire [D-1:0] wb_l_dat,            // Special Purpose Register Lo Data
    input  wire         wb_l_val,            // Special Purpose Register Lo Valid
    //---------------------------------------//------------------------------------------
    // Shadow register sets                  // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire [  1:0] rd_set,              // Set the operand reads use (SRSCtl.CSS)
    input  wire [  1:0] wb_c_set,            // Set the GPR C write goes to
    input  wire [  1:0] ss_set,              // Set of the RDPGPR read (SRSCtl.PSS)
    input  wire [O-1:0] ss_adr,              // Register of the RDPGPR read (rt)
    output wire [D-1:0] ss_dat,              // RDPGPR read data
    //---------------------------------------//------------------------------------------
    // The load slot (mips32_1 LOAD_SLOT)    // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire         sl_byp_v,            // A load's value reaches RD's operands...
    input  wire [O-1:0] sl_byp_adr,          // ...for this register (below a write from EX)
    input  wire [D-1:0] sl_byp_dat           // (tie all three to 0 without LOAD_SLOT)
);   
   
    //-----------------------------------------------------------------------------------
    // Local net declarations
    //-----------------------------------------------------------------------------------
    reg [D-1:0] h, l;
    // Shadow sets: entry {set, register}; SB set bits, RS entries in all
    localparam integer SB = (SETS > 2) ? 2 : 1;
    localparam integer RS = R * SETS;
    localparam integer IW = (SETS > 1) ? (O + SB) : O;
    wire [IW-1:0] c_a_ix, c_b_ix, c_c_ix, c_w_ix, c_s_ix;  // entry of each read and the write
    // The write lands in the set operand reads see (else there is no WB->RD bypass)
    wire c_wb_same_set = (SETS == 1) || (wb_c_set[SB-1:0] == rd_set[SB-1:0]);
    // Read addresses: the instruction entering RD, or the held one while stalled.
    wire [O-1:0] c_a_ra = rd_stall ? rd_a_adr : id_a_adr;
    wire [O-1:0] c_b_ra = rd_stall ? rd_b_adr : id_b_adr;
    wire [O-1:0] c_c_ra = rd_stall ? rd_c_adr : id_c_adr;
    wire [D-1:0] c_gpr_a;                       // GPR contents at the three read addresses
    wire [D-1:0] c_gpr_b;
    wire [D-1:0] c_gpr_c;
    generate
        if (SETS > 1) begin : g_sets
            assign c_a_ix = {rd_set[SB-1:0], c_a_ra};
            assign c_b_ix = {rd_set[SB-1:0], c_b_ra};
            assign c_c_ix = {rd_set[SB-1:0], c_c_ra};
            assign c_w_ix = {wb_c_set[SB-1:0], wb_c_adr};
            assign c_s_ix = {ss_set[SB-1:0], ss_adr};
        end else begin : g_one_set
            assign c_a_ix = c_a_ra;
            assign c_b_ix = c_b_ra;
            assign c_c_ix = c_c_ra;
            assign c_w_ix = wb_c_adr;
            assign c_s_ix = ss_adr;
        end
    endgenerate
`ifdef XILINX_ISE
    // XST builds the GPRs as LUT RAM only without a reset and with byte writes split
    // into separate arrays; with the reset loop and byte-enabled writes below it
    // made 1024 flip-flops and three 32-bit 32:1 read multiplexers. The registers
    // are zero after configuration, not after a later reset; $0 is never written, so
    // it reads 0. The initial block is the RAMs' INIT value: a documented exception
    // to CODING_STANDARDS.md's no-initial rule, since a RAM cannot be cleared in a
    // reset branch.
    reg [7:0] r_gpr_b0 [0:RS-1];
    reg [7:0] r_gpr_b1 [0:RS-1];
    reg [7:0] r_gpr_b2 [0:RS-1];
    reg [7:0] r_gpr_b3 [0:RS-1];
    initial begin : GPR_INIT
        for (int gi = 0; gi < RS; gi++) begin
            r_gpr_b0[gi] = 8'h00;
            r_gpr_b1[gi] = 8'h00;
            r_gpr_b2[gi] = 8'h00;
            r_gpr_b3[gi] = 8'h00;
        end
    end : GPR_INIT
    assign c_gpr_a = {r_gpr_b3[c_a_ix], r_gpr_b2[c_a_ix], r_gpr_b1[c_a_ix], r_gpr_b0[c_a_ix]};
    assign c_gpr_b = {r_gpr_b3[c_b_ix], r_gpr_b2[c_b_ix], r_gpr_b1[c_b_ix], r_gpr_b0[c_b_ix]};
    assign c_gpr_c = {r_gpr_b3[c_c_ix], r_gpr_b2[c_c_ix], r_gpr_b1[c_c_ix], r_gpr_b0[c_c_ix]};
    assign ss_dat  = (SETS > 1) ? {r_gpr_b3[c_s_ix], r_gpr_b2[c_s_ix], r_gpr_b1[c_s_ix], r_gpr_b0[c_s_ix]}
                                : {D{1'b0}};
    // No reset: a RAM (see above).
    always_ff @(posedge i_clk) begin : GPR_WRITE
        if (wb_c_val & (wb_c_adr != {O{1'b0}})) begin
            if (wb_c_sel[0]) r_gpr_b0[c_w_ix] <= wb_c_dat[ 7: 0];
            if (wb_c_sel[1]) r_gpr_b1[c_w_ix] <= wb_c_dat[15: 8];
            if (wb_c_sel[2]) r_gpr_b2[c_w_ix] <= wb_c_dat[23:16];
            if (wb_c_sel[3]) r_gpr_b3[c_w_ix] <= wb_c_dat[31:24];
        end
    end : GPR_WRITE
`else
    reg [D-1:0] gpr [RS-1:0];
    assign c_gpr_a = gpr[c_a_ix];
    assign c_gpr_b = gpr[c_b_ix];
    assign c_gpr_c = gpr[c_c_ix];
    assign ss_dat  = (SETS > 1) ? gpr[c_s_ix] : {D{1'b0}};
`endif

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign id_stall = rd_stall;
    assign id_flush = rd_flush;

    //-----------------------------------------------------------------------------------
    // Synchronous Logic
    //-----------------------------------------------------------------------------------    
    always@(posedge i_clk)
        if (~i_rst_n || rd_flush) begin
            rd_instruction <= {D{1'b0}};
            rd_instruction_valid <= 1'b0;
            rd_a_adr <= {O{1'b0}};
            rd_b_adr <= {O{1'b0}};
            rd_c_adr <= {O{1'b0}}; 
            rd_immediate <= {I{1'b0}};
            rd_program_counter <= {A{1'b0}};
            rd_zero <= 1'b0;
            rd_jump <= 1'b0;
            rd_target <= {T{1'b0}};
            rd_branch <= 1'b0;
        end
        else if (~rd_stall) begin
            rd_instruction <= id_instruction;
            rd_instruction_valid <= id_instruction_valid;
            rd_a_adr <= id_a_adr;
            rd_b_adr <= id_b_adr;
            rd_c_adr <= id_c_adr; 
            rd_immediate <= id_immediate;
            rd_program_counter <= id_program_counter;
            rd_zero <= id_zero;
            rd_jump <= id_jump;
            rd_target <= id_target;
            rd_branch <= id_branch;
        end

    always@(posedge i_clk, negedge i_rst_n) begin : READ_BLOCK
        if (~i_rst_n) begin
            rd_a_dat <= {D{1'b0}};
            rd_b_dat <= {D{1'b0}};
            rd_c_dat <= {D{1'b0}};
            rd_h_dat <= {D{1'b0}};
            rd_l_dat <= {D{1'b0}};
        end
        else begin
            // Capture operand values for the instruction entering RD this cycle
            // (use ID addresses), but keep operands aligned to held RD control
            // while stalled (use latched RD addresses).
            // A load in the slot (LOAD_SLOT) reaches them too as its value arrives and while
            // it waits for the write port; a write from EX in the same clock is later and wins.
            rd_a_dat <= (wb_c_val && c_wb_same_set && (wb_c_adr != {O{1'b0}}) && (wb_c_adr == c_a_ra))
                        ? wb_c_dat
                        : (sl_byp_v && (sl_byp_adr != {O{1'b0}}) && (sl_byp_adr == c_a_ra)) ? sl_byp_dat : c_gpr_a;
            rd_b_dat <= (wb_c_val && c_wb_same_set && (wb_c_adr != {O{1'b0}}) && (wb_c_adr == c_b_ra))
                        ? wb_c_dat
                        : (sl_byp_v && (sl_byp_adr != {O{1'b0}}) && (sl_byp_adr == c_b_ra)) ? sl_byp_dat : c_gpr_b;
            rd_c_dat <= (wb_c_val && c_wb_same_set && (wb_c_adr != {O{1'b0}}) && (wb_c_adr == c_c_ra))
                        ? wb_c_dat
                        : (sl_byp_v && (sl_byp_adr != {O{1'b0}}) && (sl_byp_adr == c_c_ra)) ? sl_byp_dat : c_gpr_c;
            rd_h_dat <= wb_h_val ? wb_h_dat : h;
            rd_l_dat <= wb_l_val ? wb_l_dat : l;
        end
    end : READ_BLOCK
   
    always@(posedge i_clk, negedge i_rst_n) begin : WRITE_BLOCK
        if (~i_rst_n) begin
`ifndef XILINX_ISE
            for (int i = 0; i < RS; i = i + 1)
                gpr[i] <= {D{1'b0}};
`endif
            h <= {D{1'b0}};
            l <= {D{1'b0}};
        end
        else begin
            // WB commits must not be blocked by RD-stage stalls; older pipeline
            // results still need to retire while front-end is held.
`ifndef XILINX_ISE
            if (wb_c_val & (wb_c_adr != {O{1'b0}})) begin
                if (wb_c_sel[0]) gpr[c_w_ix][ 7: 0] <= wb_c_dat[ 7: 0];
                if (wb_c_sel[1]) gpr[c_w_ix][15: 8] <= wb_c_dat[15: 8];
                if (wb_c_sel[2]) gpr[c_w_ix][23:16] <= wb_c_dat[23:16];
                if (wb_c_sel[3]) gpr[c_w_ix][31:24] <= wb_c_dat[31:24];
            end
`endif
            if (wb_h_val) h <= wb_h_dat;
            if (wb_l_val) l <= wb_l_dat;
        end
    end : WRITE_BLOCK


endmodule : registers
`default_nettype wire
