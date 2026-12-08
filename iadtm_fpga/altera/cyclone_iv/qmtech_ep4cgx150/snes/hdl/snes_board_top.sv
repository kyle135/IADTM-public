//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_board_top.sv
//  Module:      snes_board_top
//  Description:
//      QMTECH EP4CGX150 pins for snes_board: 50 MHz in, a PLL for the 21.477 MHz master clock
//      and twice that for the SDRAM engine, a reset held until the PLL locks, the 12-bit VGA
//      module, two audio pins, two controller ports, the CP2102 UART for loading ROMs and the
//      core board's SDRAM. LED 0 blinks with the frames; LED 1 lights while a ROM is
//      loading or if a line ran out of time.
//
//  Date:        2026-11-08
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_board_top
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           I_CLK,                // [CLK] 50 MHz oscillator
    input  wire           I_RST_N,              // Reset key, active low
    //------------------------------------------//---------------------------------------
    // VGA module                               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [3:0]    O_VGA_R,              // Red
    output wire  [3:0]    O_VGA_G,              // Green
    output wire  [3:0]    O_VGA_B,              // Blue
    output wire           O_VGA_HSYNC,          // Horizontal sync
    output wire           O_VGA_VSYNC,          // Vertical sync
    //------------------------------------------//---------------------------------------
    // Audio                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           O_AUDIO_L,            // Left, 1 bit, for an RC filter
    output wire           O_AUDIO_R,            // Right, 1 bit, for an RC filter
    //------------------------------------------//---------------------------------------
    // Controllers (3.3 V: see the README)      // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           O_JOY_LATCH,          // Latch, both ports
    output wire           O_JOY_CLK1,           // Port 1 clock
    output wire           O_JOY_CLK2,           // Port 2 clock
    input  wire           I_JOY_D1_N,           // Port 1 data
    input  wire           I_JOY_D2_N,           // Port 2 data
    //------------------------------------------//---------------------------------------
    // CP2102 UART                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           I_UART_RXD,           // From the PC
    output wire           O_UART_TXD,           // To the PC
    output wire           O_UART_GND,           // Ground reference for the module
    //------------------------------------------//---------------------------------------
    // SDRAM #1 (core board)                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           O_SD_CLK,             // Clock
    output wire           O_SD_CKE,             // Clock enable
    output wire           O_SD_CS_N,            // Chip select
    output wire           O_SD_RAS_N,           // Row address strobe
    output wire           O_SD_CAS_N,           // Column address strobe
    output wire           O_SD_WE_N,            // Write enable
    output wire           O_SD_LDQM,            // DQ[7:0] mask
    output wire           O_SD_UDQM,            // DQ[15:8] mask
    output wire  [1:0]    O_SD_BS,              // Bank
    output wire  [12:0]   O_SD_A,               // Address
    inout  wire  [15:0]   T_SD_DQ,              // Data
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [1:0]    O_LEDS                // Active-low LEDs
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int BLINK_FRAMES = 30;           // LED 0 half period, in frames

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [3:0]  r_rst_sr;                      // Reset, released in step with the clock
    logic [5:0]  r_blink_cnt;
    logic        r_blink;
    logic        r_frame_q;

    // Wire / connectivity signals
    wire         w_clk;                         // Master clock
    wire         w_clk2;                        // Twice the master clock
    wire         w_loading;
    wire         w_sd_dqm;
    wire  [15:0] w_sd_dq;
    wire         w_sd_dq_oe;
    wire         w_locked;
    wire         w_rst_n;
    wire         w_frame;
    wire         w_overrun;
    wire  [4:0]  w_r;
    wire  [4:0]  w_g;
    wire  [4:0]  w_b;

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_rst_n = r_rst_sr[3];
    assign O_VGA_R = w_r[4:1];                  // The module has 4 bits per color
    assign O_VGA_G = w_g[4:1];
    assign O_VGA_B = w_b[4:1];
    assign O_LEDS  = {!(w_overrun || w_loading), !r_blink};
    assign O_UART_GND = 1'b0;
    assign O_SD_LDQM  = w_sd_dqm;
    assign O_SD_UDQM  = w_sd_dqm;
    assign T_SD_DQ    = w_sd_dq_oe ? w_sd_dq : 16'hZZZZ;

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_clk) begin : RESET_RELEASE
        if (!I_RST_N || !w_locked) r_rst_sr <= 4'd0;
        else                       r_rst_sr <= {r_rst_sr[2:0], 1'b1};
    end : RESET_RELEASE

    always_ff @(posedge w_clk) begin : BLINK
        if (!w_rst_n) begin
            r_blink_cnt <= '0;
            r_blink     <= 1'b0;
            r_frame_q   <= 1'b0;
        end
        else begin
            r_frame_q <= w_frame;
            if (w_frame != r_frame_q) begin
                if (r_blink_cnt == 6'(BLINK_FRAMES - 1)) begin
                    r_blink_cnt <= '0;
                    r_blink     <= !r_blink;
                end
                else begin
                    r_blink_cnt <= r_blink_cnt + 6'd1;
                end
            end
        end
    end : BLINK

    //-----------------------------------------------------------------------------------
    //  Module instances
    //-----------------------------------------------------------------------------------
    snes_pll
    u_pll
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .inclk0             ( I_CLK             ), // [I][1]   50 MHz
        .c0                 ( w_clk             ), // [O][1]   21.477 MHz
        .c1                 ( w_clk2            ), // [O][1]   42.955 MHz
        .locked             ( w_locked          )); // [O][1]   Locked

    snes_board
    u_board
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( w_clk             ), // [I][1]   Master clock
        .i_clk2             ( w_clk2            ), // [I][1]   Twice the master clock
        .i_rst_n            ( w_rst_n           ), // [I][1]   Reset active-low
        .o_hsync            ( O_VGA_HSYNC       ), // [O][1]   Horizontal sync
        .o_vsync            ( O_VGA_VSYNC       ), // [O][1]   Vertical sync
        .o_r                ( w_r               ), // [O][5]   Red
        .o_g                ( w_g               ), // [O][5]   Green
        .o_b                ( w_b               ), // [O][5]   Blue
        .o_audio_l          ( O_AUDIO_L         ), // [O][1]   Left
        .o_audio_r          ( O_AUDIO_R         ), // [O][1]   Right
        .o_sample_l         (                   ), // [O][16]  Not used here
        .o_sample_r         (                   ), // [O][16]
        .o_joy_latch        ( O_JOY_LATCH       ), // [O][1]   Controller latch
        .o_joy_clk1         ( O_JOY_CLK1        ), // [O][1]   Port 1 clock
        .o_joy_clk2         ( O_JOY_CLK2        ), // [O][1]   Port 2 clock
        .i_joy_d1_n         ( I_JOY_D1_N        ), // [I][1]   Port 1 data
        .i_joy_d2_n         ( I_JOY_D2_N        ), // [I][1]   Port 2 data
        .o_frame            ( w_frame           ), // [O][1]   Frame toggle
        .o_overrun          ( w_overrun         ), // [O][1]   Line overrun
        .o_loading          ( w_loading         ), // [O][1]   Loading a ROM
        .i_rom_we           ( 1'b0              ), // [I][1]   Built-in ROM: no writes
        .i_rom_wadr         ( '0                ), // [I][15]
        .i_rom_wdat         ( 8'h00             ), // [I][8]
        .i_rom_hirom        ( 1'b0              ), // [I][1]   LoROM
        .i_ext_en           ( 1'b0              ), // [I][1]   No external ROM
        .i_ext_hirom        ( 1'b0              ), // [I][1]
        .i_ext_rom_mask     ( 22'd0             ), // [I][22]
        .i_ext_sram_en      ( 1'b0              ), // [I][1]
        .i_ext_sram_mask    ( 17'd0             ), // [I][17]
        .o_ext_rd           (                   ), // [O][1]
        .o_ext_adr          (                   ), // [O][22]
        .i_ext_dat          ( 8'h00             ), // [I][8]
        .i_ext_rdy          ( 1'b1              ), // [I][1]
        .i_rxd              ( I_UART_RXD        ), // [I][1]   UART in
        .o_txd              ( O_UART_TXD        ), // [O][1]   UART out
        .o_sd_clk           ( O_SD_CLK          ), // [O][1]   SDRAM clock
        .o_sd_cke           ( O_SD_CKE          ), // [O][1]   Clock enable
        .o_sd_cs_n          ( O_SD_CS_N         ), // [O][1]   Chip select
        .o_sd_ras_n         ( O_SD_RAS_N        ), // [O][1]   RAS
        .o_sd_cas_n         ( O_SD_CAS_N        ), // [O][1]   CAS
        .o_sd_we_n          ( O_SD_WE_N         ), // [O][1]   WE
        .o_sd_dqm           ( w_sd_dqm          ), // [O][1]   Byte masks
        .o_sd_ba            ( O_SD_BS           ), // [O][2]   Bank
        .o_sd_a             ( O_SD_A            ), // [O][13]  Address
        .o_sd_dq            ( w_sd_dq           ), // [O][16]  Write data
        .o_sd_dq_oe         ( w_sd_dq_oe        ), // [O][1]   Drive DQ
        .i_sd_dq            ( T_SD_DQ           )); // [I][16]  Read data

endmodule : snes_board_top
`default_nettype wire
