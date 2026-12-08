//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        glitch_free_clock_mux.sv
//  Module:      glitch_free_clock_mux
//  Description:
//      N-input glitch-free clock multiplexer. Source i drives o_clk only while its
//      enable is high. The enable rises only when i is selected and every other
//      enable has been low for two of source i's rising edges, and it changes on the
//      falling edge of source i, so o_clk is low across a switch and no high or low
//      phase is shorter than half a period of either clock. i_sel must be one-hot
//      (or zero, which stops o_clk) and quasi-static: change it only when o_en
//      matches the previous selection. i_force_off[i] clears source i's enable
//      without a clock edge, so a source that has stopped can be switched away
//      from; doing that can shorten one phase of o_clk, so assert the reset of
//      every domain on o_clk first. The AND-OR output is behavioural RTL: an ASIC
//      build replaces it with technology clock cells (see system/clock_gating_wrapper).
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module glitch_free_clock_mux
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          N      = 2,          // Number of clock sources, at least 2
    parameter int          STAGES = 2           // Synchroniser stages before the enable
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [N-1:0]   i_src_clk,           // Source clocks, mutually asynchronous
    input  wire            i_rst_n,             // Power-on reset, active low, asynchronous
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [N-1:0]   i_sel,               // One-hot source select, quasi-static
    input  wire  [N-1:0]   i_force_off,         // Clear source i's enable, asynchronous
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_clk,               // Selected clock
    output logic [N-1:0]   o_en                 // Source enables (asynchronous to all)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire  [N-1:0]          w_en;                // Per-source enables (gen_src[i].r_en)
    logic [N-1:0]          c_gated;             // Source i AND its enable

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_gated = i_src_clk & w_en;
    assign o_clk   = |c_gated;
    assign o_en    = w_en;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    genvar gi;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_src
            wire                 w_clr;         // Asynchronous clear of this source
            wire                 w_want;        // Selected and every other source off
            (* async_reg = "true" *)
            logic [STAGES-1:0]   r_sync;        // Request synchroniser on source gi
            logic                r_en;          // Enable, changes on the falling edge

            assign w_clr  = ~i_rst_n | i_force_off[gi];
            assign w_want = i_sel[gi] & ~|(w_en & ~(N'(1) << gi));
            assign w_en[gi] = r_en;

            // async reset: clock-domain control at the root of the clock tree. It is
            // cleared at power-on and by i_force_off, both of which must work while
            // source gi is stopped.
            /* verilator lint_off SYNCASYNCNET */
            always_ff @(posedge i_src_clk[gi], posedge w_clr) begin : REQ_SYNC
                if (w_clr) r_sync <= '0;
                else       r_sync <= {r_sync[STAGES-2:0], w_want};
            end : REQ_SYNC

            always_ff @(negedge i_src_clk[gi], posedge w_clr) begin : EN_REG
                if (w_clr) r_en <= 1'b0;
                else       r_en <= r_sync[STAGES-1];
            end : EN_REG
            /* verilator lint_on SYNCASYNCNET */
        end : gen_src
    endgenerate

    //-----------------------------------------------------------------------------------
    // Elaboration checks
    //-----------------------------------------------------------------------------------
    if (N < 2)      begin : gen_bad_n      $error("glitch_free_clock_mux: N < 2");      end
    if (STAGES < 2) begin : gen_bad_stages $error("glitch_free_clock_mux: STAGES < 2"); end

endmodule : glitch_free_clock_mux
`default_nettype wire
