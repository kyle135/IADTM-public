//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dvi_zedboard.sv
//  Module:      dvi_zedboard
//  Description:
//      Sipeed PMOD DVI in the ZedBoard's JD: 640x480 test patterns to an HDMI/DVI
//      monitor, built on the repository's DVI transmitter (display/dvi, dvi_tx with
//      TECHNOLOGY "SERIES7"). Status is on the LEDs (JA is left alone: the PmodSD
//      lives there).
//
//      An MMCM makes the 25 MHz pixel clock and the 125 MHz bit clock from GCLK.
//      dvi_tx runs the 640x480 timing, gives the pixel position to the pattern logic
//      here, TMDS-encodes the colour (blue carries the syncs) and sends each 10-bit
//      word two bits per 125 MHz cycle from ODDR cells (250 Mbit/s per pair), LSB
//      first. Each pair is pseudo-differential, as in Sipeed's example (LVCMOS33D):
//      two LVCMOS33 outputs, N the inverse of P, each from its own ODDR.
//
//      Pins follow the module's silkscreen, confirmed on the board: JD1-JD4 carry
//      the N wires of D2 (red), D1 (green), D0 (blue) and CK, JD7-JD10 the P wires.
//
//      SW1-SW0: pattern (00 colour bars over a grey ramp, 01 gradient, 10 scrolling
//      checkerboard, 11 bouncing square). SW2: freeze the animation.
//      LD0: MMCM locked. LD1: heartbeat (toggles every 32 frames, about 0.54 s).
//      LD4: DE seen.
//
//  Date:        2026-12-05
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
    output wire           o_tmds_clk_p,         // JD10: CK+
    output wire           o_tmds_clk_n,         // JD4:  CK-
    output wire  [2:0]    o_tmds_d_p,           // JD9/JD8/JD7: D0+ (blue), D1+ (green), D2+ (red)
    output wire  [2:0]    o_tmds_d_n            // JD3/JD2/JD1: D0-, D1-, D2-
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

    logic [1:0]           r_rst_pix = 2'b11;
    always_ff @(posedge w_clk_pix) r_rst_pix <= {r_rst_pix[0], ~w_locked};
    wire                  w_rst_p = r_rst_pix[1];

    //-----------------------------------------------------------------------------------
    // Switches (pixel domain)
    //-----------------------------------------------------------------------------------
    logic [1:0][7:0]      r_sw_p;
    always_ff @(posedge w_clk_pix) r_sw_p <= {r_sw_p[0], i_sw};
    wire  [7:0]           w_sw = r_sw_p[1];

    //-----------------------------------------------------------------------------------
    // Transmitter: 640x480, 800 x 525 total, both syncs active low (59.5 Hz at 25 MHz).
    // The colour for pixel (x, y) arrives one clock after the position (PIXEL_LATENCY 1).
    //-----------------------------------------------------------------------------------
    localparam int H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_BP = 48, H_TOTAL = 800;
    localparam int V_ACTIVE = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33, V_TOTAL = 525;

    wire  [10:0]          w_x11, w_y11;
    wire                  w_de;
    logic [7:0]           r_r, r_g, r_b;

    dvi_tx #(
        .H_ACTIVE      ( H_ACTIVE  ), .H_FP ( H_FP ), .H_SYNC ( H_SYNC ), .H_BP ( H_BP ),
        .V_ACTIVE      ( V_ACTIVE  ), .V_FP ( V_FP ), .V_SYNC ( V_SYNC ), .V_BP ( V_BP ),
        .PIXEL_LATENCY ( 1         ),
        .TECHNOLOGY    ( "SERIES7" )
    ) u_dvi (
        .clk_pixel   ( w_clk_pix    ), .clk_5x      ( w_clk_5x     ), .rst_n ( ~w_rst_p ),
        .red_i       ( r_r          ), .green_i     ( r_g          ), .blue_i ( r_b     ),
        .pixel_x_o   ( w_x11        ), .pixel_y_o   ( w_y11        ), .pixel_de_o ( w_de ),
        .tmds_clk_p  ( o_tmds_clk_p ), .tmds_clk_n  ( o_tmds_clk_n ),
        .tmds_data_p ( o_tmds_d_p   ), .tmds_data_n ( o_tmds_d_n   ));

    //-----------------------------------------------------------------------------------
    // Per-frame state: pattern select, animation, bouncing square
    //-----------------------------------------------------------------------------------
    wire  [9:0]           w_x = w_x11[9:0];
    wire  [9:0]           w_y = w_y11[9:0];
    wire                  w_frame_end = (w_x11 == 11'(H_TOTAL - 1)) && (w_y11 == 11'(V_TOTAL - 1));

    logic [8:0]           r_anim;
    logic [7:0]           r_frames;
    logic [1:0]           r_pat;
    logic [9:0]           r_box_x, r_box_y;
    logic                 r_dx, r_dy;
    logic [2:0]           r_hue;

    always_ff @(posedge w_clk_pix) begin
        if (w_rst_p) begin
            r_anim <= '0; r_frames <= '0; r_pat <= '0;
            r_box_x <= 10'd100; r_box_y <= 10'd100; r_dx <= 1'b1; r_dy <= 1'b1; r_hue <= 3'd4;
        end else if (w_frame_end) begin         // Once per frame: latch, animate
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

    //-----------------------------------------------------------------------------------
    // Pattern (8 bits per colour), registered: one clock after the position
    //-----------------------------------------------------------------------------------
    wire  [2:0]           w_bar    = 3'(w_x / 10'd80);  // Eight 80-pixel colour bars
    wire  [4:0]           w_ramp   = 5'(w_x / 10'd20);  // 32 grey steps of 20 pixels
    wire  [7:0]           w_grey   = {w_ramp, w_ramp[4:2]};
    wire  [7:0]           w_tri    = r_anim[8] ? ~r_anim[7:0] : r_anim[7:0];
    wire  [9:0]           w_cx     = w_x - {r_anim, 1'b0};
    wire  [9:0]           w_cy     = w_y - {r_anim, 1'b0};
    wire                  w_in_box = (w_x >= r_box_x) && (w_x < r_box_x + 10'd64) &&
                                     (w_y >= r_box_y) && (w_y < r_box_y + 10'd64);

    logic [7:0]           c_r, c_g, c_b;
    always_comb begin
        case (r_pat)
            2'd0: if (w_y >= 10'd360) begin       // Grey ramp, bottom quarter
                      c_r = w_grey; c_g = w_grey; c_b = w_grey;
                  end else begin                  // White yellow cyan green magenta red blue black
                      c_r = {8{~w_bar[1]}}; c_g = {8{~w_bar[2]}}; c_b = {8{~w_bar[0]}};
                  end
            2'd1: begin c_r = w_grey; c_g = w_y[8:1]; c_b = w_tri; end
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

    always_ff @(posedge w_clk_pix) begin
        r_r <= c_r; r_g <= c_g; r_b <= c_b;
    end

    //-----------------------------------------------------------------------------------
    // Status LEDs
    //-----------------------------------------------------------------------------------
    logic                 r_de_seen;
    always_ff @(posedge w_clk_pix)
        if (w_rst_p) r_de_seen <= 1'b0; else if (w_de) r_de_seen <= 1'b1;

    always_ff @(posedge w_clk_pix)
        o_led <= {3'b000, r_de_seen, 2'b00, r_frames[5], w_locked};

endmodule
`default_nettype wire
