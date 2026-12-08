//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_register_file.sv
//  Module:      ricoh_5a22_register_file
//  Description:
//      Gate 1 architectural-state storage for the 65C816 core at the heart of the
//      Ricoh 5A22: the 16-bit accumulator (C = B:A), index registers X/Y, stack
//      pointer S, direct-page register D, data/program bank registers DBR/PBR, the
//      program counter PC, the processor-status register P, and the hidden
//      emulation-mode flag E. This module is storage only -- no ALU, no decode, no
//      control sequencing. Each register exposes byte-granular write strobes so a
//      later control unit can perform 8-bit (M/X=1) or 16-bit (M/X=0) writes,
//      including the B/A byte swap used by XBA.
//
//      Width-forcing behavior modeled here (per the WDC 65C816 programmer's model):
//        - While X=1 (i_p[4]), the high bytes of X and Y are held at 8'h00 on every
//          write, regardless of which byte strobes are asserted.
//        - While E=1 (i_e), the high byte of S is held at 8'h01 on every write.
//      All other mode-switch side effects (e.g. the one-time clear performed by
//      SEP #$10) belong to the control unit built in a later gate.
//
//  Date:        2026-07-22
//---------------------------------------------------------------------------------------
`default_nettype none
module ricoh_5a22_register_file
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Accumulator C = B:A (byte strobes: [0]=A/low, [1]=B/high)
    //------------------------------------------//---------------------------------------
    input  wire  [1:0]   i_we_c,                // Byte write-enables for C
    input  wire  [15:0]  i_c,                   // Next C value (byte-selected by i_we_c)
    //------------------------------------------//---------------------------------------
    // Index registers X and Y (byte strobes: [0]=low, [1]=high)
    //------------------------------------------//---------------------------------------
    input  wire  [1:0]   i_we_x,                // Byte write-enables for X
    input  wire  [15:0]  i_x,                   // Next X value
    input  wire  [1:0]   i_we_y,                // Byte write-enables for Y
    input  wire  [15:0]  i_y,                   // Next Y value
    //------------------------------------------//---------------------------------------
    // Stack pointer, direct-page register
    //------------------------------------------//---------------------------------------
    input  wire  [1:0]   i_we_s,                // Byte write-enables for S
    input  wire  [15:0]  i_s,                   // Next S value
    input  wire  [1:0]   i_we_d,                // Byte write-enables for D
    input  wire  [15:0]  i_d,                   // Next D value
    //------------------------------------------//---------------------------------------
    // Bank registers and program counter
    //------------------------------------------//---------------------------------------
    input  wire          i_we_dbr,              // Write-enable for DBR
    input  wire  [7:0]   i_dbr,                 // Next DBR value
    input  wire          i_we_pbr,              // Write-enable for PBR
    input  wire  [7:0]   i_pbr,                 // Next PBR value
    input  wire  [1:0]   i_we_pc,               // Byte write-enables for PC
    input  wire  [15:0]  i_pc,                  // Next PC value
    //------------------------------------------//---------------------------------------
    // Processor status and hidden emulation flag
    //------------------------------------------//---------------------------------------
    input  wire          i_we_p,                // Write-enable for P
    input  wire  [7:0]   i_p,                   // Next P value
    input  wire          i_we_e,                // Write-enable for E (set by XCE)
    input  wire          i_e,                   // Next E value
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [15:0]  o_c,                   // Accumulator C (B:A)
    output logic [15:0]  o_x,                   // Index register X
    output logic [15:0]  o_y,                   // Index register Y
    output logic [15:0]  o_s,                   // Stack pointer S
    output logic [15:0]  o_d,                   // Direct-page register D
    output logic [7:0]   o_dbr,                 // Data bank register
    output logic [7:0]   o_pbr,                 // Program bank register
    output logic [15:0]  o_pc,                  // Program counter
    output logic [7:0]   o_p,                   // Processor status register
    output logic         o_e                    // Hidden emulation-mode flag
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    // 65C816 reset state: emulation mode (E=1), 8-bit accumulator and index (M=X=1),
    // decimal mode cleared, IRQs disabled. P bit order is N V M X D I Z C.
    localparam logic [7:0] RESET_P   = 8'b0011_0100; // N=0 V=0 M=1 X=1 D=0 I=1 Z=0 C=0
    localparam logic       RESET_E   = 1'b1;         // Emulation mode after reset
    localparam logic [15:0] RESET_S  = 16'h01FF;     // Stack pointer after reset

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [15:0] c_c_merged, c_x_merged, c_y_merged, c_s_merged, c_d_merged, c_pc_merged;
    logic        w_x_flag;             // Current (pre-edge) X flag: 1 = 8-bit index
    logic        w_e_flag;             // Current (pre-edge) E flag

    assign w_x_flag = o_p[4];
    assign w_e_flag = o_e;

    //-----------------------------------------------------------------------------------
    // Combinational logic: per-byte merge of current value with the requested write
    //-----------------------------------------------------------------------------------
    assign c_c_merged[7:0]   = i_we_c[0]  ? i_c[7:0]   : o_c[7:0];
    assign c_c_merged[15:8]  = i_we_c[1]  ? i_c[15:8]  : o_c[15:8];

    assign c_x_merged[7:0]   = i_we_x[0]  ? i_x[7:0]   : o_x[7:0];
    assign c_x_merged[15:8]  = w_x_flag   ? 8'h00      : (i_we_x[1] ? i_x[15:8] : o_x[15:8]);

    assign c_y_merged[7:0]   = i_we_y[0]  ? i_y[7:0]   : o_y[7:0];
    assign c_y_merged[15:8]  = w_x_flag   ? 8'h00      : (i_we_y[1] ? i_y[15:8] : o_y[15:8]);

    assign c_s_merged[7:0]   = i_we_s[0]  ? i_s[7:0]   : o_s[7:0];
    assign c_s_merged[15:8]  = w_e_flag   ? 8'h01      : (i_we_s[1] ? i_s[15:8] : o_s[15:8]);

    assign c_d_merged[7:0]   = i_we_d[0]  ? i_d[7:0]   : o_d[7:0];
    assign c_d_merged[15:8]  = i_we_d[1]  ? i_d[15:8]  : o_d[15:8];

    assign c_pc_merged[7:0]  = i_we_pc[0] ? i_pc[7:0]  : o_pc[7:0];
    assign c_pc_merged[15:8] = i_we_pc[1] ? i_pc[15:8] : o_pc[15:8];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : REG_FILE
        if (!i_rst_n) begin
            o_c   <= '0;
            o_x   <= '0;
            o_y   <= '0;
            o_s   <= RESET_S;
            o_d   <= '0;
            o_dbr <= '0;
            o_pbr <= '0;
            o_pc  <= '0;
            o_p   <= RESET_P;
            o_e   <= RESET_E;
        end
        else begin
            o_c  <= c_c_merged;
            o_x  <= c_x_merged;
            o_y  <= c_y_merged;
            o_s  <= c_s_merged;
            o_d  <= c_d_merged;
            o_pc <= c_pc_merged;
            if (i_we_dbr) o_dbr <= i_dbr;
            if (i_we_pbr) o_pbr <= i_pbr;
            if (i_we_p)   o_p   <= i_p;
            if (i_we_e)   o_e   <= i_e;
        end
    end : REG_FILE

endmodule : ricoh_5a22_register_file
`default_nettype wire
