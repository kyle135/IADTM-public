//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        vga_pmod_zedboard.sv
//  Module:      vga_pmod_zedboard
//  Description:
//      MuseLab/iCESugar PMOD-VGA v1.1 on the ZedBoard: 640 x 480 at 60 Hz test patterns
//      through the module's two 74HCT245 buffers and R-2R ladders (4 bits a colour).
//      The module takes two Pmods: its J2 (red, blue) in JA and its J3 (green, HS, VS)
//      in JB. The same picture goes to the ZedBoard's own VGA port, so the two can be
//      compared on one monitor by moving the cable.
//
//      An MMCM makes the 25 MHz pixel clock from GCLK (0.7 % under the 25.175 MHz
//      nominal, which monitors accept). vga_syn_counters runs the 800 x 525 raster,
//      vga_pmod_pattern colours it one clock later, and the syncs are registered once
//      so they stay aligned with the colour. Every output comes from its own register,
//      packed into the IOB by the XDC.
//
//      SW1-SW0: pattern (00 bars over a grey ramp, 01 checkerboard and border,
//               10 red/green/blue/grey ramps, 11 solid colour).
//      SW4-SW2: solid colour {B, G, R}.
//      SW5:     reverse the bit order on the PMOD only (bit 0 becomes the MSB), for a
//               module whose ladder is wired the other way round.
//      BTNC:    reset.
//      LD0: MMCM locked. LD1: heartbeat (toggles every 32 frames, about 0.54 s).
//      LD2: PMOD bit order reversed. LD5-LD4: pattern.
//
//  Date:        2026-12-08
//---------------------------------------------------------------------------------------
`default_nettype none
module vga_pmod_zedboard
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset, active high
    input  wire  [7:0]    i_sw,                 // SW7-SW0
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // iCESugar PMOD-VGA: J2 in JA, J3 in JB    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [3:0]    o_pmod_r,             // JA4-JA1: R3-R0
    output logic [3:0]    o_pmod_b,             // JA10-JA7: B3-B0
    output logic [3:0]    o_pmod_g,             // JB4-JB1: G3-G0
    output logic          o_pmod_hs,            // JB7: HS, active low
    output logic          o_pmod_vs,            // JB8: VS, active low
    //------------------------------------------//---------------------------------------
    // ZedBoard VGA port (same picture)         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [3:0]    o_vga_r,              // Red   (VGA-R4 = MSB)
    output logic [3:0]    o_vga_g,              // Green (VGA-G4 = MSB)
    output logic [3:0]    o_vga_b,              // Blue  (VGA-B4 = MSB)
    output logic          o_vga_hs,             // Horizontal sync, active low
    output logic          o_vga_vs              // Vertical sync, active low
);

    //-----------------------------------------------------------------------------------
    //  Local parameters: 640 x 480 at 60 Hz (VESA DMT), both syncs active low
    //-----------------------------------------------------------------------------------
    localparam int        H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_BP = 48;
    localparam int        V_ACTIVE = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33;

    //-----------------------------------------------------------------------------------
    // Clock: 25 MHz pixel clock from the 100 MHz GCLK
    //-----------------------------------------------------------------------------------
    wire                  w_clk_pix;            // 25 MHz pixel clock
    wire                  w_locked;             // MMCM locked
`ifdef XILINX_VIVADO
    wire                  w_fb, w_pix_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0 ),
        .CLKFBOUT_MULT_F  ( 10.0 ),             // VCO 1000 MHz
        .DIVCLK_DIVIDE    ( 1    ),
        .CLKOUT0_DIVIDE_F ( 40.0 )              // 25 MHz
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_pix_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg_pix ( .I ( w_pix_unbuf ), .O ( w_clk_pix ) );
`else
    // Behavioural divide-by-four outside Vivado, so the file elaborates anywhere.
    logic [1:0]           r_div = 2'd0;
    always_ff @(posedge i_clk_100) r_div <= r_div + 2'd1;
    assign w_clk_pix = r_div[1];
    assign w_locked  = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Reset and switches, synchronised to the pixel clock
    //-----------------------------------------------------------------------------------
    logic [1:0]           r_rst_pix = 2'b11;    // Reset synchroniser (active high)
    logic [1:0][7:0]      r_sw_p;               // Switch synchroniser
    wire                  w_rst_n;              // Synchronous active-low reset
    wire  [7:0]           w_sw;                 // Synchronised switches

    always_ff @(posedge w_clk_pix) begin : RESET_SYNC
        r_rst_pix <= {r_rst_pix[0], ~w_locked | i_btn_c};
    end : RESET_SYNC

    always_ff @(posedge w_clk_pix) begin : SWITCH_SYNC
        r_sw_p <= {r_sw_p[0], i_sw};
    end : SWITCH_SYNC

    assign w_rst_n = ~r_rst_pix[1];
    assign w_sw    = r_sw_p[1];

    //-----------------------------------------------------------------------------------
    // Raster timing and pattern
    //-----------------------------------------------------------------------------------
    wire  [10:0]          w_h_count;            // Pixel within the line
    wire  [10:0]          w_v_count;            // Line within the frame
    wire                  w_h_sync;             // Horizontal sync (active low)
    wire                  w_v_sync;             // Vertical sync (active low)
    wire                  w_active;             // Active video
    wire  [3:0]           w_pat_r;              // Pattern red (registered)
    wire  [3:0]           w_pat_g;              // Pattern green (registered)
    wire  [3:0]           w_pat_b;              // Pattern blue (registered)

    vga_syn_counters
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .H_ACTIVE           ( H_ACTIVE          ), // Active pixels
        .H_FP               ( H_FP              ), // Horizontal front porch
        .H_SYNC             ( H_SYNC            ), // Horizontal sync width
        .H_BP               ( H_BP              ), // Horizontal back porch
        .V_ACTIVE           ( V_ACTIVE          ), // Active lines
        .V_FP               ( V_FP              ), // Vertical front porch
        .V_SYNC             ( V_SYNC            ), // Vertical sync width
        .V_BP               ( V_BP              ), // Vertical back porch
        .H_POL              ( 1'b0              ), // HSync active low
        .V_POL              ( 1'b0              )) // VSync active low
    u_vga_timing                                   //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( w_clk_pix         ), // [I][1]  Pixel clock
        .i_rst_n            ( w_rst_n           ), // [I][1]  Reset
        //-----------------------------------------//------------------------------------
        // Raster                                  // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_h_count          ( w_h_count         ), // [O][11] Pixel within the line
        .o_v_count          ( w_v_count         ), // [O][11] Line within the frame
        .o_h_sync           ( w_h_sync          ), // [O][1]  Horizontal sync
        .o_v_sync           ( w_v_sync          ), // [O][1]  Vertical sync
        .o_h_blank          (                   ), // [O][1]  Unused
        .o_v_blank          (                   ), // [O][1]  Unused
        .o_active_video     ( w_active          )); // [O][1]  Active video

    vga_pmod_pattern
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .H_ACTIVE           ( H_ACTIVE          ), // Active pixels
        .V_ACTIVE           ( V_ACTIVE          )) // Active lines
    u_pattern                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( w_clk_pix         ), // [I][1]  Pixel clock
        .i_rst_n            ( w_rst_n           ), // [I][1]  Reset
        .i_pattern          ( w_sw[1:0]         ), // [I][2]  Pattern select
        .i_colour           ( w_sw[4:2]         ), // [I][3]  Solid colour {B, G, R}
        .i_h_count          ( w_h_count         ), // [I][11] Pixel within the line
        .i_v_count          ( w_v_count         ), // [I][11] Line within the frame
        .i_active           ( w_active          ), // [I][1]  Active video
        .o_r                ( w_pat_r           ), // [O][4]  Red
        .o_g                ( w_pat_g           ), // [O][4]  Green
        .o_b                ( w_pat_b           )); // [O][4]  Blue

    //-----------------------------------------------------------------------------------
    // Output registers. The pattern's colour is one clock after the raster position,
    // so the syncs get one register here to match, and every pin then has a second,
    // IOB register; colour and syncs therefore reach both ports together.
    //-----------------------------------------------------------------------------------
    logic                 r_hs_d;               // HSync, aligned with the colour
    logic                 r_vs_d;               // VSync, aligned with the colour
    logic [3:0]           c_pmod_r;             // PMOD red after the optional reversal
    logic [3:0]           c_pmod_g;             // PMOD green after the optional reversal
    logic [3:0]           c_pmod_b;             // PMOD blue after the optional reversal

    always_comb begin : PMOD_BIT_ORDER
        if (w_sw[5]) begin
            c_pmod_r = {w_pat_r[0], w_pat_r[1], w_pat_r[2], w_pat_r[3]};
            c_pmod_g = {w_pat_g[0], w_pat_g[1], w_pat_g[2], w_pat_g[3]};
            c_pmod_b = {w_pat_b[0], w_pat_b[1], w_pat_b[2], w_pat_b[3]};
        end
        else begin
            c_pmod_r = w_pat_r;
            c_pmod_g = w_pat_g;
            c_pmod_b = w_pat_b;
        end
    end : PMOD_BIT_ORDER

    always_ff @(posedge w_clk_pix) begin : SYNC_ALIGN
        if (!w_rst_n) begin
            r_hs_d <= 1'b1;
            r_vs_d <= 1'b1;
        end
        else begin
            r_hs_d <= w_h_sync;
            r_vs_d <= w_v_sync;
        end
    end : SYNC_ALIGN

    always_ff @(posedge w_clk_pix) begin : OUTPUT_REG
        if (!w_rst_n) begin
            o_pmod_r  <= 4'h0;
            o_pmod_g  <= 4'h0;
            o_pmod_b  <= 4'h0;
            o_pmod_hs <= 1'b1;
            o_pmod_vs <= 1'b1;
            o_vga_r   <= 4'h0;
            o_vga_g   <= 4'h0;
            o_vga_b   <= 4'h0;
            o_vga_hs  <= 1'b1;
            o_vga_vs  <= 1'b1;
        end
        else begin
            o_pmod_r  <= c_pmod_r;
            o_pmod_g  <= c_pmod_g;
            o_pmod_b  <= c_pmod_b;
            o_pmod_hs <= r_hs_d;
            o_pmod_vs <= r_vs_d;
            o_vga_r   <= w_pat_r;
            o_vga_g   <= w_pat_g;
            o_vga_b   <= w_pat_b;
            o_vga_hs  <= r_hs_d;
            o_vga_vs  <= r_vs_d;
        end
    end : OUTPUT_REG

    //-----------------------------------------------------------------------------------
    // Status LEDs
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_frames;             // Frame counter (heartbeat)

    always_ff @(posedge w_clk_pix) begin : FRAME_COUNT
        if (!w_rst_n) begin
            r_frames <= 6'd0;
        end
        else if ((w_h_count == 11'd0) && (w_v_count == 11'd0)) begin
            r_frames <= r_frames + 6'd1;
        end
    end : FRAME_COUNT

    always_ff @(posedge w_clk_pix) begin : LED_REG
        o_led <= {2'b00, w_sw[1:0], 1'b0, w_sw[5], r_frames[5], w_locked};
    end : LED_REG

endmodule : vga_pmod_zedboard
`default_nettype wire
