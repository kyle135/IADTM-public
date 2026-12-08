//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        btn4_zedboard.sv
//  Module:      btn4_zedboard
//  Description:
//      Sipeed Tang PMOD-BTN (four keys) test for the Avnet/Digilent ZedBoard, with a
//      Sipeed PMOD-DTx2 on JA as the display (sipeed_dtx2's dtx2_mux). The keys'
//      wiring is not assumed. Each scan lets JB's eight signal lines float on
//      pull-ups once and pulls each low in turn:
//        - a line whose resting level differs from its level at reset is a
//          single-line key: the display shows "b" and its Pmod pin (1-4, 7-9,
//          A = pin 10);
//        - a line that follows another low is a matrix key: the display shows both
//          pins, lower on the left.
//      "--" when nothing is pressed. LD7-LD0 light for each JB line (JB10..JB7,
//      JB4..JB1) taking part, so two keys at once light more LEDs. The resting levels
//      are taken just after reset: press no key while releasing BTNC or loading the
//      image. BTNL / BTNR held: left / right digit only. Runs at 100 MHz from GCLK.
//
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module btn4_zedboard
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     SCAN_TICK    = 1_000,     // 10 us per scan step at 100 MHz
    parameter integer     STABLE_SCANS = 16         // Matching scans before a change shows
)  (//------------------------------------------//---------------------------------------
    // Clock, reset and board I/O               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}
    input  wire  [7:0]    i_sw,                 // SW7-SW0 (unused)
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // Sipeed PMOD-DTx2 on JA                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [6:0]    o_dt_seg,             // {G..A}, active low
    output logic          o_dt_sel,             // High: left digit
    //------------------------------------------//---------------------------------------
    // Sipeed Tang PMOD-BTN on JB               // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire  [7:0]    io_kp                 // {JB10,JB9,JB8,JB7,JB4,JB3,JB2,JB1}
);

    //-----------------------------------------------------------------------------------
    // Reset and synchronisers
    //-----------------------------------------------------------------------------------
    logic [2:0]           r_rst_sync;
    logic [1:0][1:0]      r_btn_s;              // {BTNL, BTNR}
    logic [1:0][7:0]      r_kp_s;
    wire                  w_rst = r_rst_sync[2];

    always_ff @(posedge i_clk_100) begin
        r_rst_sync <= {r_rst_sync[1:0], i_btn_c};
        r_btn_s    <= {r_btn_s[0], i_btn[1:0]};
        r_kp_s     <= {r_kp_s[0], io_kp};
    end

    //-----------------------------------------------------------------------------------
    // JB scan: steps 0-7 pull line 0-7 low, step 8 drives nothing (idle levels);
    // 4 x 10 us per step, 360 us a scan.
    //  - Single-line buttons (to GND or to 3.3 V, as on the Sipeed PMOD-BTN): a line
    //    whose idle level differs from its level at reset ("baseline") is pressed.
    //  - Matrix keys: a line that is high at idle and follows the pulled-low line.
    //-----------------------------------------------------------------------------------
    logic [15:0]          r_tick;
    logic [3:0]           r_line;               // 0-7: line pulled low; 8: idle
    logic [1:0]           r_phase;              // Step within the line; sample at 3
    logic [7:0]           r_idle;               // Idle levels from the last scan
    logic [7:0]           r_base;               // Idle levels at reset
    logic [3:0]           r_base_scans;         // Scans until the baseline is taken
    logic [7:0]           r_hit;                // Lines joined to another this scan
    logic                 r_found;              // A pair is recorded this scan
    logic [2:0]           r_pa, r_pb;           // First pair this scan, r_pa < r_pb
    logic                 r_disp_valid;         // Displayed matrix pair
    logic [2:0]           r_disp_a, r_disp_b;
    logic [7:0]           r_disp_hit;           // Displayed lines (pair or buttons)
    logic [7:0]           r_disp_chg;           // Displayed single-line buttons
    logic [7:0]           r_cand_hit, r_cand_chg; // Candidate result and its repeat count
    logic                 r_cand_valid;
    logic [2:0]           r_cand_a, r_cand_b;
    logic [4:0]           r_cand_count;

    wire  [2:0]           w_l3    = r_line[2:0];
    wire  [7:0]           w_low   = ~r_kp_s[1] & r_idle & ~(8'd1 << w_l3);   // Followed low
    wire  [7:0]           w_above = w_low & ~((8'd2 << w_l3) - 8'd1);        // ...index > line
    wire  [7:0]           w_chg   = (r_base_scans == 4'd0) ? (r_idle ^ r_base) : 8'h00;

    function automatic logic [2:0] lowest(input logic [7:0] v);
        lowest = 3'd0;
        for (int i = 7; i >= 0; i--) if (v[i]) lowest = 3'(i);
    endfunction

    // Drive only the selected line low; the rest float on the XDC pull-ups.
    for (genvar gi = 0; gi < 8; gi++) begin : g_kp_drive
        assign io_kp[gi] = (r_line == 4'(gi)) ? 1'b0 : 1'bz;
    end

    always_ff @(posedge i_clk_100) begin
        if (w_rst) begin
            r_tick <= '0; r_line <= 4'd8; r_phase <= '0;
            r_idle <= 8'hFF; r_base <= 8'hFF; r_base_scans <= 4'd15;
            r_hit <= '0; r_found <= 1'b0; r_pa <= '0; r_pb <= '0;
            r_disp_valid <= 1'b0; r_disp_a <= '0; r_disp_b <= '0;
            r_disp_hit <= '0; r_disp_chg <= '0;
            r_cand_valid <= 1'b0; r_cand_a <= '0; r_cand_b <= '0;
            r_cand_hit <= '0; r_cand_chg <= '0; r_cand_count <= '0;
        end else if (r_tick != 16'(SCAN_TICK - 1)) begin
            r_tick <= r_tick + 16'd1;
        end else begin
            r_tick  <= '0;
            r_phase <= r_phase + 2'd1;
            if (r_phase == 2'd3) begin
                if (r_line != 4'd8) begin
                    // The selected line has been low for 30 us.
                    if (|w_low) r_hit <= r_hit | w_low | (8'd1 << w_l3);
                    if (!r_found && (|w_above)) begin
                        r_found <= 1'b1;
                        r_pa    <= w_l3;
                        r_pb    <= lowest(w_above);
                    end
                    r_line <= r_line + 4'd1;
                end else begin
                    // Idle step: take the levels, then judge the scan just finished.
                    r_idle <= r_kp_s[1];
                    if (r_base_scans != 4'd0) begin
                        r_base_scans <= r_base_scans - 4'd1;
                        r_base       <= r_kp_s[1];
                    end
                    r_hit <= '0; r_found <= 1'b0; r_line <= 4'd0;
                    if (r_found == r_cand_valid && r_hit == r_cand_hit && w_chg == r_cand_chg &&
                        (!r_found || (r_pa == r_cand_a && r_pb == r_cand_b))) begin
                        if (r_cand_count != 5'(STABLE_SCANS)) r_cand_count <= r_cand_count + 5'd1;
                        else begin
                            r_disp_valid <= r_found; r_disp_a <= r_pa; r_disp_b <= r_pb;
                            r_disp_hit   <= r_hit | w_chg;
                            r_disp_chg   <= w_chg;
                        end
                    end else begin
                        r_cand_valid <= r_found; r_cand_a <= r_pa; r_cand_b <= r_pb;
                        r_cand_hit   <= r_hit;   r_cand_chg <= w_chg; r_cand_count <= '0;
                    end
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Display ({G..A}, active low)
    //-----------------------------------------------------------------------------------
    function automatic logic [6:0] hex7(input logic [3:0] d);
        case (d)
            4'h0: hex7 = 7'h40;  4'h1: hex7 = 7'h79;  4'h2: hex7 = 7'h24;  4'h3: hex7 = 7'h30;
            4'h4: hex7 = 7'h19;  4'h5: hex7 = 7'h12;  4'h6: hex7 = 7'h02;  4'h7: hex7 = 7'h78;
            4'h8: hex7 = 7'h00;  4'h9: hex7 = 7'h10;  4'hA: hex7 = 7'h08;  4'hB: hex7 = 7'h03;
            4'hC: hex7 = 7'h46;  4'hD: hex7 = 7'h21;  4'hE: hex7 = 7'h06;  default: hex7 = 7'h0E;
        endcase
    endfunction

    // Line index -> Pmod pin number (1-4, 7-10; 10 shows as A).
    function automatic logic [3:0] pin_of(input logic [2:0] line);
        pin_of = (line < 3'd4) ? 4'(line) + 4'd1 : 4'(line) + 4'd3;
    endfunction

    localparam logic [6:0] DASH = 7'h3F;            // Segment G only
    localparam logic [6:0] L_B  = 7'h03;            // "b"

    logic [6:0]           c_glyph_l, c_glyph_r;
    always_comb begin
        if (|r_disp_chg) begin                      // Single-line key: "b" + pin
            c_glyph_l = L_B;
            c_glyph_r = hex7(pin_of(lowest(r_disp_chg)));
        end else if (r_disp_valid) begin            // Matrix key: its two pins
            c_glyph_l = hex7(pin_of(r_disp_a));
            c_glyph_r = hex7(pin_of(r_disp_b));
        end else begin
            c_glyph_l = DASH;
            c_glyph_r = DASH;
        end
    end

    // SEL high lights the left digit (dtx2_mux default; checked on the board).
    dtx2_mux u_dtx2_mux (
        .i_clk          ( i_clk_100      ), // [I][1] Clock
        .i_rst          ( w_rst          ), // [I][1] Reset
        .i_glyph_l      ( c_glyph_l      ), // [I][7] Left digit
        .i_glyph_r      ( c_glyph_r      ), // [I][7] Right digit
        .i_hold_left    ( r_btn_s[1][1]  ), // [I][1] BTNL
        .i_hold_right   ( r_btn_s[1][0]  ), // [I][1] BTNR
        .o_seg          ( o_dt_seg       ), // [O][7] Segments
        .o_sel          ( o_dt_sel       )); // [O][1] Digit select

    always_ff @(posedge i_clk_100) o_led <= w_rst ? 8'h00 : r_disp_hit;

endmodule
`default_nettype wire
