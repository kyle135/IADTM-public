//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hdmi_pmod_zedboard.sv
//  Module:      hdmi_pmod_zedboard
//  Description:
//      MuseLab/iCESugar PMOD-HDMI in the ZedBoard's JD: 640x480 test patterns to an
//      HDMI/DVI monitor. The module has no HDMI chip, so the FPGA does the TMDS coding
//      and the 10:1 serializing, with display/dvi's tmds_encoder and dvi_serializer
//      (TECHNOLOGY "SERIES7", ODDR cells) and display/vga's vga_syn_counters.
//
//      dvi_tx is not used whole because SW7 has to invert the words between encoder and
//      serializer: inverting all four lanes is the same as exchanging the module's P and
//      N rows, which iCESugar_usbhost found exchanged on the board.
//
//      SW1-SW0: pattern (00 colour bars over a grey ramp, 01 gradient, 10 scrolling
//      checkerboard, 11 bouncing square). SW2: freeze. SW7: exchange P and N.
//      LD0: MMCM locked. LD1: toggles every 32 frames. LD4: DE seen. LD7: SW7.
//
//  Date:        2026-12-23
//---------------------------------------------------------------------------------------
`default_nettype none
module hdmi_pmod_zedboard
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire  [7:0]    i_sw,                 // SW7-SW0
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // PMOD-HDMI on JD, named as in the v1.1    // Descriptions
    // schematic (SW7 down)                     //
    //------------------------------------------//---------------------------------------
    output wire           o_tmds_clk_p,         // JD10: HCK_P
    output wire           o_tmds_clk_n,         // JD4:  HCK_N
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
    // Simulation clocks: 125 MHz free running, 25 MHz divided from it
    logic                 r_c5 = 1'b0, r_cp = 1'b0;
    logic [2:0]           r_cnt = '0;
    always #4 r_c5 = ~r_c5;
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
    wire                  w_rst_n = ~r_rst_pix[1];

    //-----------------------------------------------------------------------------------
    // Switches (pixel domain)
    //-----------------------------------------------------------------------------------
    logic [1:0][7:0]      r_sw_p;
    always_ff @(posedge w_clk_pix) r_sw_p <= {r_sw_p[0], i_sw};
    wire  [7:0]           w_sw = r_sw_p[1];

    //-----------------------------------------------------------------------------------
    // Raster: 640x480, 800 x 525 total, both syncs active low (59.5 Hz at 25 MHz)
    //-----------------------------------------------------------------------------------
    wire  [10:0]          w_x, w_y;
    wire                  w_hs, w_vs, w_de;
    vga_syn_counters #(
        .H_ACTIVE ( 640 ), .H_FP ( 16 ), .H_SYNC ( 96 ), .H_BP ( 48 ),
        .V_ACTIVE ( 480 ), .V_FP ( 10 ), .V_SYNC ( 2  ), .V_BP ( 33 ),
        .H_POL    ( 1'b0 ), .V_POL ( 1'b0 )
    ) u_timing (
        .i_clk     ( w_clk_pix ), .i_rst_n   ( w_rst_n ),
        .o_h_count ( w_x       ), .o_v_count ( w_y     ),
        .o_h_sync  ( w_hs      ), .o_v_sync  ( w_vs    ),
        .o_h_blank (           ), .o_v_blank (         ), .o_active_video ( w_de ));

    // The pattern takes one clock: delay sync and DE to match
    wire  [7:0]           w_r, w_g, w_b;
    wire                  w_beat;
    logic                 r_hs, r_vs, r_de;
    always_ff @(posedge w_clk_pix or negedge w_rst_n)
        if (!w_rst_n) {r_hs, r_vs, r_de} <= 3'b110;
        else          {r_hs, r_vs, r_de} <= {w_hs, w_vs, w_de};

    hdmi_pmod_pattern u_pattern (
        .i_clk ( w_clk_pix ), .i_rst_n   ( w_rst_n   ),
        .i_x   ( w_x       ), .i_y       ( w_y       ),
        .i_pat ( w_sw[1:0] ), .i_freeze  ( w_sw[2]   ),
        .o_r   ( w_r ), .o_g ( w_g ), .o_b ( w_b ), .o_beat ( w_beat ));

    //-----------------------------------------------------------------------------------
    // TMDS coding (blue carries the syncs, DVI 1.0 table 3-2), then the P/N exchange
    //-----------------------------------------------------------------------------------
    localparam logic [9:0] CLOCK_WORD = 10'b00000_11111;
    wire  [9:0]           w_word_r, w_word_g, w_word_b;
    tmds_encoder u_enc_r ( .clk ( w_clk_pix ), .rst_n ( w_rst_n ), .data ( w_r ),
        .c0 ( 1'b0 ), .c1 ( 1'b0 ), .de ( r_de ), .tmds ( w_word_r ));
    tmds_encoder u_enc_g ( .clk ( w_clk_pix ), .rst_n ( w_rst_n ), .data ( w_g ),
        .c0 ( 1'b0 ), .c1 ( 1'b0 ), .de ( r_de ), .tmds ( w_word_g ));
    tmds_encoder u_enc_b ( .clk ( w_clk_pix ), .rst_n ( w_rst_n ), .data ( w_b ),
        .c0 ( r_hs ), .c1 ( r_vs ), .de ( r_de ), .tmds ( w_word_b ));

    logic [9:0]           r_ser_c, r_ser_r, r_ser_g, r_ser_b;
    always_ff @(posedge w_clk_pix) begin
        r_ser_c <= CLOCK_WORD ^ {10{w_sw[7]}};
        r_ser_r <= w_word_r   ^ {10{w_sw[7]}};
        r_ser_g <= w_word_g   ^ {10{w_sw[7]}};
        r_ser_b <= w_word_b   ^ {10{w_sw[7]}};
    end

    //-----------------------------------------------------------------------------------
    // Serializers: 250 Mbit/s a lane, P and N each from its own ODDR
    //-----------------------------------------------------------------------------------
    dvi_serializer #( .TECHNOLOGY ( "SERIES7" ) ) u_ser_c (
        .clk_pixel ( w_clk_pix ), .clk_5x ( w_clk_5x ), .rst_n ( w_rst_n ),
        .tmds_word ( r_ser_c ), .serial_out ( o_tmds_clk_p  ), .serial_out_n ( o_tmds_clk_n  ));
    dvi_serializer #( .TECHNOLOGY ( "SERIES7" ) ) u_ser_r (
        .clk_pixel ( w_clk_pix ), .clk_5x ( w_clk_5x ), .rst_n ( w_rst_n ),
        .tmds_word ( r_ser_r ), .serial_out ( o_tmds_d_p[2] ), .serial_out_n ( o_tmds_d_n[2] ));
    dvi_serializer #( .TECHNOLOGY ( "SERIES7" ) ) u_ser_g (
        .clk_pixel ( w_clk_pix ), .clk_5x ( w_clk_5x ), .rst_n ( w_rst_n ),
        .tmds_word ( r_ser_g ), .serial_out ( o_tmds_d_p[1] ), .serial_out_n ( o_tmds_d_n[1] ));
    dvi_serializer #( .TECHNOLOGY ( "SERIES7" ) ) u_ser_b (
        .clk_pixel ( w_clk_pix ), .clk_5x ( w_clk_5x ), .rst_n ( w_rst_n ),
        .tmds_word ( r_ser_b ), .serial_out ( o_tmds_d_p[0] ), .serial_out_n ( o_tmds_d_n[0] ));

    //-----------------------------------------------------------------------------------
    // Status LEDs
    //-----------------------------------------------------------------------------------
    logic                 r_de_seen;
    always_ff @(posedge w_clk_pix)
        if (!w_rst_n) r_de_seen <= 1'b0; else if (w_de) r_de_seen <= 1'b1;

    always_ff @(posedge w_clk_pix)
        o_led <= {w_sw[7], 2'b00, r_de_seen, 2'b00, w_beat, w_locked};

endmodule : hdmi_pmod_zedboard
`default_nettype wire
