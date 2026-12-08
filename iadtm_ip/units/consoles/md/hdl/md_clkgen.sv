//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_clkgen.sv
//  Module:      md_clkgen
//  Description:
//      Mega Drive clock enables. The whole system runs on the master clock (MCLK,
//      53.693175 MHz NTSC), and every slower clock is a one-MCLK enable pulse made here
//      from two phase counters, mod 7 and mod 15, cleared together by reset:
//
//        o_ce_68k   two per 7 MCLK, phases 0 and 3 of the mod-7 counter (3 and 4
//                   apart): mot_68000's i_ce, one bus state each, so a CPU clock of
//                   MCLK/7 = 7.67 MHz with the uneven phases of the real chip's clock
//        o_ce_fm    MCLK/7 (7.67 MHz), phase 0 of the mod-7 counter: the YM2612 clock
//        o_ce_z80   MCLK/15 (3.58 MHz), phase 0 of the mod-15 counter: the Z80 clock
//        o_ce_psg   MCLK/15, the same pulse as o_ce_z80: the SN76489 clock
//
//      The pixel clock (MCLK/10 in H32, MCLK/8 or /10 in H40) changes within a line,
//      so the VDP makes it itself (Gate 4). MASTER_HZ is 53693175 (NTSC); PAL's
//      53203424 changes nothing here, since the dividers are fixed ratios.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md_clkgen
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    /* verilator lint_off UNUSEDPARAM */
    parameter integer MASTER_HZ = 53693175      // Master clock in Hz (NTSC)
    /* verilator lint_on UNUSEDPARAM */
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Clock enables                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ce_68k,             // 68000 bus state: phases 0 and 3 of 7
    output logic          o_ce_fm,              // YM2612 clock, MCLK / 7
    output logic          o_ce_z80,             // Z80 clock, MCLK / 15
    output logic          o_ce_psg,             // PSG clock, MCLK / 15
    output logic [2:0]    o_phase7,             // Mod-7 phase (for benches)
    output logic [3:0]    o_phase15             // Mod-15 phase (for benches)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] P7_LAST   = 3'd6;    // Mod-7 counter wraps after 6
    localparam logic [2:0] P7_68K_B  = 3'd3;    // Second 68000 bus state of the 7
    localparam logic [3:0] P15_LAST  = 4'd14;   // Mod-15 counter wraps after 14

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [2:0] r_p7;                           // MCLK since the last mod-7 phase 0
    logic [3:0] r_p15;                          // MCLK since the last mod-15 phase 0

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    // Each enable decodes a phase, so it is high for one MCLK; all are low in reset.
    assign o_ce_68k  = i_rst_n && ((r_p7 == 3'd0) || (r_p7 == P7_68K_B));
    assign o_ce_fm   = i_rst_n && (r_p7 == 3'd0);
    assign o_ce_z80  = i_rst_n && (r_p15 == 4'd0);
    assign o_ce_psg  = o_ce_z80;
    assign o_phase7  = r_p7;
    assign o_phase15 = r_p15;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PHASE_COUNT
        if (!i_rst_n) begin
            r_p7  <= 3'd0;
            r_p15 <= 4'd0;
        end
        else begin
            r_p7  <= (r_p7  == P7_LAST ) ? 3'd0 : r_p7  + 3'd1;
            r_p15 <= (r_p15 == P15_LAST) ? 4'd0 : r_p15 + 4'd1;
        end
    end : PHASE_COUNT

endmodule : md_clkgen
`default_nettype wire
