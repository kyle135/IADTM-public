//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_clkgen.sv
//  Module:      ng_clkgen
//  Description:
//      Neo Geo clock enables. The whole system runs on the master clock, and every
//      slower clock is a one-master-clock enable pulse made here from one mod-12 phase
//      counter, so the enables keep a fixed phase to one another: all three fire
//      together at phase 0. The 68000 needs no enable, since mot_68000 takes the master
//      clock as its bus-state clock and divides by 2 itself (12 MHz CPU clock).
//
//        o_ce_ym    master / 3   8 MHz   YM2610   (phases 0, 3, 6, 9)
//        o_ce_pix   master / 4   6 MHz   pixel    (phases 0, 4, 8)
//        o_ce_z80   master / 6   4 MHz   Z80      (phases 0, 6)
//
//      MASTER_HZ is 24167829 on AES and 24000000 on MVS. The dividers are fixed ratios,
//      so it changes nothing at Gate 1; it records the intended clock for the board
//      wrapper and for later gates that time in seconds (the watchdog at Gate 2).
//
//  Date:        2026-11-08
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_clkgen
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    /* verilator lint_off UNUSEDPARAM */
    parameter integer MASTER_HZ = 24167829      // Master clock in Hz (AES; MVS is 24 MHz)
    /* verilator lint_on UNUSEDPARAM */
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Clock enables                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ce_ym,              // YM2610 enable, master / 3
    output logic          o_ce_pix,             // Pixel enable, master / 4
    output logic          o_ce_z80,             // Z80 enable, master / 6
    output logic [3:0]    o_phase               // Phase counter, 0-11 (for benches)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] PHASES = 4'd12;      // Least common multiple of 3, 4 and 6

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [3:0] r_phase;                        // Master clocks since the last phase 0

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Enables decode the phase directly, so each is high for one master clock.
    always_comb begin : ENABLE_DECODE
        o_ce_ym  = 1'b0;
        o_ce_pix = 1'b0;
        o_ce_z80 = 1'b0;
        if (i_rst_n) begin
            case (r_phase)
                4'd0:    begin o_ce_ym = 1'b1; o_ce_pix = 1'b1; o_ce_z80 = 1'b1; end
                4'd3:    o_ce_ym  = 1'b1;
                4'd4:    o_ce_pix = 1'b1;
                4'd6:    begin o_ce_ym = 1'b1; o_ce_z80 = 1'b1; end
                4'd8:    o_ce_pix = 1'b1;
                4'd9:    o_ce_ym  = 1'b1;
                default: ;
            endcase
        end
    end : ENABLE_DECODE

    assign o_phase = r_phase;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PHASE_COUNT
        if (!i_rst_n) begin
            r_phase <= 4'd0;
        end
        else begin
            r_phase <= (r_phase == PHASES - 4'd1) ? 4'd0 : r_phase + 4'd1;
        end
    end : PHASE_COUNT

endmodule : ng_clkgen
`default_nettype wire
