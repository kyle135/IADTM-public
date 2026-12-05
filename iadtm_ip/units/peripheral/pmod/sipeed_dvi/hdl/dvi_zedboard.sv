//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dvi_zedboard.sv
//  Module:      dvi_zedboard
//  Description:
//      Sipeed PMOD DVI in the ZedBoard's JD: 640x480 test patterns to an HDMI/DVI
//      monitor. Status is on the LEDs (JA is left alone: the PmodSD lives there).
//
//      Each TMDS pair is driven pseudo-differentially, as in Sipeed's example
//      (LVCMOS33D): two LVCMOS33 outputs, N the inverse of P. An MMCM makes the 25 MHz
//      pixel clock and a 125 MHz bit clock from GCLK; each 10-bit word goes out two
//      bits per 125 MHz cycle through ODDR cells (250 Mbit/s per pair), LSB first.
//
//      The module's pin order is not assumed (the silkscreen did not hold for the DTx2
//      or the PMOD_TF-CARD). SW7-SW5 pick one of eight layouts for JD's eight lines,
//      lanes L0-L3 being red (D2), green (D1), blue (D0) and clock (CK):
//        SW5 down: pairs split across the rows, JD1-JD4 one wire of L0-L3 and
//                  JD7-JD10 the other (the silkscreen: N row on top, P row below)
//        SW5 up:   pairs side by side: JD1/JD2 L0, JD3/JD4 L1, JD7/JD8 L2, JD9/JD10 L3
//        SW6 up:   lane order reversed (CK, D0, D1, D2)
//        SW7 up:   P and N swapped
//      All down is the silkscreen. The layout can be changed while running.
//
//      SW1-SW0: pattern (00 colour bars over a grey ramp, 01 gradient, 10 scrolling
//      checkerboard, 11 bouncing square). SW2: freeze the animation.
//      LD0: MMCM locked. LD1: heartbeat (toggles every 32 frames, about 0.54 s).
//      LD7-LD5: layout in use (SW7-SW5 as seen by the bit clock). LD4: DE seen.
//
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module dvi_zedboard
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire  [7:0]    i_sw,                 // SW7-SW0
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // Sipeed PMOD DVI on JD                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [7:0]    o_jd                  // {JD10,JD9,JD8,JD7,JD4,JD3,JD2,JD1}
);

    //-----------------------------------------------------------------------------------
    // Clocks: 25 MHz pixel, 125 MHz bit (2 bits per cycle)
    //-----------------------------------------------------------------------------------
    wire                  w_clk_pix, w_clk_5x, w_locked;
