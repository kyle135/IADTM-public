//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_zedboard_top.sv
//  Module:      snes_zedboard_top
//  Description:
//      The SNES on the ZedBoard's PL: snes_board (from the QMTECH EP4CGX150 build) with
//      its built-in 32 KB cartridge in block RAM, the line-doubled picture on the
//      ZedBoard's 12-bit VGA port, and the board's buttons and switches as pad 1.
//
//      Clocks: an MMCM makes the 21.477 MHz master clock and twice that from GCLK
//      (100 MHz x 47.25 / 5 = 945 MHz VCO, / 44 and / 22, both exact).
//
//      Pad 1 is a model of a standard pad's shift register, fed by:
//        BTNU/BTND/BTNL/BTNR  Up/Down/Left/Right
//        SW0 A, SW1 B, SW2 X, SW3 Y, SW4 L, SW5 R, SW6 Select, SW7 Start (up = held)
//      Pad 2 reads as nothing pressed. BTNC: reset.
//
//      Not connected on this board: the UART loader (the ZedBoard's USB-UART is on the
//      PS side; i_rxd is held idle), the SDRAM (none on the PL side), and the 1-bit audio.
//
//      LEDs: LD0 blinks every 30 frames (about once a second), LD1 a line ran out of
//      time (sticky), LD7 MMCM locked.
//
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
`include "snes_rom_path.svh"                    // `define SNES_ROM_HEX, written by make
module snes_zedboard_top
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}
    input  wire  [7:0]    i_sw,                 // SW7-SW0: pad buttons
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // VGA                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [3:0]    o_vga_r,
    output wire  [3:0]    o_vga_g,
    output wire  [3:0]    o_vga_b,
    output wire           o_vga_hs,
    output wire           o_vga_vs
);

    localparam int BLINK_FRAMES = 30;           // LD0 half period, in frames

    //-----------------------------------------------------------------------------------
    // Clocks
    //-----------------------------------------------------------------------------------
    wire                  w_clk, w_clk2, w_locked;
