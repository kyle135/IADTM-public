//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_zedboard_top.sv
//  Module:      tg16_zedboard_top
//  Description:
//      The TurboGrafx-16 core (iadtm_ip tg16) on the ZedBoard's PL: the HuCard ROM in block
//      RAM (filled from the image make writes, sw/tg16_rom_image.py), the line-doubled
//      picture on the 12-bit VGA port, the buttons and switches as the pad.
//
//      Clock: an MMCM makes the 21.477 MHz master clock from GCLK (100 MHz x 47.25 / 5 =
//      945 MHz VCO, / 44), as the SNES build.
//      Pad: BTNU / BTND / BTNL / BTNR the directions, SW0 I, SW1 II, SW6 Select, SW7 Run
//      (up = held). BTNC: reset.
//      LEDs: LD0 blinks every 30 frames (about once a second), LD7 MMCM locked; LD1 shows
//      the pad's SEL line (the game reading the pad makes it glow).
//      Not connected yet: audio (o_audio), the PmodSD loader.
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
`include "tg16_rom.svh"                         // TG16_ROM_HEX, TG16_CART_BYTES (make)
module tg16_zedboard_top
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}
    input  wire  [7:0]    i_sw,                 // SW7-SW0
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

    localparam int BLINK_FRAMES = 30;
    localparam int CART_BYTES   = `TG16_CART_BYTES;

    //-----------------------------------------------------------------------------------
    // Clock
    //-----------------------------------------------------------------------------------
    wire                  w_clk, w_locked;
`ifdef XILINX_VIVADO
    wire                  w_fb, w_clk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0  ),
        .DIVCLK_DIVIDE    ( 5     ),            // 20 MHz at the phase detector
        .CLKFBOUT_MULT_F  ( 47.25 ),            // VCO 945 MHz
        .CLKOUT0_DIVIDE_F ( 44.0  )             // 21.4773 MHz master clock
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg_clk ( .I ( w_clk_unbuf ), .O ( w_clk ) );
`else
    logic                 r_c = 1'b0;           // Behavioural clock for simulation
    always #23.28 r_c = ~r_c;
    assign w_clk    = r_c;
    assign w_locked = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Reset and synchronisers
    //-----------------------------------------------------------------------------------
    logic [3:0]           r_rst_sr;
    logic [1:0][11:0]     r_in_s;
    wire                  w_rst_n = r_rst_sr[3];

    always_ff @(posedge w_clk) begin
        if (i_btn_c || !w_locked) r_rst_sr <= '0;
        else                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        r_in_s <= {r_in_s[0], {i_btn, i_sw}};
    end

    wire  [3:0]           w_dir = r_in_s[1][11:8];      // {U, D, L, R}
    wire  [7:0]           w_sw  = r_in_s[1][7:0];
    // tg16 i_pad, pressed = 1: Run Select II I Left Down Right Up
    wire  [7:0]           w_pad = {w_sw[7], w_sw[6], w_sw[1], w_sw[0],
                                   w_dir[1], w_dir[2], w_dir[0], w_dir[3]};

    //-----------------------------------------------------------------------------------
    // The console
    //-----------------------------------------------------------------------------------
    wire  [7:0]           w_r, w_g, w_b, w_gpio;
    wire                  w_frame, w_de;

    tg16 #(
        .CARTRIDGE_ENA  ( 1'b1              ),
        .CARTRIDGE_HEX  ( `TG16_ROM_HEX     ),
        .CART_BYTES     ( CART_BYTES        )
    ) u_tg16 (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_pad          ( w_pad             ),
        .i_cart_we      ( 1'b0              ),
        .i_cart_wadr    ( '0                ),
        .i_cart_wdat    ( 8'h00             ),
        .o_vga_hsync    ( o_vga_hs          ),
        .o_vga_vsync    ( o_vga_vs          ),
        .o_vga_de       ( w_de              ),
        .o_vga_r        ( w_r               ),
        .o_vga_g        ( w_g               ),
        .o_vga_b        ( w_b               ),
        .o_audio        (                   ),
        .o_frame        ( w_frame           ),
        .o_gpio         ( w_gpio            ));

    assign o_vga_r = w_r[7:4];                  // 4 bits per colour on the ZedBoard
    assign o_vga_g = w_g[7:4];
    assign o_vga_b = w_b[7:4];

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
        o_led <= {w_locked, 5'd0, w_gpio[0], r_blink};
    end

endmodule
`default_nettype wire