`ifdef XILINX_VIVADO
    wire                  w_fb, w_pix_unbuf, w_5x_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0 ),
        .CLKFBOUT_MULT_F  ( 10.0 ),             // VCO 1000 MHz
        .DIVCLK_DIVIDE    ( 1    ),
        .CLKOUT0_DIVIDE_F ( 8.0  ),             // 125 MHz
        .CLKOUT1_DIVIDE   ( 40   )              // 25 MHz
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_5x_unbuf  ), .CLKOUT1  ( w_pix_unbuf ), .LOCKED ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (), .CLKOUT3B (),
        .CLKOUT4  (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg_5x  ( .I ( w_5x_unbuf  ), .O ( w_clk_5x  ) );
    BUFG u_bufg_pix ( .I ( w_pix_unbuf ), .O ( w_clk_pix ) );
`else
    // Behavioural clocks outside Vivado: 125 MHz from 100 MHz isn't exact, so the
    // simulation drives its own; this keeps the file elaborating anywhere.
    logic                 r_c5 = 1'b0, r_cp = 1'b0;
    logic [2:0]           r_cnt = '0;
    always #4  r_c5 = ~r_c5;
    always @(posedge r_c5) begin
        r_cnt <= (r_cnt == 3'd4) ? 3'd0 : r_cnt + 3'd1;
        if (r_cnt == 3'd4 || r_cnt == 3'd1) r_cp <= ~r_cp;
    end
    assign w_clk_5x  = r_c5;
    assign w_clk_pix = r_cp;
    assign w_locked  = 1'b1;
`endif

    logic [1:0]           r_rst_pix = 2'b11, r_rst_5x = 2'b11;
    always_ff @(posedge w_clk_pix) r_rst_pix <= {r_rst_pix[0], ~w_locked};
    always_ff @(posedge w_clk_5x)  r_rst_5x  <= {r_rst_5x[0],  ~w_locked};
    wire                  w_rst_p = r_rst_pix[1];
    wire                  w_rst_s = r_rst_5x[1];

    //-----------------------------------------------------------------------------------
    // Switches (pixel domain for the pattern, bit domain for the layout)
    //-----------------------------------------------------------------------------------
    logic [1:0][7:0]      r_sw_p;
    logic [1:0][2:0]      r_lay_s;
    always_ff @(posedge w_clk_pix) r_sw_p  <= {r_sw_p[0], i_sw};
    always_ff @(posedge w_clk_5x)  r_lay_s <= {r_lay_s[0], i_sw[7:5]};
    wire  [7:0]           w_sw = r_sw_p[1];

    //-----------------------------------------------------------------------------------
    // 640x480 timing: 800 x 525 total, both syncs active low (59.5 Hz at 25 MHz)
    //-----------------------------------------------------------------------------------
    localparam int H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_TOTAL = 800;
    localparam int V_ACTIVE = 480, V_FP = 10, V_SYNC = 2,  V_TOTAL = 525;

    logic [9:0]           r_x, r_y;
    logic [6:0]           r_bx;                 // 0..79 within a colour bar
    logic [2:0]           r_bar;
    logic [4:0]           r_rx;                 // 0..19 within a ramp step
    logic [4:0]           r_ramp;
    logic [8:0]           r_anim;
    logic [7:0]           r_frames;
    logic [1:0]           r_pat;
    logic [9:0]           r_box_x, r_box_y;
    logic                 r_dx, r_dy;
    logic [2:0]           r_hue;

    wire                  w_line_end  = (r_x == 10'(H_TOTAL - 1));
    wire                  w_frame_end = w_line_end && (r_y == 10'(V_TOTAL - 1));

    always_ff @(posedge w_clk_pix) begin
        if (w_rst_p) begin
            r_x <= '0; r_y <= '0; r_bx <= '0; r_bar <= '0; r_rx <= '0; r_ramp <= '0;
            r_anim <= '0; r_frames <= '0; r_pat <= '0;
            r_box_x <= 10'd100; r_box_y <= 10'd100; r_dx <= 1'b1; r_dy <= 1'b1; r_hue <= 3'd4;
        end else begin
            if (w_line_end) begin
                r_x <= '0;
                r_y <= (r_y == 10'(V_TOTAL - 1)) ? '0 : r_y + 10'd1;
                r_bx <= '0; r_bar <= '0; r_rx <= '0; r_ramp <= '0;
            end else begin
                r_x <= r_x + 10'd1;
                if (r_bx == 7'd79) begin r_bx <= '0; r_bar <= r_bar + 3'd1; end else r_bx <= r_bx + 7'd1;
                if (r_rx == 5'd19) begin r_rx <= '0; r_ramp <= r_ramp + 5'd1; end else r_rx <= r_rx + 5'd1;
            end
            if (w_frame_end) begin              // Once per frame: latch, animate
                r_pat    <= w_sw[1:0];
                r_frames <= r_frames + 8'd1;
                if (!w_sw[2]) begin
                    r_anim <= r_anim + 9'd1;
                    if (r_dx) begin if (r_box_x >= 10'd574) r_dx <= 1'b0; r_box_x <= r_box_x + 10'd2; end
                    else      begin if (r_box_x <= 10'd2)   r_dx <= 1'b1; r_box_x <= r_box_x - 10'd2; end
                    if (r_dy) begin if (r_box_y >= 10'd414) r_dy <= 1'b0; r_box_y <= r_box_y + 10'd2; end
                    else      begin if (r_box_y <= 10'd2)   r_dy <= 1'b1; r_box_y <= r_box_y - 10'd2; end
                    if ((r_dx && r_box_x >= 10'd574) || (!r_dx && r_box_x <= 10'd2) ||
                        (r_dy && r_box_y >= 10'd414) || (!r_dy && r_box_y <= 10'd2))
                        r_hue <= (r_hue == 3'd7) ? 3'd1 : r_hue + 3'd1;
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Pattern (8 bits per colour)
    //-----------------------------------------------------------------------------------
    wire  [7:0]           w_grey   = {r_ramp, r_ramp[4:2]};
    wire  [7:0]           w_tri    = r_anim[8] ? ~r_anim[7:0] : r_anim[7:0];
    wire  [9:0]           w_cx     = r_x - {r_anim, 1'b0};
    wire  [9:0]           w_cy     = r_y - {r_anim, 1'b0};
    wire                  w_in_box = (r_x >= r_box_x) && (r_x < r_box_x + 10'd64) &&
                                     (r_y >= r_box_y) && (r_y < r_box_y + 10'd64);

    logic [7:0]           c_r, c_g, c_b;
    always_comb begin
        case (r_pat)
            2'd0: if (r_y >= 10'd360) begin       // Grey ramp, bottom quarter
                      c_r = w_grey; c_g = w_grey; c_b = w_grey;
                  end else begin                  // White yellow cyan green magenta red blue black
                      c_r = {8{~r_bar[1]}}; c_g = {8{~r_bar[2]}}; c_b = {8{~r_bar[0]}};
                  end
            2'd1: begin c_r = w_grey; c_g = r_y[8:1]; c_b = w_tri; end
            2'd2: begin
                      c_r = (w_cx[5] ^ w_cy[5]) ? 8'hFF : 8'h00;
                      c_g = c_r;
                      c_b = (w_cx[5] ^ w_cy[5]) ? 8'hFF : 8'h60;
                  end
            default: begin
                      c_r = (w_in_box && r_hue[2]) ? 8'hFF : 8'h00;
                      c_g = (w_in_box && r_hue[1]) ? 8'hFF : 8'h00;
                      c_b = (w_in_box && r_hue[0]) ? 8'hFF : 8'h00;
                  end
        endcase
    end

    logic [7:0]           r_r, r_g, r_b;
    logic                 r_de, r_hs, r_vs;
    always_ff @(posedge w_clk_pix) begin
        r_r  <= c_r; r_g <= c_g; r_b <= c_b;
        r_de <= !w_rst_p && (r_x < 10'(H_ACTIVE)) && (r_y < 10'(V_ACTIVE));
        r_hs <= !((r_x >= 10'(H_ACTIVE + H_FP)) && (r_x < 10'(H_ACTIVE + H_FP + H_SYNC)));
        r_vs <= !((r_y >= 10'(V_ACTIVE + V_FP)) && (r_y < 10'(V_ACTIVE + V_FP + V_SYNC)));
    end

    //-----------------------------------------------------------------------------------
    // TMDS encoders (display/dvi); blue carries HSYNC and VSYNC
    //-----------------------------------------------------------------------------------
    wire  [9:0]           w_tmds_r, w_tmds_g, w_tmds_b;
    tmds_encoder u_enc_b (.clk(w_clk_pix), .rst_n(~w_rst_p), .data(r_b), .c0(r_hs), .c1(r_vs), .de(r_de), .tmds(w_tmds_b));
    tmds_encoder u_enc_g (.clk(w_clk_pix), .rst_n(~w_rst_p), .data(r_g), .c0(1'b0), .c1(1'b0), .de(r_de), .tmds(w_tmds_g));
    tmds_encoder u_enc_r (.clk(w_clk_pix), .rst_n(~w_rst_p), .data(r_r), .c0(1'b0), .c1(1'b0), .de(r_de), .tmds(w_tmds_r));

    //-----------------------------------------------------------------------------------
    // 10:1 serialisers (125 MHz, 2 bits per cycle, LSB first). The two clocks come
    // from one MMCM, locked 1:5, so a word is loaded every fifth cycle.
    //-----------------------------------------------------------------------------------
    logic [2:0]           r_ph;
    logic [3:0][9:0]      r_sh;                 // Lanes: [0] red, [1] green, [2] blue, [3] clock
    always_ff @(posedge w_clk_5x) begin
        if (w_rst_s) begin
            r_ph <= '0; r_sh <= '0;
        end else if (r_ph == 3'd4) begin
            r_ph <= '0;
            r_sh <= {10'b00000_11111, w_tmds_b, w_tmds_g, w_tmds_r};
        end else begin
            r_ph <= r_ph + 3'd1;
            for (int l = 0; l < 4; l++) r_sh[l] <= {2'b00, r_sh[l][9:2]};
        end
    end

    //-----------------------------------------------------------------------------------
    // Layout: which lane and which wire (P or N) each JD line carries
    //-----------------------------------------------------------------------------------
    wire                  w_side = r_lay_s[1][0];   // SW5: pairs side by side
    wire                  w_rev  = r_lay_s[1][1];   // SW6: lanes reversed
    wire                  w_swap = r_lay_s[1][2];   // SW7: P and N swapped

    logic [7:0]           r_q0, r_q1;           // First and second bit per JD line
    always_ff @(posedge w_clk_5x) begin
        for (int k = 0; k < 8; k++) begin
            logic [1:0] lane;
            logic       inv;
            if (!w_side) begin                  // Across the rows: top row N (silkscreen)
                lane = 2'(k % 4);
                inv  = (k < 4);
            end else begin                      // Side by side: even line P
                lane = 2'(k / 2);
                inv  = (k % 2 == 1);
            end
            if (w_rev) lane = 2'd3 - lane;
            inv = inv ^ w_swap;
            r_q0[k] <= r_sh[lane][0] ^ inv;
            r_q1[k] <= r_sh[lane][1] ^ inv;
        end
    end

    // SAME_EDGE: D1 goes out while the clock is high, D2 while it is low.
    for (genvar gk = 0; gk < 8; gk++) begin : g_oddr
`ifdef XILINX_VIVADO
        ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) u_oddr (
            .Q ( o_jd[gk] ), .C ( w_clk_5x ), .CE ( 1'b1 ),
            .D1 ( r_q0[gk] ), .D2 ( r_q1[gk] ), .R ( 1'b0 ), .S ( 1'b0 ));
`else
        assign o_jd[gk] = w_clk_5x ? r_q0[gk] : r_q1[gk];
`endif
    end

    //-----------------------------------------------------------------------------------
    // Status LEDs
    //-----------------------------------------------------------------------------------
    logic                 r_de_seen;
    always_ff @(posedge w_clk_pix)
        if (w_rst_p) r_de_seen <= 1'b0; else if (r_de) r_de_seen <= 1'b1;

    always_ff @(posedge w_clk_pix)
        o_led <= {w_sw[7:5], r_de_seen, 2'b00, r_frames[5], w_locked};

endmodule
`default_nettype wire
