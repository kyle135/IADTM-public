//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sd_zedboard.sv
//  Module:      sd_zedboard
//  Description:
//      Sipeed PMOD_TF-CARD on the Avnet/Digilent ZedBoard: iCESugar_sd_reader's
//      sd_reader (block 0, SPI mode, read only) with the module in JC and a Sipeed
//      PMOD-DTx2 in JA as the display. An MMCM makes sd_reader's 50 MHz clock from
//      GCLK (SPI at 250 kHz, as on the Basys 2).
//
//      The module's pin order is not assumed (its silkscreen order did not hold for
//      the DTx2). After reset the design finds it:
//        1. 10 ms with JC's eight lines floating on pull-ups; a line that reads low
//           (card detect, closed by an inserted card) is never driven.
//        2. For each way of putting CS, SCLK, MOSI and MISO on four of the other
//           lines (up to 1,680), 80 clocks with CS high, then CMD0 with CS low and
//           up to 16 bytes of reply: an 0x01 byte (R1, idle) is a card answering.
//           About 1 ms per try at 250 kHz. The first mapping that answers three
//           times in a row is kept (one answer can be a fluke of a loose card).
//      sd_reader then runs through that mapping when BTNU is pressed. BTNU before a
//      mapping is found starts the search again, this time with every line, including
//      any that read low at rest (in case that line is one the card needs).
//
//      DTx2: "--" while searching, "no" if nothing answered; then sd_reader's two
//      right digits (byte 2*SW+1; "r" and the code on error); BTND held: its two left
//      digits (byte 2*SW), or after an error the first reply byte other than FF that
//      the card sent during the run (FF: none; LD7 then shows whether MISO ever read
//      low at all). BTNR held: JC pins of CS (left) and SCLK (right); BTNL
//      held: JC pins of MOSI (left) and MISO (right), as 1-4, 7-9, A = 10.
//      SW7-SW0: word select (all up = bytes 510-511, "55AA"). LEDs as sd_reader
//      (LD7 done, LD6 error, LD5 busy, LD4 SDHC, LD3 SD v2, LD2-LD0 step) once a
//      mapping is found; while searching, the JC lines that read low at rest.
//      BTNC: reset (and search again).
//
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module sd_zedboard
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     HALF_TICKS = 100,     // SPI half period: 250 kHz at 50 MHz
    parameter integer     SETTLE_TICKS = 500_000 // 10 ms idle sample at 50 MHz
)  (//------------------------------------------//---------------------------------------
    // Clock, reset and board I/O               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}
    input  wire  [7:0]    i_sw,                 // SW7-SW0: word select
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // Sipeed PMOD-DTx2 on JA                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [6:0]    o_dt_seg,             // {G..A}, active low
    output wire           o_dt_sel,             // High: left digit
    //------------------------------------------//---------------------------------------
    // Sipeed PMOD_TF-CARD on JC                // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire  [7:0]    io_jc                 // {JC10,JC9,JC8,JC7,JC4,JC3,JC2,JC1}
);

    //-----------------------------------------------------------------------------------
    // 50 MHz from GCLK
    //-----------------------------------------------------------------------------------
    wire                  w_clk;
    wire                  w_locked;
