//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_board.sv
//  Module:      snes_board
//  Description:
//      The SNES on the master clock with its outputs for the board: snes, snes_ppu and snes_apu,
//      a LoROM cartridge in block RAM loaded at build time, a line-doubled VGA picture, 1-bit
//      audio and two controller ports.
//
//  Date:        2026-11-07
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_board
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          ROM_ADR = 18         // Cartridge bytes, log 2: 256 KB fits the M9Ks
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_hsync,              // VGA horizontal sync, active low
    output wire           o_vsync,              // VGA vertical sync, active low
    output wire  [4:0]    o_r,                  // VGA red
    output wire  [4:0]    o_g,                  // VGA green
    output wire  [4:0]    o_b,                  // VGA blue
    output wire           o_audio_l,            // Left, 1 bit, for an RC filter
    output wire           o_audio_r,            // Right, 1 bit, for an RC filter
    output wire           o_joy_latch,          // Controllers: latch
    output wire           o_joy_clk1,           // Port 1 clock
    output wire           o_joy_clk2,           // Port 2 clock
    input  wire           i_joy_d1_n,           // Port 1 data, low is pressed
    input  wire           i_joy_d2_n,           // Port 2 data, low is pressed
    output wire           o_frame,              // Toggles with each frame
    output wire           o_overrun             // A line ran out of time (sticky)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int SETINI_OVERSCAN  = 8 * 8'h33 + 2;    // o_regs bit of SETINI's overscan
    localparam int SETINI_INTERLACE = 8 * 8'h33;        // o_regs bit of SETINI's interlace

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    (* ramstyle = "M9K, no_rw_check", ram_init_file = "snes_rom.mif" *)
    logic [7:0]  r_rom [0:(1<<ROM_ADR)-1];
    logic [7:0]  r_rom_q;                       // Cartridge read
    logic        r_frame;
    logic        r_vblank_q;

    // Wire / connectivity signals
    // verilator lint_off UNUSEDSIGNAL
    wire  [23:0] w_cart_adr;                    // LoROM ignores bits 23 and 15
    // verilator lint_on UNUSEDSIGNAL
    wire  [1:0]  w_port1;
    wire  [1:0]  w_port2;
    wire         w_joy_latch;
    wire         w_joy_clk1;
    wire         w_joy_clk2;
    wire  [7:0]  w_bbus_adr;
    wire  [7:0]  w_wdat;
    wire  [7:0]  w_ppu_dat;
    wire         w_ppu_hit;
    wire         w_bbus_rd_stb;
    wire         w_bbus_wr_stb;
    wire         w_vblank;
    wire         w_hblank;
    wire  [8:0]  w_h;
    wire  [8:0]  w_v;
    wire         w_dot_tick;
    wire         w_field;
    wire  [31:0] w_apu_to;
    wire  [31:0] w_apu_from;
    wire  [3:0]  w_apu_wr;
    wire  [415:0] w_regs;
    wire         w_pix_valid;
    wire  [7:0]  w_pix_x;
    wire  [14:0] w_pix_main;
    wire  [14:0] w_pix_sub;
    wire  [15:0] w_left;
    wire  [15:0] w_right;
    wire         w_sample_valid;
    wire  [ROM_ADR-1:0] w_rom_adr;

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_rom_adr = ROM_ADR'({w_cart_adr[22:16], w_cart_adr[14:0]});
    assign o_frame   = r_frame;

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : ROM_READ
        r_rom_q <= r_rom[w_rom_adr];
    end : ROM_READ

    always_ff @(posedge i_clk) begin : FRAME_COUNT
        if (!i_rst_n) begin
            r_frame    <= 1'b0;
            r_vblank_q <= 1'b0;
        end
        else begin
            r_vblank_q <= w_vblank;
            if (w_vblank && !r_vblank_q) r_frame <= !r_frame;
        end
    end : FRAME_COUNT

    //-----------------------------------------------------------------------------------
    //  Module instances
    //-----------------------------------------------------------------------------------
    snes
    u_snes
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_port1            ( w_port1           ), // [I][2]   Controller 1
        .i_port2            ( w_port2           ), // [I][2]   Controller 2
        .i_overscan         ( w_regs[SETINI_OVERSCAN] ), // [I][1] 239 lines
        .i_interlace        ( w_regs[SETINI_INTERLACE] ), // [I][1] Interlace
        .o_field            ( w_field           ), // [O][1]   Interlace field
        .i_cart_dat         ( r_rom_q           ), // [I][8]   Cartridge data
        .i_bbus_dat         ( w_ppu_hit ? w_ppu_dat : 8'h00 ), // [I][8] B-bus read data
        .i_abort_n          ( 1'b1              ), // [I][1]   Abort
        .i_apu_from         ( w_apu_from        ), // [I][32]  APU ports
        .o_cart_adr         ( w_cart_adr        ), // [O][24]  Cartridge address
        .o_cart_rd          (                   ), // [O][1]   Cartridge read
        .o_cart_wr          (                   ), // [O][1]   Cartridge write
        .o_bbus_adr         ( w_bbus_adr        ), // [O][8]   B-bus address
        .o_bbus_rd          (                   ), // [O][1]   B-bus read
        .o_bbus_wr          (                   ), // [O][1]   B-bus write
        .o_bbus_rd_stb      ( w_bbus_rd_stb     ), // [O][1]   B-bus read strobe
        .o_bbus_wr_stb      ( w_bbus_wr_stb     ), // [O][1]   B-bus write strobe
        .o_wdat             ( w_wdat            ), // [O][8]   Write data
        .o_joy_latch        ( w_joy_latch       ), // [O][1]   Controller latch
        .o_joy_clk1         ( w_joy_clk1        ), // [O][1]   Controller 1 clock
        .o_joy_clk2         ( w_joy_clk2        ), // [O][1]   Controller 2 clock
        .o_dot_tick         ( w_dot_tick        ), // [O][1]   Dot boundary
        .o_h                ( w_h               ), // [O][9]   H counter
        .o_v                ( w_v               ), // [O][9]   V counter
        .o_vblank           ( w_vblank          ), // [O][1]   V-blank
        .o_hblank           ( w_hblank          ), // [O][1]   H-blank
        .o_apu_to           ( w_apu_to          ), // [O][32]  APU ports
        .o_apu_wr           ( w_apu_wr          )); // [O][4]   APU port strobes

    snes_joy_pins
    u_joy
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_latch            ( w_joy_latch       ), // [I][1]   Latch from the core
        .i_clk1_stb         ( w_joy_clk1        ), // [I][1]   Port 1 strobe
        .i_clk2_stb         ( w_joy_clk2        ), // [I][1]   Port 2 strobe
        .o_port1            ( w_port1           ), // [O][2]   Port 1 to the core
        .o_port2            ( w_port2           ), // [O][2]   Port 2 to the core
        .o_pin_latch        ( o_joy_latch       ), // [O][1]   Latch pin
        .o_pin_clk1         ( o_joy_clk1        ), // [O][1]   Port 1 clock pin
        .o_pin_clk2         ( o_joy_clk2        ), // [O][1]   Port 2 clock pin
        .i_pin_d1_n         ( i_joy_d1_n        ), // [I][1]   Port 1 data pin
        .i_pin_d2_n         ( i_joy_d2_n        )); // [I][1]   Port 2 data pin

    snes_ppu
    u_ppu
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_adr              ( w_bbus_adr        ), // [I][8]   B-bus address
        .i_dat              ( w_wdat            ), // [I][8]   Write data
        .i_wr_stb           ( w_bbus_wr_stb     ), // [I][1]   Write strobe
        .i_rd_stb           ( w_bbus_rd_stb     ), // [I][1]   Read strobe
        .o_dat              ( w_ppu_dat         ), // [O][8]   Read data
        .o_hit              ( w_ppu_hit         ), // [O][1]   Address is ours
        .i_vblank           ( w_vblank          ), // [I][1]   V-blank
        .i_hblank           ( w_hblank          ), // [I][1]   H-blank
        .i_h                ( w_h               ), // [I][9]   H counter
        .i_v                ( w_v               ), // [I][9]   V counter
        .i_dot_tick         ( w_dot_tick        ), // [I][1]   Dot boundary
        .i_field            ( w_field           ), // [I][1]   Interlace field
        .o_regs             ( w_regs            ), // [O][416] Registers
        .o_pix_valid        ( w_pix_valid       ), // [O][1]   Pixel strobe
        .o_x                ( w_pix_x           ), // [O][8]   Column
        .o_y                (                   ), // [O][8]   Line
        .o_main             ( w_pix_main        ), // [O][15]  Pixel
        .o_sub              ( w_pix_sub         ), // [O][15]  Half-pixel
        .o_overrun          ( o_overrun         )); // [O][1]   Line overrun

    snes_apu
    u_apu
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_apu_to           ( w_apu_to          ), // [I][32]  Ports from the CPU
        .i_apu_wr           ( w_apu_wr          ), // [I][4]   Port strobes
        .o_apu_from         ( w_apu_from        ), // [O][32]  Ports to the CPU
        .o_left             ( w_left            ), // [O][16]  Left sample
        .o_right            ( w_right           ), // [O][16]  Right sample
        .o_valid            ( w_sample_valid    )); // [O][1]   Sample strobe

    snes_vga_out
    u_vga
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_v                ( w_v               ), // [I][9]   V counter
        .i_pix_valid        ( w_pix_valid       ), // [I][1]   Pixel strobe
        .i_x                ( w_pix_x           ), // [I][8]   Column
        .i_main             ( w_pix_main        ), // [I][15]  Pixel
        .i_sub              ( w_pix_sub         ), // [I][15]  Half-pixel
        .o_hsync            ( o_hsync           ), // [O][1]   Horizontal sync
        .o_vsync            ( o_vsync           ), // [O][1]   Vertical sync
        .o_active           (                   ), // [O][1]   Picture area
        .o_r                ( o_r               ), // [O][5]   Red
        .o_g                ( o_g               ), // [O][5]   Green
        .o_b                ( o_b               )); // [O][5]   Blue

    snes_audio_sdm
    u_sdm_left
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_sample           ( w_left            ), // [I][16]  Sample
        .i_valid            ( w_sample_valid    ), // [I][1]   Sample strobe
        .o_bit              ( o_audio_l         )); // [O][1]   Output

    snes_audio_sdm
    u_sdm_right
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_sample           ( w_right           ), // [I][16]  Sample
        .i_valid            ( w_sample_valid    ), // [I][1]   Sample strobe
        .o_bit              ( o_audio_r         )); // [O][1]   Output

endmodule : snes_board
`default_nettype wire
