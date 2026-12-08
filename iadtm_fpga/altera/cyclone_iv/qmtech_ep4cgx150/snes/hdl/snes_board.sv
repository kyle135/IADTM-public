//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_board.sv
//  Module:      snes_board
//  Description:
//      The SNES on the master clock with its outputs for the board: snes, snes_ppu and snes_apu,
//      a line-doubled VGA picture, 1-bit audio and two controller ports. The cartridge:
//        - From power-up, a 32 KB LoROM in block RAM, built in (the demo by default).
//        - Once snes_uart_loader has received a ROM over the UART, that ROM from the SDRAM
//          (snes_cart_sdram, up to 4 MB, LoROM or HiROM), with the SRAM size its loader
//          header gave. The SNES is held in reset while the ROM arrives.
//        - SRAM, up to 128 KB (2^SRAM_ADR bytes), in block RAM. It is not kept over a power cycle.
//        - With i_ext_en (and no UART load), an external ROM through the o_ext_*/i_ext_* port,
//          e.g. a cache in front of the ZedBoard's PS DDR: o_ext_rd marks a real read of ROM
//          byte o_ext_adr, and i_ext_rdy says i_ext_dat is that byte (the core waits for it).
//          Tie i_ext_en low and i_ext_rdy high when there is none.
//      snes_cart_map decodes the A-bus address for whichever cartridge is in use.
//
//  Date:        2026-11-08
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_board
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          DEMO_ADR     = 15,   // Built-in ROM bytes, log 2
    parameter int          SRAM_ADR     = 17,   // Cartridge SRAM bytes, log 2 (<= 17)
    parameter int          CLKS_PER_BIT = 23,   // UART: 21.477 MHz / 921,600 baud
    parameter int          T_PU_US      = 200,  // SDRAM power-up wait [us]
    parameter              ROM_HEX      = ""    // Built-in ROM contents for $readmemh; empty:
                                                // ram_init_file (Quartus) or the bench loads it
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_clk2,               // [CLK] Twice that, edges aligned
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
    output wire  [15:0]   o_sample_l,           // Left, signed, the DSP's 32 kHz sample, held
    output wire  [15:0]   o_sample_r,           // Right (for a codec in place of the bit streams)
    output wire           o_joy_latch,          // Controllers: latch
    output wire           o_joy_clk1,           // Port 1 clock
    output wire           o_joy_clk2,           // Port 2 clock
    input  wire           i_joy_d1_n,           // Port 1 data, low is pressed
    input  wire           i_joy_d2_n,           // Port 2 data, low is pressed
    output wire           o_frame,              // Toggles with each frame
    output wire           o_overrun,            // A line ran out of time (sticky)
    output wire           o_loading,            // A ROM is arriving over the UART
    //------------------------------------------//---------------------------------------
    // Built-in ROM write port (e.g. an SD loader; hold i_rst_n low while writing)
    //------------------------------------------//---------------------------------------
    input  wire           i_rom_we,             // Write a byte of the built-in ROM
    input  wire  [DEMO_ADR-1:0] i_rom_wadr,     // Byte
    input  wire  [7:0]    i_rom_wdat,           // Data
    input  wire           i_rom_hirom,          // The built-in ROM is HiROM
    //------------------------------------------//---------------------------------------
    // External cartridge ROM (tie i_ext_en low and i_ext_rdy high if unused)
    //------------------------------------------//---------------------------------------
    input  wire           i_ext_en,             // Use the external ROM (static while running)
    input  wire           i_ext_hirom,          // It is HiROM
    input  wire  [21:0]   i_ext_rom_mask,       // ROM bytes - 1 (a power of two - 1)
    input  wire           i_ext_sram_en,        // The cartridge has SRAM
    input  wire  [16:0]   i_ext_sram_mask,      // SRAM bytes - 1
    output wire           o_ext_rd,             // A cartridge read of the ROM
    output wire  [21:0]   o_ext_adr,            // ROM byte
    input  wire  [7:0]    i_ext_dat,            // Its data
    input  wire           i_ext_rdy,            // i_ext_dat is the byte at o_ext_adr
    //------------------------------------------//---------------------------------------
    // UART                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rxd,                // From the PC
    output wire           o_txd,                // To the PC
    //------------------------------------------//---------------------------------------
    // SDRAM                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_clk,             // Clock
    output wire           o_sd_cke,             // Clock enable
    output wire           o_sd_cs_n,            // Chip select
    output wire           o_sd_ras_n,           // Row address strobe
    output wire           o_sd_cas_n,           // Column address strobe
    output wire           o_sd_we_n,            // Write enable
    output wire           o_sd_dqm,             // Both byte masks
    output wire  [1:0]    o_sd_ba,              // Bank
    output wire  [12:0]   o_sd_a,               // Address
    output wire  [15:0]   o_sd_dq,              // Write data
    output wire           o_sd_dq_oe,           // Drive o_sd_dq
    input  wire  [15:0]   i_sd_dq               // Read data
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
    logic [7:0]  r_rom [0:(1<<DEMO_ADR)-1];     // Built-in ROM
    if (ROM_HEX != "") begin : g_rom_init      // Vivado and other tools without ram_init_file
        initial $readmemh(ROM_HEX, r_rom);
    end
    logic [7:0]  r_rom_q;
    (* ramstyle = "M9K, no_rw_check" *)
    logic [7:0]  r_sram [0:(1<<SRAM_ADR)-1];    // Cartridge SRAM
    logic [7:0]  r_sram_q;
    logic        r_ph;                          // Toggles every clock, for snes_cart_sdram
    logic        r_frame;
    logic        r_vblank_q;

    // Wire / connectivity signals
    wire  [23:0] w_cart_adr;
    wire         w_cart_wr;
    wire         w_cart_rd;
    wire         w_ext;                         // The external ROM is in use
    wire  [7:0]  w_cart_dat;
    wire         w_rom_sel;
    wire  [21:0] w_rom_adr;
    wire         w_sram_sel;
    wire  [16:0] w_sram_adr;
    wire  [15:0] w_sd_word;
    wire         w_core_rst_n;                  // SNES reset, held while loading
    wire         w_wr_tgl;
    wire  [21:1] w_wr_word;
    wire  [15:0] w_wr_dat;
    wire         w_wr_ack;
    wire         w_loaded;
    wire         w_hirom;
    wire  [21:0] w_rom_mask;
    wire         w_sram_en;
    wire  [16:0] w_sram_mask;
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

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_frame      = r_frame;
    assign w_core_rst_n = i_rst_n && !o_loading;
    assign w_ext        = i_ext_en && !w_loaded;
    assign o_ext_rd     = w_ext && w_rom_sel && w_cart_rd;
    assign o_ext_adr    = w_rom_adr;
    // SRAM, else ROM: the loaded one from the SDRAM, the external one, or the built-in one
    assign w_cart_dat   = w_sram_sel ? r_sram_q
                        : !w_rom_sel ? 8'h00
                        : w_ext      ? i_ext_dat
                        : !w_loaded  ? r_rom_q
                        : w_rom_adr[0] ? w_sd_word[15:8] : w_sd_word[7:0];

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : ROM_READ
        r_rom_q <= r_rom[w_rom_adr[DEMO_ADR-1:0]];
        if (i_rom_we) r_rom[i_rom_wadr] <= i_rom_wdat;
    end : ROM_READ

    always_ff @(posedge i_clk) begin : SRAM_ACCESS
        r_sram_q <= r_sram[w_sram_adr[SRAM_ADR-1:0]];
        if (w_cart_wr && w_sram_sel) r_sram[w_sram_adr[SRAM_ADR-1:0]] <= w_wdat;
    end : SRAM_ACCESS

    always_ff @(posedge i_clk) begin : PHASE
        if (!i_rst_n) r_ph <= 1'b0;
        else          r_ph <= !r_ph;
    end : PHASE

    always_ff @(posedge i_clk) begin : FRAME_COUNT
        if (!w_core_rst_n) begin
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
    // The built-in ROM until one is loaded
    snes_cart_map
    u_map
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_adr              ( w_cart_adr        ), // [I][24]  A-bus address
        .i_hirom            ( w_loaded ? w_hirom : w_ext ? i_ext_hirom : i_rom_hirom ), // [I][1] HiROM
        .i_rom_mask         ( w_loaded ? w_rom_mask : w_ext ? i_ext_rom_mask
                                       : 22'((1 << DEMO_ADR) - 1) ), // [I][22] ROM size
        .i_sram_en          ( (w_loaded && w_sram_en) || (w_ext && i_ext_sram_en) ), // [I][1] SRAM
        .i_sram_mask        ( w_ext ? i_ext_sram_mask : w_sram_mask ), // [I][17] SRAM size
        .o_rom_sel          ( w_rom_sel         ), // [O][1]   In ROM
        .o_rom_adr          ( w_rom_adr         ), // [O][22]  ROM byte
        .o_sram_sel         ( w_sram_sel        ), // [O][1]   In SRAM
        .o_sram_adr         ( w_sram_adr        )); // [O][17]  SRAM byte

    snes_cart_sdram
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .T_PU_US            ( T_PU_US           )) // Power-up wait
    u_sdram
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk2             ( i_clk2            ), // [I][1]   Twice the master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_ph               ( r_ph              ), // [I][1]   Master clock phase
        .i_rd_sel           ( w_loaded && !o_loading && w_rom_sel ), // [I][1] ROM read
        .i_rd_word          ( w_rom_adr[21:1]   ), // [I][21]  ROM word
        .o_word             ( w_sd_word         ), // [O][16]  Word read
        .i_wr_tgl           ( w_wr_tgl          ), // [I][1]   Write request
        .i_wr_word          ( w_wr_word         ), // [I][21]  Write word
        .i_wr_dat           ( w_wr_dat          ), // [I][16]  Write data
        .o_wr_ack           ( w_wr_ack          ), // [O][1]   Write done
        .o_ready            (                   ), // [O][1]   Initialised
        .o_sd_clk           ( o_sd_clk          ), // [O][1]   SDRAM clock
        .o_sd_cke           ( o_sd_cke          ), // [O][1]   Clock enable
        .o_sd_cs_n          ( o_sd_cs_n         ), // [O][1]   Chip select
        .o_sd_ras_n         ( o_sd_ras_n        ), // [O][1]   RAS
        .o_sd_cas_n         ( o_sd_cas_n        ), // [O][1]   CAS
        .o_sd_we_n          ( o_sd_we_n         ), // [O][1]   WE
        .o_sd_dqm           ( o_sd_dqm          ), // [O][1]   Byte masks
        .o_sd_ba            ( o_sd_ba           ), // [O][2]   Bank
        .o_sd_a             ( o_sd_a            ), // [O][13]  Address
        .o_sd_dq            ( o_sd_dq           ), // [O][16]  Write data
        .o_sd_dq_oe         ( o_sd_dq_oe        ), // [O][1]   Drive DQ
        .i_sd_dq            ( i_sd_dq           )); // [I][16]  Read data

    snes_uart_loader
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLKS_PER_BIT       ( CLKS_PER_BIT      )) // Bit time
    u_loader
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_rxd              ( i_rxd             ), // [I][1]   UART in
        .o_txd              ( o_txd             ), // [O][1]   UART out
        .o_wr_tgl           ( w_wr_tgl          ), // [O][1]   Write request
        .o_wr_word          ( w_wr_word         ), // [O][21]  Write word
        .o_wr_dat           ( w_wr_dat          ), // [O][16]  Write data
        .i_wr_ack           ( w_wr_ack          ), // [I][1]   Write done
        .o_loading          ( o_loading         ), // [O][1]   Loading
        .o_loaded           ( w_loaded          ), // [O][1]   Loaded
        .o_hirom            ( w_hirom           ), // [O][1]   HiROM
        .o_rom_mask         ( w_rom_mask        ), // [O][22]  ROM size
        .o_sram_en          ( w_sram_en         ), // [O][1]   SRAM present
        .o_sram_mask        ( w_sram_mask       )); // [O][17]  SRAM size

    snes
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CART_LAT           ( 3                 )) // ROM answers in 1 clock (block RAM) or up
    u_snes                                         // to 3 (SDRAM): hold the CPU after DMA
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( w_core_rst_n      ), // [I][1]   Reset active-low
        .i_port1            ( w_port1           ), // [I][2]   Controller 1
        .i_port2            ( w_port2           ), // [I][2]   Controller 2
        .i_overscan         ( w_regs[SETINI_OVERSCAN] ), // [I][1] 239 lines
        .i_interlace        ( w_regs[SETINI_INTERLACE] ), // [I][1] Interlace
        .o_field            ( w_field           ), // [O][1]   Interlace field
        .i_cart_dat         ( w_cart_dat        ), // [I][8]   Cartridge data
        .i_cart_rdy         ( !(w_ext && w_rom_sel) || i_ext_rdy ), // [I][1] Data valid
        .i_bbus_dat         ( w_ppu_hit ? w_ppu_dat : 8'h00 ), // [I][8] B-bus read data
        .i_abort_n          ( 1'b1              ), // [I][1]   Abort
        .i_apu_from         ( w_apu_from        ), // [I][32]  APU ports
        .o_cart_adr         ( w_cart_adr        ), // [O][24]  Cartridge address
        .o_cart_rd          ( w_cart_rd         ), // [O][1]   Cartridge read
        .o_cart_wr          ( w_cart_wr         ), // [O][1]   Cartridge write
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
        .i_rst_n            ( w_core_rst_n      ), // [I][1]   Reset active-low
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
        .i_rst_n            ( w_core_rst_n      ), // [I][1]   Reset active-low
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
        .i_rst_n            ( w_core_rst_n      ), // [I][1]   Reset active-low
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
        .i_rst_n            ( w_core_rst_n      ), // [I][1]   Reset active-low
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

    assign o_sample_l = w_left;
    assign o_sample_r = w_right;

    snes_audio_sdm
    u_sdm_left
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( w_core_rst_n      ), // [I][1]   Reset active-low
        .i_sample           ( w_left            ), // [I][16]  Sample
        .i_valid            ( w_sample_valid    ), // [I][1]   Sample strobe
        .o_bit              ( o_audio_l         )); // [O][1]   Output

    snes_audio_sdm
    u_sdm_right
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( w_core_rst_n      ), // [I][1]   Reset active-low
        .i_sample           ( w_right           ), // [I][16]  Sample
        .i_valid            ( w_sample_valid    ), // [I][1]   Sample strobe
        .o_bit              ( o_audio_r         )); // [O][1]   Output

endmodule : snes_board
`default_nettype wire
