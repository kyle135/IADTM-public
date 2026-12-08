//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_register_file.sv
//  Module:      mot_68000_register_file
//  Description:
//      Motorola 68000 general-register file: eight 32-bit data registers (D0-D7) and
//      seven 32-bit address registers (A0-A6), plus the user/supervisor-banked stack
//      pointer (USP/SSP) that stands in for A7. Two write ports serve the microcoded
//      datapath: port A is the general writeback path, and port B exists so EXG can
//      exchange a register pair in a single cycle. A7 writes route to USP or SSP based
//      on the current SR[S] bit, while dedicated USP/SSP write strobes reach the
//      inactive stack pointer directly for MOVE USP and exception-entry stacking.
//
//  Date:        2026-08-29
//
//
//  31                16 15     8 7      0
// ┌────────────────────┬────────┬────────┐
// │                    │        │        │ D0
// ├────────────────────┼────────┼────────┤
// │                    │        │        │ D1
// ├────────────────────┼────────┼────────┤
// │                    │        │        │ D2
// ├────────────────────┼────────┼────────┤
// │                    │        │        │ D3 
// ├────────────────────┼────────┼────────┤       Data
// │                    │        │        │ D4  Registers
// ├────────────────────┼────────┼────────┤
// │                    │        │        │ D5
// ├────────────────────┼────────┼────────┤
// │                    │        │        │ D6
// ├────────────────────┼────────┼────────┤
// │                    │        │        │ D7
// └────────────────────┴────────┴────────┘
//
//  31                16 15              0
// ┌────────────────────┬────────────────┐
// │                    │                │ A0
// ├────────────────────┼────────────────┤
// │                    │                │ A1
// ├────────────────────┼────────────────┤
// │                    │                │ A2
// ├────────────────────┼────────────────┤
// │                    │                │ A3    Address
// ├────────────────────┼────────────────┤      Registers
// │                    │                │ A4
// ├────────────────────┼────────────────┤
// │                    │                │ A5
// ├────────────────────┼────────────────┤
// │                    │                │ A6
// └────────────────────┴────────────────┘
//
//
//
//┌┐─│└┘├┤┬┴┼
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_register_file
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Register width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low synchronous reset
    input  wire          i_ce,                   // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Mode                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_s,                   // SR[S]: 1=supervisor (A7->SSP), 0=user (A7->USP)
    //------------------------------------------//---------------------------------------
    // Write port A                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  7:0] i_wr_d,                 // One-hot write-enable, D0-D7
    input  wire  [  6:0] i_wr_a,                 // One-hot write-enable, A0-A6
    input  wire          i_wr_a7,                // Write banked A7 (routed to USP or SSP by i_s)
    input  wire          i_wr_usp,               // Direct USP write (bypasses S banking)
    input  wire          i_wr_ssp,               // Direct SSP write (bypasses S banking)
    input  wire  [D-1:0] i_wdat,                // Port-A write data (one target per cycle)
    //------------------------------------------//---------------------------------------
    // Write port B (EXG register exchange)     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  7:0] i_wr_d_b,               // One-hot write-enable, D0-D7
    input  wire  [  6:0] i_wr_a_b,               // One-hot write-enable, A0-A6
    input  wire          i_wr_a7_b,              // Write banked A7 (routed to USP or SSP by i_s)
    input  wire  [D-1:0] i_wdat_b,              // Port-B write data (one target per cycle)
    //------------------------------------------//---------------------------------------
    // Read ports (continuous)                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_d   [0:7],            // D0-D7
    output logic [D-1:0] o_a   [0:6],            // A0-A6
    output logic [D-1:0] o_usp,                  // User stack pointer
    output logic [D-1:0] o_ssp,                  // Supervisor stack pointer
    output logic [D-1:0] o_a7                    // Banked A7 (o_ssp if i_s else o_usp)
);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_a7 = i_s ? o_ssp : o_usp;           // A7 reads the currently banked stack pointer

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : D_REGS
        if (!i_rst_n) begin
            for (int i = 0; i < 8; i++) o_d[i] <= '0;
        end
        else if (i_ce) begin
            for (int i = 0; i < 8; i++) begin
                if      (i_wr_d_b[i]) o_d[i] <= i_wdat_b;
                else if (i_wr_d  [i]) o_d[i] <= i_wdat;
            end
        end
    end : D_REGS

    always_ff @(posedge i_clk or negedge i_rst_n) begin : A_REGS
        if (!i_rst_n) begin
            for (int i = 0; i < 7; i++) o_a[i] <= '0;
        end
        else if (i_ce) begin
            for (int i = 0; i < 7; i++) begin
                if      (i_wr_a_b[i]) o_a[i] <= i_wdat_b;
                else if (i_wr_a  [i]) o_a[i] <= i_wdat;
            end
        end
    end : A_REGS

    // USP/SSP reset to 0 as a placeholder: the datasheet-defined reset value (SSP loaded
    // from vector 0) requires the fetch front end (Gate 2) and bus sequencing (Gate 9),
    // which drive i_wr_ssp with the fetched vector during the reset exception sequence.
    always_ff @(posedge i_clk or negedge i_rst_n) begin : SP_BANK
        if (!i_rst_n) begin
            o_usp <= '0;
            o_ssp <= '0;
        end
        else if (i_ce) begin
            if      (i_wr_a7_b && !i_s) o_usp <= i_wdat_b;
            else if (i_wr_usp)          o_usp <= i_wdat;
            else if (i_wr_a7   && !i_s) o_usp <= i_wdat;

            if      (i_wr_a7_b && i_s)  o_ssp <= i_wdat_b;
            else if (i_wr_ssp)          o_ssp <= i_wdat;
            else if (i_wr_a7   && i_s)  o_ssp <= i_wdat;
        end
    end : SP_BANK

endmodule : mot_68000_register_file
`default_nettype wire
