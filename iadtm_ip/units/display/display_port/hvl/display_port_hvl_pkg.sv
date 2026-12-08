//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        display_port_hvl_pkg.sv
//  Package:     display_port_hvl_pkg
//  Description:
//      Shared verification code for the DisplayPort benches and sink model: the scoreboard,
//      8b/10b symbol helpers, 8b/10b symbol and control-character constants, and the DPCD
//      addresses the link trainer uses. Compiled before every bench (the file lists sort
//      this file first). Plain SystemVerilog, no UVM.
//---------------------------------------------------------------------------------------
package display_port_hvl_pkg;

    //-------------------------------------------------------------------------------
    // Control characters, {HGF, EDCBA}
    //-------------------------------------------------------------------------------
    localparam logic [7:0] K28_5 = 8'hBC;
    localparam logic [7:0] K28_0 = 8'h1C;
    localparam logic [7:0] K23_7 = 8'hF7;
    localparam logic [7:0] K27_7 = 8'hFB;
    localparam logic [7:0] K29_7 = 8'hFD;
    localparam logic [7:0] K30_7 = 8'hFE;

    // Symbols in {j,h,g,f,i,e,d,c,b,a} order (bit 0 = `a`, sent first)
    localparam logic [9:0] SYM_D10_2  = 10'h2AA;  // either running disparity
    localparam logic [9:0] SYM_K28_5N = 10'h17C;  // K28.5 at RD-
    localparam logic [9:0] SYM_K28_5P = 10'h283;  // K28.5 at RD+

    //-------------------------------------------------------------------------------
    // DPCD addresses used by link training
    //-------------------------------------------------------------------------------
    localparam logic [19:0] DPCD_REV            = 20'h00000;
    localparam logic [19:0] DPCD_MAX_LINK_RATE  = 20'h00001;
    localparam logic [19:0] DPCD_MAX_LANE_COUNT = 20'h00002;
    localparam logic [19:0] DPCD_RD_INTERVAL    = 20'h0000E;
    localparam logic [19:0] DPCD_LINK_BW_SET    = 20'h00100;
    localparam logic [19:0] DPCD_LANE_COUNT_SET = 20'h00101;
    localparam logic [19:0] DPCD_TRAINING_PAT   = 20'h00102;
    localparam logic [19:0] DPCD_TRAINING_LANE0 = 20'h00103;
    localparam logic [19:0] DPCD_LANE0_1_STATUS = 20'h00202;
    localparam logic [19:0] DPCD_SET_POWER      = 20'h00600;

    //-------------------------------------------------------------------------------
    // Symbol helpers
    //-------------------------------------------------------------------------------
    // The code tables write `a` on the left; the wire word holds it in bit 0.
    function automatic logic [9:0] rev10(input logic [9:0] s);
        for (int n = 0; n < 10; n++) rev10[n] = s[9 - n];
    endfunction

    function automatic int ones10(input logic [9:0] s);
        ones10 = 0;
        for (int n = 0; n < 10; n++) if (s[n]) ones10++;
    endfunction

    // Valid K characters: K28.0-K28.7, K23.7, K27.7, K29.7, K30.7
    function automatic logic is_valid_k(input logic [7:0] d);
        is_valid_k = (d[4:0] == 5'd28) ||
                     (d[7:5] == 3'd7 && (d[4:0] == 5'd23 || d[4:0] == 5'd27 ||
                                         d[4:0] == 5'd29 || d[4:0] == 5'd30));
    endfunction

    // Symbol disparity: ones minus zeros (0, +2 or -2 for a legal symbol)
    function automatic int sym_disparity(input logic [9:0] s);
        sym_disparity = 2 * ones10(s) - 10;
    endfunction

    // Longest run of equal bits in the transmit order of a 10-bit symbol
    function automatic int run_length10(input logic [9:0] s);
        int cur = 1;
        run_length10 = 1;
        for (int n = 1; n < 10; n++) begin
            cur = (s[n] == s[n - 1]) ? cur + 1 : 1;
            if (cur > run_length10) run_length10 = cur;
        end
    endfunction

    //-------------------------------------------------------------------------------
    // Scoreboard
    //-------------------------------------------------------------------------------
    class dp_scoreboard;
        int pass_cnt = 0;
        int fail_cnt = 0;

        function void check(input string name, input bit ok, input time t = 0);
            if (ok) pass_cnt++;
            else begin
                fail_cnt++;
                $display("FAIL: %s  (t=%0t)", name, t);
            end
        endfunction
    endclass : dp_scoreboard

endpackage : display_port_hvl_pkg