`ifdef XILINX_VIVADO
    wire                  w_clk_unbuf, w_fb;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0 ),
        .CLKFBOUT_MULT_F  ( 10.0 ),             // VCO 1000 MHz
        .DIVCLK_DIVIDE    ( 1    ),
        .CLKOUT0_DIVIDE_F ( 20.0 )              // 50 MHz
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (),
        .CLKOUT3  (), .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg ( .I ( w_clk_unbuf ), .O ( w_clk ) );
`else
    logic                 r_div = 1'b0;         // Behavioural divide-by-2 outside Vivado
    always_ff @(posedge i_clk_100) r_div <= ~r_div;
    assign w_clk    = r_div;
    assign w_locked = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Reset and synchronisers
    //-----------------------------------------------------------------------------------
    logic [2:0]           r_rst_sync;
    logic [1:0][3:0]      r_btn_s;
    logic [1:0][7:0]      r_jc_s;
    wire                  w_rst = r_rst_sync[2];

    always_ff @(posedge w_clk) begin
        r_rst_sync <= {r_rst_sync[1:0], i_btn_c | ~w_locked};
        r_btn_s    <= {r_btn_s[0], i_btn};
        r_jc_s     <= {r_jc_s[0], io_jc};
    end

    wire                  w_btnu = r_btn_s[1][3];
    wire                  w_btnd = r_btn_s[1][2];
    wire                  w_btnl = r_btn_s[1][1];
    wire                  w_btnr = r_btn_s[1][0];

    //-----------------------------------------------------------------------------------
    // Pin roles: line index 0-7 = JC1-JC4, JC7-JC10
    //-----------------------------------------------------------------------------------
    logic [2:0]           r_cs, r_sclk, r_mosi, r_miso;
    logic [7:0]           r_excl;               // Lines low at rest: never driven
    logic                 r_all_lines;          // Second pass: use every line

    wire                  w_dup = (r_cs == r_sclk) || (r_cs == r_mosi) || (r_cs == r_miso) ||
                                  (r_sclk == r_mosi) || (r_sclk == r_miso) || (r_mosi == r_miso);
    wire                  w_bad = w_dup || r_excl[r_cs] || r_excl[r_sclk] ||
                                  r_excl[r_mosi] || r_excl[r_miso];

    // Signals on the role pins: the search drives them first, then sd_reader.
    logic                 r_drive;              // Role pins driven
    logic                 r_use_reader;         // sd_reader owns the role pins
    logic                 r_p_cs, r_p_sclk, r_p_mosi;
    wire                  w_r_cs, w_r_sclk, w_r_mosi;
    wire                  w_cs   = r_use_reader ? w_r_cs   : r_p_cs;
    wire                  w_sclk = r_use_reader ? w_r_sclk : r_p_sclk;
    wire                  w_mosi = r_use_reader ? w_r_mosi : r_p_mosi;
    wire                  w_miso = r_jc_s[1][r_miso];

    for (genvar gi = 0; gi < 8; gi++) begin : g_jc
        assign io_jc[gi] = !r_drive               ? 1'bz   :
                           (r_cs   == 3'(gi))     ? w_cs   :
                           (r_sclk == 3'(gi))     ? w_sclk :
                           (r_mosi == 3'(gi))     ? w_mosi : 1'bz;
    end

    //-----------------------------------------------------------------------------------
    // Search: one CMD0 per mapping
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {
        P_SETTLE, P_NEXT, P_PRE, P_CMD, P_RESP, P_GAP, P_FOUND, P_NONE
    } p_state_t;

    p_state_t             r_ps;
    logic [19:0]          r_timer;
    logic [7:0]           r_half;               // Half-period counter
    logic                 r_phase;              // 0: SCLK low half, 1: high half
    logic [7:0]           r_bits;               // Bits left in this stage
    logic [47:0]          r_cmd;                // CMD0 frame, shifted out MSB first
    logic [7:0]           r_rx;                 // Bits received, MSB first
    logic [2:0]           r_bitn;               // Bit within the reply byte
    logic                 r_started;            // First try not yet made
    logic                 r_btnu_q;
    logic                 r_ok;                 // This try got R1 = 0x01
    logic [1:0]           r_hits;               // Answers in a row on this mapping

    localparam logic [47:0] CMD0 = 48'h40_00_00_00_00_95;

    // SPI bit clock: a pulse at each half period, SCLK idles low (mode 0).
    wire                  w_half_end = (r_half == 8'(HALF_TICKS - 1));

    always_ff @(posedge w_clk) begin
        if (w_rst) begin
            r_ps <= P_SETTLE; r_timer <= '0; r_half <= '0; r_phase <= 1'b0;
            r_bits <= '0; r_cmd <= '0; r_rx <= '0; r_bitn <= '0;
            r_cs <= 3'd0; r_sclk <= 3'd0; r_mosi <= 3'd0; r_miso <= 3'd0;
            r_excl <= '0; r_drive <= 1'b0; r_use_reader <= 1'b0;
            r_p_cs <= 1'b1; r_p_sclk <= 1'b0; r_p_mosi <= 1'b1;
            r_started <= 1'b0; r_btnu_q <= 1'b0; r_all_lines <= 1'b0;
            r_ok <= 1'b0; r_hits <= '0;
        end else begin
            r_btnu_q <= w_btnu;
            r_half   <= (w_half_end || r_ps == P_SETTLE || r_ps == P_NEXT || r_ps == P_FOUND || r_ps == P_NONE) ? '0
                                                                                        : r_half + 8'd1;
            case (r_ps)
                P_SETTLE: begin                 // Lines float; note the ones held low
                    r_drive <= 1'b0;
                    if (r_timer != 20'(SETTLE_TICKS - 1)) r_timer <= r_timer + 20'd1;
                    else begin
                        r_timer <= '0;
                        r_excl  <= r_all_lines ? 8'h00 : ~r_jc_s[1];
                        r_ps    <= P_NEXT;
                    end
                end
                P_NEXT: begin                   // Step to the next allowed mapping
                    r_drive <= 1'b0;
                    if (r_started && {r_cs, r_sclk, r_mosi, r_miso} == 12'hFFF) begin
                        r_ps <= P_NONE;         // Every mapping tried
                    end else if (r_started && !w_bad) begin
                        // Mapping in place from the step below: start a try.
                        r_p_cs <= 1'b1; r_p_sclk <= 1'b0; r_p_mosi <= 1'b1;
                        r_phase <= 1'b0; r_bits <= 8'd80;    // 80 clocks, CS high
                        r_drive <= 1'b1;
                        r_ps    <= P_PRE;
                    end else begin
                        {r_cs, r_sclk, r_mosi, r_miso} <= r_started ?
                            {r_cs, r_sclk, r_mosi, r_miso} + 12'd1 : 12'd0;
                        r_started <= 1'b1;
                    end
                end
                P_PRE, P_CMD, P_RESP, P_GAP: if (w_half_end) begin
                    r_phase <= ~r_phase;
                    if (!r_phase) begin         // Rising edge: sample MISO
                        r_p_sclk <= 1'b1;
                        if (r_ps == P_RESP) begin
                            r_rx   <= {r_rx[6:0], w_miso};
                            r_bitn <= r_bitn + 3'd1;
                        end
                    end else begin              // Falling edge: next MOSI bit
                        r_p_sclk <= 1'b0;
                        r_bits   <= r_bits - 8'd1;
                        if (r_ps == P_RESP && r_bitn == 3'd0 && r_rx == 8'h01) begin
                            r_ok   <= 1'b1;     // R1 = idle: the card answered
                            r_ps   <= P_GAP; r_bits <= 8'd8; r_p_cs <= 1'b1;
                        end else if (r_bits == 8'd1) begin
                            case (r_ps)
                                P_PRE:  begin r_ps <= P_CMD; r_bits <= 8'd48; r_cmd <= CMD0 << 1;
                                              r_p_cs <= 1'b0; r_p_mosi <= CMD0[47]; end
                                P_CMD:  begin r_ps <= P_RESP; r_bits <= 8'd128; r_p_mosi <= 1'b1;
                                              r_rx <= 8'hFF; r_bitn <= 3'd0; end
                                P_RESP: begin r_ps <= P_GAP; r_bits <= 8'd8; r_p_cs <= 1'b1; end
                                default: begin   // P_GAP: keep, repeat or move on
                                    r_ok <= 1'b0;
                                    if (r_ok && r_hits == 2'd2) begin
                                        r_ps <= P_FOUND;            // Three answers in a row
                                    end else if (r_ok) begin
                                        r_hits <= r_hits + 2'd1;    // Same mapping again
                                        r_ps   <= P_NEXT;
                                    end else begin
                                        r_hits <= '0;
                                        r_ps   <= P_NEXT;
                                        {r_cs, r_sclk, r_mosi, r_miso} <= {r_cs, r_sclk, r_mosi, r_miso} + 12'd1;
                                    end
                                end
                            endcase
                        end else if (r_ps == P_CMD) begin
                            r_p_mosi <= r_cmd[47];
                            r_cmd    <= r_cmd << 1;
                        end
                    end
                end
                P_FOUND: begin                  // Keep the mapping; sd_reader takes over
                    r_drive      <= 1'b1;
                    r_use_reader <= 1'b1;
                end
                P_NONE: begin                   // Nothing answered; BTNU searches again
                    r_drive <= 1'b0;
                    if (w_btnu && !r_btnu_q) begin
                        r_ps <= P_SETTLE; r_started <= 1'b0; r_all_lines <= 1'b1;
                    end
                end
                default: r_ps <= P_SETTLE;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // sd_reader (50 MHz, from iCESugar_sd_reader)
    //-----------------------------------------------------------------------------------
    wire  [7:0]           w_led;
    wire  [6:0]           w_seg;
    wire                  w_dp;
    wire  [3:0]           w_an;

    sd_reader u_sd_reader (
        .mclk     ( w_clk          ), // [I][1] 50 MHz
        .btn0     ( w_btnu && r_use_reader ), // [I][1] BTNU: read block 0
        .sw       ( i_sw           ), // [I][8] Word select
        .sd_cs    ( w_r_cs         ), // [O][1] CS
        .sd_sclk  ( w_r_sclk       ), // [O][1] SCLK
        .sd_mosi  ( w_r_mosi       ), // [O][1] MOSI
        .sd_miso  ( w_miso         ), // [I][1] MISO
        .led      ( w_led          ), // [O][8] Status LEDs
        .seg      ( w_seg          ), // [O][7] Basys 2 segments
        .dp       ( w_dp           ), // [O][1] (unused)
        .an       ( w_an           )); // [O][4] Basys 2 digit enables

    logic [3:0][6:0]      r_digit;              // sd_reader's digits, [3] leftmost
    always_ff @(posedge w_clk) begin
        if (w_rst) r_digit <= {4{7'h3F}};
        else for (int k = 0; k < 4; k++) if (!w_an[k]) r_digit[k] <= w_seg;
    end

    //-----------------------------------------------------------------------------------
    // Sniffer: what the card sends back during sd_reader's run (cleared at each BTNU)
    //-----------------------------------------------------------------------------------
    logic                 r_sn_sclk_q;
    logic [2:0]           r_sn_bit;             // Bit within the byte since CS went low
    logic [7:0]           r_sn_sh;
    logic [7:0]           r_sn_first;           // First reply byte that is not 0xFF
    logic                 r_sn_got;             // r_sn_first is valid
    logic                 r_sn_low;             // MISO read low at any SCLK rising edge
    logic                 r_sn_btnu_q;

    always_ff @(posedge w_clk) begin
        r_sn_sclk_q <= w_r_sclk;
        r_sn_btnu_q <= w_btnu;
        if (w_rst || (r_use_reader && w_btnu && !r_sn_btnu_q)) begin
            r_sn_bit <= '0; r_sn_sh <= 8'hFF; r_sn_first <= 8'hFF; r_sn_got <= 1'b0;
            r_sn_low <= 1'b0;
        end else if (w_r_cs) begin
            r_sn_bit <= '0;                     // Bytes start when CS goes low
        end else if (w_r_sclk && !r_sn_sclk_q) begin
            r_sn_sh  <= {r_sn_sh[6:0], w_miso};
            r_sn_bit <= r_sn_bit + 3'd1;
            if (!w_miso) r_sn_low <= 1'b1;
            if (r_sn_bit == 3'd7 && {r_sn_sh[6:0], w_miso} != 8'hFF && !r_sn_got) begin
                r_sn_first <= {r_sn_sh[6:0], w_miso};
                r_sn_got   <= 1'b1;
            end
        end
    end

    function automatic logic [6:0] hex7(input logic [3:0] h);     // {G..A}, active low
        case (h)
            4'h0: hex7 = 7'h40;  4'h1: hex7 = 7'h79;  4'h2: hex7 = 7'h24;  4'h3: hex7 = 7'h30;
            4'h4: hex7 = 7'h19;  4'h5: hex7 = 7'h12;  4'h6: hex7 = 7'h02;  4'h7: hex7 = 7'h78;
            4'h8: hex7 = 7'h00;  4'h9: hex7 = 7'h10;  4'hA: hex7 = 7'h08;  4'hB: hex7 = 7'h03;
            4'hC: hex7 = 7'h46;  4'hD: hex7 = 7'h21;  4'hE: hex7 = 7'h06;  default: hex7 = 7'h0E;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Logic analyser taps (syn/sd_zedboard_debug.tcl connects an ILA to these). A sample
    // is stored only when r_dbg_chg is set: a JC line, the search state or the LEDs
    // changed. r_dbg_t timestamps it (20 ns steps).
    //-----------------------------------------------------------------------------------
    (* mark_debug = "true" *) logic [7:0]  r_dbg_jc;      // JC lines as read
    (* mark_debug = "true" *) logic        r_dbg_chg;     // Something changed
    (* mark_debug = "true" *) logic [23:0] r_dbg_t;       // Free-running time
    (* mark_debug = "true" *) logic [3:0]  r_dbg_ps;      // Search state
    (* mark_debug = "true" *) logic [11:0] r_dbg_map;     // {cs, sclk, mosi, miso} lines
    (* mark_debug = "true" *) logic [7:0]  r_dbg_led;     // sd_reader LEDs
    (* mark_debug = "true" *) logic        r_dbg_use;     // sd_reader owns the pins
    (* mark_debug = "true" *) logic        r_dbg_drive;   // Role pins driven
    (* mark_debug = "true" *) logic        r_dbg_resp_low; // MISO low during a search reply
    logic [7:0]           r_dbg_pre;

    always_ff @(posedge w_clk) begin
        r_dbg_pre      <= r_jc_s[0];
        r_dbg_jc       <= r_dbg_pre;
        r_dbg_ps       <= r_ps;
        r_dbg_led      <= w_led;
        r_dbg_chg      <= (r_dbg_pre != r_dbg_jc) || (r_ps != r_dbg_ps) || (w_led != r_dbg_led);
        r_dbg_t        <= r_dbg_t + 24'd1;
        r_dbg_map      <= {r_cs, r_sclk, r_mosi, r_miso};
        r_dbg_use      <= r_use_reader;
        r_dbg_drive    <= r_drive;
        r_dbg_resp_low <= (r_ps == P_RESP) && !w_miso;
    end

    //-----------------------------------------------------------------------------------
    // Display
    //-----------------------------------------------------------------------------------
    function automatic logic [6:0] pin7(input logic [2:0] line);   // JC pin glyph
        case (line)
            3'd0: pin7 = 7'h79;  3'd1: pin7 = 7'h24;  3'd2: pin7 = 7'h30;  3'd3: pin7 = 7'h19;
            3'd4: pin7 = 7'h78;  3'd5: pin7 = 7'h00;  3'd6: pin7 = 7'h10;  default: pin7 = 7'h08;
        endcase
    endfunction

    localparam logic [6:0] DASH = 7'h3F, L_N = 7'h2B, L_O = 7'h23;

    logic [6:0]           c_glyph_l, c_glyph_r;
    always_comb begin
        if (r_ps == P_NONE) begin
            c_glyph_l = L_N;            c_glyph_r = L_O;
        end else if (r_ps != P_FOUND) begin
            c_glyph_l = DASH;           c_glyph_r = DASH;
        end else if (w_btnr) begin
            c_glyph_l = pin7(r_cs);     c_glyph_r = pin7(r_sclk);
        end else if (w_btnl) begin
            c_glyph_l = pin7(r_mosi);   c_glyph_r = pin7(r_miso);
        end else if (w_btnd && w_led[6]) begin   // sd_reader error: first reply byte
            c_glyph_l = hex7(r_sn_first[7:4]); c_glyph_r = hex7(r_sn_first[3:0]);
        end else if (w_btnd) begin
            c_glyph_l = r_digit[3];     c_glyph_r = r_digit[2];
        end else begin
            c_glyph_l = r_digit[1];     c_glyph_r = r_digit[0];
        end
    end

    // SEL high lights the left digit (checked on the board).
    dtx2_mux #(.MUX_TICKS(100_000), .BLANK_TICKS(500)) u_dtx2_mux (
        .i_clk          ( w_clk          ), // [I][1] 50 MHz
        .i_rst          ( w_rst          ), // [I][1] Reset
        .i_glyph_l      ( c_glyph_l      ), // [I][7] Left digit
        .i_glyph_r      ( c_glyph_r      ), // [I][7] Right digit
        .i_hold_left    ( 1'b0           ), // [I][1]
        .i_hold_right   ( 1'b0           ), // [I][1]
        .o_seg          ( o_dt_seg       ), // [O][7] Segments
        .o_sel          ( o_dt_sel       )); // [O][1] Digit select

    // On an sd_reader error LD7 (done, otherwise off) shows whether MISO ever read low.
    always_ff @(posedge w_clk) o_led <= w_rst ? 8'h00 :
                                        !r_use_reader ? r_excl :
                                        w_led[6] ? {r_sn_low, w_led[6:0]} : w_led;

endmodule
`default_nettype wire
