//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International 
//
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     registers
// Description:     General Purpose registers for MIPS 32-bit CPU (HDL)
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
    parameter integer   O = clog2(R)        // GPR Address width in bits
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
    input  wire         wb_l_val             // Special Purpose Register Lo Valid    
);   
   
    //-----------------------------------------------------------------------------------
    // Local net declarations
    //-----------------------------------------------------------------------------------
    reg [D-1:0] gpr [R-1:0];
    reg [D-1:0] h, l;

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
            rd_a_dat <= (wb_c_val && (wb_c_adr != {O{1'b0}})
                        && (wb_c_adr == (rd_stall ? rd_a_adr : id_a_adr)))
                        ? wb_c_dat : gpr[rd_stall ? rd_a_adr : id_a_adr];
            rd_b_dat <= (wb_c_val && (wb_c_adr != {O{1'b0}})
                        && (wb_c_adr == (rd_stall ? rd_b_adr : id_b_adr)))
                        ? wb_c_dat : gpr[rd_stall ? rd_b_adr : id_b_adr];
            rd_c_dat <= (wb_c_val && (wb_c_adr != {O{1'b0}})
                        && (wb_c_adr == (rd_stall ? rd_c_adr : id_c_adr)))
                        ? wb_c_dat : gpr[rd_stall ? rd_c_adr : id_c_adr];
            rd_h_dat <= wb_h_val ? wb_h_dat : h;
            rd_l_dat <= wb_l_val ? wb_l_dat : l;
        end
    end : READ_BLOCK
   
    always@(posedge i_clk, negedge i_rst_n) begin : WRITE_BLOCK
        if (~i_rst_n) begin
            for (int i = 0; i < R; i = i + 1)
                gpr[i] <= {D{1'b0}};
            h <= {D{1'b0}};
            l <= {D{1'b0}};
        end
        else begin
            // WB commits must not be blocked by RD-stage stalls; older pipeline
            // results still need to retire while front-end is held.
            if (wb_c_val & (wb_c_adr != {O{1'b0}})) begin
                if (wb_c_sel[0]) gpr[wb_c_adr][ 7: 0] <= wb_c_dat[ 7: 0];
                if (wb_c_sel[1]) gpr[wb_c_adr][15: 8] <= wb_c_dat[15: 8];
                if (wb_c_sel[2]) gpr[wb_c_adr][23:16] <= wb_c_dat[23:16];
                if (wb_c_sel[3]) gpr[wb_c_adr][31:24] <= wb_c_dat[31:24];
            end
            if (wb_h_val) h <= wb_h_dat;
            if (wb_l_val) l <= wb_l_dat;
        end
    end : WRITE_BLOCK


endmodule : registers
`default_nettype wire