`ifdef XILINX_VIVADO
    wire                  w_fb, w_clk_unbuf, w_clk2_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0  ),
        .DIVCLK_DIVIDE    ( 5     ),            // 20 MHz at the phase detector
        .CLKFBOUT_MULT_F  ( 47.25 ),            // VCO 945 MHz
        .CLKOUT0_DIVIDE_F ( 44.0  ),            // 21.4773 MHz master clock
        .CLKOUT1_DIVIDE   ( 22    )             // 42.9545 MHz, edges aligned with CLKOUT0
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .CLKOUT1  ( w_clk2_unbuf ), .LOCKED ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (), .CLKOUT3B (),
        .CLKOUT4  (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg_clk  ( .I ( w_clk_unbuf  ), .O ( w_clk  ) );
    BUFG u_bufg_clk2 ( .I ( w_clk2_unbuf ), .O ( w_clk2 ) );
`else
    logic                 r_c2 = 1'b0, r_c1 = 1'b0;    // Behavioural clocks for simulation
    always #11.64 r_c2 = ~r_c2;
    always @(posedge r_c2) r_c1 <= ~r_c1;
    assign w_clk2   = r_c2;
    assign w_clk    = r_c1;
    assign w_locked = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Reset (as snes_board_top) and synchronisers
    //-----------------------------------------------------------------------------------
    logic [3:0]           r_rst_sr;
    logic [1:0][11:0]     r_pad_s;              // Buttons and switches, synchronised
    wire                  w_rst_n = r_rst_sr[3];

    always_ff @(posedge w_clk) begin
        if (i_btn_c || !w_locked) r_rst_sr <= '0;
        else                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        r_pad_s <= {r_pad_s[0], {i_btn, i_sw}};
    end

    // Pad bit order (first out first): B Y Select Start Up Down Left Right A X L R
    wire  [3:0]           w_dir = r_pad_s[1][11:8];     // {U, D, L, R}
    wire  [7:0]           w_sw  = r_pad_s[1][7:0];
    wire  [11:0]          w_held = { w_sw[1], w_sw[3], w_sw[6], w_sw[7],
                                     w_dir[3], w_dir[2], w_dir[1], w_dir[0],
                                     w_sw[0], w_sw[2], w_sw[4], w_sw[5] };

    //-----------------------------------------------------------------------------------
    // Pad 1: latch high loads the buttons; each rising pin clock shifts the next out.
    // Data is low for a held button; the four ID bits read high, then low after 16.
    //-----------------------------------------------------------------------------------
    wire                  w_joy_latch, w_joy_clk1, w_joy_clk2;
    logic [15:0]          r_pad_sr;
    logic                 r_joy_clk1_q;

    always_ff @(posedge w_clk) begin
        r_joy_clk1_q <= w_joy_clk1;
        if (!w_rst_n) begin
            r_pad_sr <= '1;
        end else if (w_joy_latch) begin
            r_pad_sr <= {~w_held, 4'b1111};
        end else if (w_joy_clk1 && !r_joy_clk1_q) begin
            r_pad_sr <= {r_pad_sr[14:0], 1'b0};
        end
    end

    //-----------------------------------------------------------------------------------
    // The SNES
    //-----------------------------------------------------------------------------------
    wire                  w_frame, w_overrun, w_loading;
    wire  [4:0]           w_r, w_g, w_b;

    snes_board #(
        .ROM_HEX            ( `SNES_ROM_HEX     )
    ) u_board (
        .i_clk              ( w_clk             ), // [I][1]   Master clock
        .i_clk2             ( w_clk2            ), // [I][1]   Twice the master clock
        .i_rst_n            ( w_rst_n           ), // [I][1]   Reset active-low
        .o_hsync            ( o_vga_hs          ), // [O][1]
        .o_vsync            ( o_vga_vs          ), // [O][1]
        .o_r                ( w_r               ), // [O][5]
        .o_g                ( w_g               ), // [O][5]
        .o_b                ( w_b               ), // [O][5]
        .o_audio_l          (                   ), // [O][1]   Not connected
        .o_audio_r          (                   ), // [O][1]
        .o_joy_latch        ( w_joy_latch       ), // [O][1]
        .o_joy_clk1         ( w_joy_clk1        ), // [O][1]
        .o_joy_clk2         ( w_joy_clk2        ), // [O][1]
        .i_joy_d1_n         ( r_pad_sr[15]      ), // [I][1]   Pad 1 (model)
        .i_joy_d2_n         ( 1'b1              ), // [I][1]   Pad 2: nothing pressed
        .o_frame            ( w_frame           ), // [O][1]
        .o_overrun          ( w_overrun         ), // [O][1]
        .o_loading          ( w_loading         ), // [O][1]
        .i_rxd              ( 1'b1              ), // [I][1]   UART idle: no loads
        .o_txd              (                   ), // [O][1]
        .o_sd_clk           (                   ), // [O][1]   No SDRAM
        .o_sd_cke           (                   ),
        .o_sd_cs_n          (                   ),
        .o_sd_ras_n         (                   ),
        .o_sd_cas_n         (                   ),
        .o_sd_we_n          (                   ),
        .o_sd_dqm           (                   ),
        .o_sd_ba            (                   ),
        .o_sd_a             (                   ),
        .o_sd_dq            (                   ),
        .o_sd_dq_oe         (                   ),
        .i_sd_dq            ( 16'h0000          ));

    assign o_vga_r = w_r[4:1];                  // 4 bits per colour on the ZedBoard
    assign o_vga_g = w_g[4:1];
    assign o_vga_b = w_b[4:1];

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_blink_cnt;
    logic                 r_blink, r_frame_q;
    always_ff @(posedge w_clk) begin
        r_frame_q <= w_frame;
        if (!w_rst_n) begin
            r_blink_cnt <= '0; r_blink <= 1'b0;
        end else if (w_frame != r_frame_q) begin
            if (r_blink_cnt == 6'(BLINK_FRAMES - 1)) begin
                r_blink_cnt <= '0; r_blink <= !r_blink;
            end else
                r_blink_cnt <= r_blink_cnt + 6'd1;
        end
        o_led <= {w_locked, 5'b00000, w_overrun || w_loading, r_blink};
    end

endmodule
`default_nettype wire
