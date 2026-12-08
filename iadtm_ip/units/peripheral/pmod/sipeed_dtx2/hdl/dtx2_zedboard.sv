//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dtx2_zedboard.sv
//  Module:      dtx2_zedboard
//  Description:
//      Sipeed PMOD-DTx2 test for the Avnet/Digilent ZedBoard, the counterpart of
//      dtx2_demo (Basys 2). The module plugs straight into JA (both rows). BTNU steps
//      the mode (reset starts at 0); LD7-LD5 show the mode number:
//        0  raw: no multiplexing; SW7 drives the SEL pin's level (up = left
//           digit on the ZedBoard), SW6-SW0 drive segments G-A (switch up =
//           segment on), to map each pin by hand
//        1  hex value of SW7-SW4 (left) and SW3-SW0 (right)
//        2  decimal count 00-99, 4 steps a second
//        3  segment walk A, B, C, D, E, F, G on both digits (wiring check)
//        4  every segment on ("88")
//      BTNL held: left digit only; BTNR held: right digit only (SEL check; not in
//      mode 0). BTNC is reset. LD4-LD0 mirror SW4-SW0. Runs at 100 MHz from GCLK.
//
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module dtx2_zedboard
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     DEBOUNCE_TICKS = 1_000_000,   // 10 ms at 100 MHz
    parameter integer     STEP_TICKS     = 25_000_000   // 4 steps a second
)  (//------------------------------------------//---------------------------------------
    // Clock, reset and board I/O               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}
    input  wire  [7:0]    i_sw,                 // SW7-SW0
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // Sipeed PMOD-DTx2 on JA                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [6:0]    o_dt_seg,             // {G..A}, active low
    output logic          o_dt_sel              // High: left digit
);

    //-----------------------------------------------------------------------------------
    // Reset and synchronisers
    //-----------------------------------------------------------------------------------
    logic [2:0]           r_rst_sync;
    logic [1:0][3:0]      r_btn_s;
    logic [1:0][7:0]      r_sw_s;
    wire                  w_rst = r_rst_sync[2];

    always_ff @(posedge i_clk_100) begin
        r_rst_sync <= {r_rst_sync[1:0], i_btn_c};
        r_btn_s    <= {r_btn_s[0], i_btn};
        r_sw_s     <= {r_sw_s[0], i_sw};
    end

    //-----------------------------------------------------------------------------------
    // BTNU: sampled every 10 ms (debounce); a press steps the mode
    //-----------------------------------------------------------------------------------
    logic [19:0]          r_db;
    logic                 r_up_q;
    logic [2:0]           r_mode;

    always_ff @(posedge i_clk_100) begin
        if (w_rst) begin
            r_db <= '0; r_up_q <= 1'b0; r_mode <= '0;
        end else if (r_db != 20'(DEBOUNCE_TICKS - 1)) begin
            r_db <= r_db + 20'd1;
        end else begin
            r_db   <= '0;
            r_up_q <= r_btn_s[1][3];
            if (r_btn_s[1][3] && !r_up_q) r_mode <= (r_mode == 3'd4) ? 3'd0 : r_mode + 3'd1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Count and segment walk
    //-----------------------------------------------------------------------------------
    logic [24:0]          r_step;
    logic [3:0]           r_ones, r_tens;
    logic [2:0]           r_walk;

    always_ff @(posedge i_clk_100) begin
        if (w_rst) begin
            r_step <= '0; r_ones <= '0; r_tens <= '0; r_walk <= '0;
        end else if (r_step != 25'(STEP_TICKS - 1)) begin
            r_step <= r_step + 25'd1;
        end else begin
            r_step <= '0;
            r_walk <= (r_walk == 3'd6) ? 3'd0 : r_walk + 3'd1;
            if (r_ones == 4'd9) begin
                r_ones <= '0;
                r_tens <= (r_tens == 4'd9) ? 4'd0 : r_tens + 4'd1;
            end else r_ones <= r_ones + 4'd1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Glyphs ({G..A}, active low) and the module
    //-----------------------------------------------------------------------------------
    function automatic logic [6:0] hex7(input logic [3:0] d);
        case (d)
            4'h0: hex7 = 7'h40;  4'h1: hex7 = 7'h79;  4'h2: hex7 = 7'h24;  4'h3: hex7 = 7'h30;
            4'h4: hex7 = 7'h19;  4'h5: hex7 = 7'h12;  4'h6: hex7 = 7'h02;  4'h7: hex7 = 7'h78;
            4'h8: hex7 = 7'h00;  4'h9: hex7 = 7'h10;  4'hA: hex7 = 7'h08;  4'hB: hex7 = 7'h03;
            4'hC: hex7 = 7'h46;  4'hD: hex7 = 7'h21;  4'hE: hex7 = 7'h06;  default: hex7 = 7'h0E;
        endcase
    endfunction

    logic [6:0]           c_glyph_l, c_glyph_r;
    wire  [6:0]           w_mux_seg;
    wire                  w_mux_sel;
    always_comb begin
        case (r_mode)
            3'd1:    begin c_glyph_l = hex7(r_sw_s[1][7:4]); c_glyph_r = hex7(r_sw_s[1][3:0]); end
            3'd2:    begin c_glyph_l = hex7(r_tens);         c_glyph_r = hex7(r_ones);         end
            3'd3:    begin c_glyph_l = ~(7'd1 << r_walk);    c_glyph_r = ~(7'd1 << r_walk);    end
            default: begin c_glyph_l = 7'h00;                c_glyph_r = 7'h00;                end
        endcase
    end

    // SEL high lights the left digit (dtx2_mux default; checked on the board).
    dtx2_mux u_dtx2_mux (
        .i_clk          ( i_clk_100      ), // [I][1] Clock
        .i_rst          ( w_rst          ), // [I][1] Reset
        .i_glyph_l      ( c_glyph_l      ), // [I][7] Left digit
        .i_glyph_r      ( c_glyph_r      ), // [I][7] Right digit
        .i_hold_left    ( r_btn_s[1][1]  ), // [I][1] BTNL
        .i_hold_right   ( r_btn_s[1][0]  ), // [I][1] BTNR
        .o_seg          ( w_mux_seg      ), // [O][7] Segments
        .o_sel          ( w_mux_sel      )); // [O][1] Digit select

    // Mode 0 drives the pins straight from the switches.
    always_ff @(posedge i_clk_100) begin
        if (w_rst) begin
            o_dt_seg <= 7'h7F;
            o_dt_sel <= 1'b0;
        end else if (r_mode == 3'd0) begin
            o_dt_seg <= ~r_sw_s[1][6:0];
            o_dt_sel <= r_sw_s[1][7];
        end else begin
            o_dt_seg <= w_mux_seg;
            o_dt_sel <= w_mux_sel;
        end
    end

    always_ff @(posedge i_clk_100) o_led <= w_rst ? 8'h00 : {r_mode, r_sw_s[1][4:0]};

endmodule
`default_nettype wire
