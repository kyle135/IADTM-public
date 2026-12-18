//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sms.sv
//  Module:      sms
//  Description:
//      Staged SMS-focused top-level wrapper for board bring-up. This wrapper
//      wires the repository Z80 core to sms_cpu_map and exports board-facing I/O
//      with standards-compliant i_/o_/t_ naming.
//
// .---------------.--------------------------------------------------------------------.
// | Sub-system    | Specification (Master System Model 1)                              |
// :---------------+--------------------------------------------------------------------:
// | CPU           | Z80A 8-bit @ 3.58 MHz (NTSC) / 3.55 MHz (PAL) • 16-bit address –   |
// |               | 64 KB space                                                        |
// | VDP           | Sega 315-5124 (NTSC) / 315-5246 (PAL) TMS9918-derived: 2× pattern  |
// |               | tables, 32 sprites (8 per scan-line) VRAM 16 KB (dual 8 KB SRAM,   |
// |               | 5 ns page registers)                                               |
// | Palette       | 64 colours (6-bit RGB) – 32 on-screen (background & sprite)        |
// | Audio         | TI SN76489 PSG (integrated into VDP) – 3 square + 1 noise          |
// |               | Expansion pin-out for YM2413 FM (used in JP “FM Unit” & Mark III) |
// | Main RAM      | 2 × 8 KB HM6264 (work-RAM) @ ~150 ns                               |
// | Cartridge ROM | Up to 4 Mbit/512 KB (LoROM/HiROM mapper chips: Sega 315-5235, 315- |
// |               | 5208, etc.)                                                        |
// | BIOS          | 8 KB mask ROM ver 1.3 (NA/EU) — intro menu + hidden Snail Maze     |
// |               | (hold ↑+1+2)                                                       |
// | I/O           | 2× DE-9 game-pad, RF-UHF & 8-pin AV, Card slot (36-pin), 50-pin    |
// |               | cart, 35-pin EXT                                                   |
// '--------------'---------------------------------------------------------------------'
//
// SYSTEM OVERVIEW (how the pieces fit together)
// ---------------------------------------------
//   z80 <-> sms_cpu_map : the Z80 runs cartridge code; sms_cpu_map decodes its
//        memory bus (ROM via the Sega mapper + 8 KB WRAM) and its I/O bus, turning
//        $BE/$BF/$7F/$DC/$DD accesses into VDP/PSG/joypad strobes.
//   sms_cpu_map -> sms_vdp_regs : $BE/$BF command+data drive the VDP register file,
//        VRAM/CRAM writes, and the frame interrupt.
//   sms_vdp_regs -> sms_vdp_render : register values + VRAM/CRAM feed the pixel
//        renderer, which draws background + sprites to the VGA output.
//   sms_cpu_map -> sms_psg : $7F writes drive the SN76489-style sound (o_beep).
//   vga_syn_counters : generates the 640x480 VGA timing the renderer draws into.
//
// CLOCK / RESET DOMAINS
// ---------------------
//   i_clk      50 MHz   : vga_syn_counters, sms_vdp_render (pixel domain), and the
//                         clock-divider / reset-sync flops.
//   r_cpu_clk ~3.58 MHz : z80, sms_cpu_map, sms_vdp_regs, sms_psg, heartbeat.
//   Crossings: CPU-domain VRAM/CRAM writes + register values feed the 50 MHz
//   renderer; VGA-domain vsync + sprite status feed back into sms_vdp_regs.
//---------------------------------------------------------------------------------------
`default_nettype none
module sms #(
    parameter int ROM_DEPTH = 524288,
    parameter int ROM_ADDR_BITS = 19,
    parameter int CPU_DIV = 14                  // i_clk cycles per CPU clock (50 MHz / 14 = 3.571 MHz)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // System clock (50 MHz)
    input  wire         i_rst_n,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Board user I/O                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [1:0]   o_leds,                 // User LEDs (active-low)
    input  wire [1:0]   i_ckey,                 // User keys (active-low)
    output wire [3:0]   o_dig,                  // Seven-segment digit enables
    output wire [7:0]   o_seg,                  // Seven-segment segment outputs
    output wire         o_beep,                 // Buzzer output
    output wire [5:0]   o_audio_level,          // PSG mix, 0-60, on the CPU clock (for a codec)
    //------------------------------------------//---------------------------------------
    // VGA output                               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         o_vga_hsync,            // VGA horizontal sync
    output wire         o_vga_vsync,            // VGA vertical sync
    output wire [4:0]   o_vga_r,                // VGA red resistor ladder (5-bit)
    output wire [5:0]   o_vga_g,                // VGA green resistor ladder (6-bit)
    output wire [4:0]   o_vga_b,                // VGA blue resistor ladder (5-bit)
    //------------------------------------------//---------------------------------------
    // MicroSD SPI interface                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         o_sd_mosi,              // SD SPI controller-out/card-in
    output wire         o_sd_cs_n,              // SD SPI chip select (active-low)
    input  wire         i_sd_miso,              // SD SPI card-out/controller-in
    output wire         o_sd_clk                // SD SPI clock
`ifdef SMS_EXTERNAL_ROM
    //------------------------------------------//---------------------------------------
    // Cartridge ROM on the board (SMS_EXTERNAL_ROM) // Descriptions
    //------------------------------------------//---------------------------------------
    ,output wire [18:0] o_ext_rom_adr,          // ROM byte address (after the Sega mapper)
    input  wire [7:0]   i_ext_rom_rdat          // ROM byte at o_ext_rom_adr
`endif
`ifdef SMS_EXTERNAL_PAD
    //------------------------------------------//---------------------------------------
    // Controller from the board (SMS_EXTERNAL_PAD) // Descriptions
    //------------------------------------------//---------------------------------------
    ,input  wire [5:0]  i_pad1,                 // Player 1 (pressed = 1): [0] Up [1] Down
                                                // [2] Left [3] Right [4] Button 1 [5] Button 2
    input  wire [5:0]   i_pad2,                 // Player 2, the same bits (sms_joypad packs both)
    input  wire         i_pause_n              // Pause button (NMI, active low)
`endif
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Clock divider for CPU clock (~3.58 MHz)  //---------------------------------------
    reg  [ 3:0] r_div_cnt    = 4'd0;            // Clock divider counter (0 .. CPU_DIV-1)
    reg         r_cpu_clk    = 1'b0;            // CPU clock output
    reg  [ 1:0] r_rst_n_sync = 2'b00;           // Synchronized CPU reset (active-low)
    reg  [24:0] r_heartbeat  = 25'd0;           // Heartbeat counter for LED toggling
    // CPU Interface                            //---------------------------------------
    wire        w_cpu_rst_n;                     // CPU reset (active-low)
    wire [ 7:0] w_cpu_dat_i;                    // CPU data input
    wire [ 7:0] w_cpu_dat_o;                    // CPU data output
    wire [15:0] w_cpu_adr;                      // CPU address bus
    wire        w_cpu_m1_n;                     // CPU M1 (active-low)
    wire        w_cpu_mreq_n;                   // CPU memory request (active-low)
    wire        w_cpu_iorq_n;                   // CPU I/O request (active-low)
    wire        w_cpu_rd_n;                     // CPU read strobe (active-low)
    wire        w_cpu_wr_n;                     // CPU write strobe (active-low)
    wire        w_cpu_rfsh_n;                   // CPU refresh strobe (active-low)
    wire        w_cpu_halt_n;                   // CPU halt status (active-low)
    wire        w_cpu_busak_n;                  // CPU bus acknowledge (active-low)
    // Joypad state                             //---------------------------------------
    wire [ 5:0] w_pad1;                         // Player 1 pad (pressed = 1)
    wire [ 5:0] w_pad2;                         // Player 2 pad (pressed = 1)
    wire [ 7:0] w_joypad1_state;                // Port $DC byte from sms_joypad (0 = pressed)
    wire [ 7:0] w_joypad2_state;                // Port $DD byte from sms_joypad (0 = pressed)
    // VGA timing and video output              //---------------------------------------
    wire [10:0] w_h_count;                      // Horizontal pixel counter
    wire [10:0] w_v_count;                      // Vertical pixel counter
    wire        w_h_blank;                      // Horizontal blanking signal
    wire        w_v_blank;                      // Vertical blanking signal
    wire        w_active_video;                 // Active video signal
    wire [7:0]  w_pixel_r;                      // VGA red pixel output (8-bit)
    wire [7:0]  w_pixel_g;                      // VGA green pixel output (8-bit)
    wire [7:0]  w_pixel_b;                      // VGA blue pixel output (8-bit)
    // VDP interface                            //---------------------------------------
    wire        w_vdp_data_wr;                  // VDP data port write pulse
    wire        w_vdp_data_rd;                  // VDP data port read pulse
    wire        w_vdp_ctrl_wr;                  // VDP control port write pulse
    wire        w_vdp_ctrl_rd;                  // VDP control port read pulse
    wire [ 7:0] w_vdp_wdata;                    // VDP write data
    wire        w_psg_wr;                       // PSG write pulse
    wire [ 7:0] w_psg_wdata;                    // PSG write data
    wire        w_map_int_n;                    // sms_cpu_map INT passthrough (VDP int_n via map)
    wire        w_cpu_int_n;                    // combined Z80 INT (active-low AND of all sources)
    // PSG audio output                         //---------------------------------------
    wire        w_psg_audio;                    // PSG audio output
    // VDP registers and status                 //---------------------------------------
    wire [ 7:0] w_vdp_data_rdata;               // VDP data port read data
    wire [ 7:0] w_vdp_ctrl_rdata;               // VDP control port read data
    wire        w_vdp_int_n;                    // VDP interrupt (active-low)
    wire [ 7:0] w_vdp_reg0;                     // VDP register 0
    wire [ 7:0] w_vdp_reg1;                     // VDP register 1
    wire [ 7:0] w_vdp_reg2;                     // VDP register 2
    wire [ 7:0] w_vdp_reg3;                     // VDP register 3
    wire [ 7:0] w_vdp_reg4;                     // VDP register 4
    wire [ 7:0] w_vdp_reg5;                     // VDP register 5
    wire [ 7:0] w_vdp_reg6;                     // VDP register 6
    wire [ 7:0] w_vdp_reg7;                     // VDP register 7
    wire [ 7:0] w_vdp_reg8;                     // VDP register 8
    wire [ 7:0] w_vdp_reg9;                     // VDP register 9
    wire [ 7:0] w_vdp_reg10;                    // VDP register 10
    wire        w_line_int_n;                   // Line interrupt (active-low)
    wire        w_sprite_ovr;                   // Sprite overflow flag
    wire        w_sprite_col;                   // Sprite collision flag
    // VRAM and CRAM interface                  //---------------------------------------
    wire        w_vram_wr;                      // VRAM write enable
    wire [13:0] w_vram_addr;                    // VRAM address bus
    wire [ 7:0] w_vram_wdata;                   // VRAM write data bus
    wire        w_cram_wr;                      // CRAM write enable
    wire [4:0]  w_cram_addr;                    // CRAM address bus
    wire [7:0]  w_cram_wdata;                   // CRAM write data bus
    wire [13:0] w_vram_cpu_rd_addr;             // VRAM CPU read address
    wire [7:0]  w_vram_cpu_rdata;               // VRAM CPU read data

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_cpu_rst_n = r_rst_n_sync[1];
    // CPU INT = active-low AND of the interrupt sources. Two are distinct: the VDP
    // frame/vblank int (w_vdp_int_n) and the line int (w_line_int_n). w_map_int_n is
    // a redundant copy of w_vdp_int_n routed back out through sms_cpu_map.
    assign w_cpu_int_n = w_map_int_n & w_vdp_int_n & w_line_int_n;
    // Pads: from the board (SMS_EXTERNAL_PAD), or else the two user keys (active-low)
    // as player 1's Up and Down. sms_joypad packs them into the port bytes.
`ifdef SMS_EXTERNAL_PAD
    assign w_pad1 = i_pad1;
    assign w_pad2 = i_pad2;
`else
    assign w_pad1 = {4'b0000, ~i_ckey[1], ~i_ckey[0]};
    assign w_pad2 = 6'b000000;
`endif
    sms_joypad u_sms_joypad (
        .i_pad1             ( w_pad1            ), // [ 6] Player 1 (pressed = 1)
        .i_pad2             ( w_pad2            ), // [ 6] Player 2 (pressed = 1)
        .o_port_dc          ( w_joypad1_state   ), // [ 8] Port $DC
        .o_port_dd          ( w_joypad2_state   )  // [ 8] Port $DD
    );
    // Board LEDs are active-low.                       //-------------------------------
    assign o_leds[0] = ~r_heartbeat[24];                // LED0: heartbeat blink (~0.1 Hz)
    assign o_leds[1] = w_cpu_mreq_n;                    // LED1: lit during MREQ (memory access)
    // 7-seg debug: o_seg low nibble = inverted low nibble of the CPU address (raw
    // segment lines, not hex-decoded); o_dig ties all four digit-enables to $F.
    assign o_dig = 4'hF;
    assign o_seg = {4'hF, ~w_cpu_adr[3:0]};

    assign o_beep = w_psg_audio;

    assign o_vga_r = w_pixel_r[7:3];
    assign o_vga_g = w_pixel_g[7:2];
    assign o_vga_b = w_pixel_b[7:3];

    // Park the card in SPI idle until the cartridge loader owns this interface.
    assign o_sd_mosi = 1'b1;
    assign o_sd_cs_n = 1'b1;
    assign o_sd_clk  = 1'b0;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // CPU clock: divide 50 MHz by 14 (toggle r_cpu_clk every 7 counts) = 3.571 MHz,
    // the closest integer division to the 3.579545 MHz NTSC Z80A rate.
    always_ff @(posedge i_clk, negedge i_rst_n) begin : CLK_DIVIDER
        if (!i_rst_n) begin
            r_div_cnt <= 4'd0;
            r_cpu_clk <= 1'b0;
        end
        else begin
            // Low for the first CPU_DIV/2 counts, high for the rest (an odd CPU_DIV
            // gives the longer half high); CPU_DIV = 14 is the 7-low, 7-high waveform.
            r_div_cnt <= (r_div_cnt == 4'(CPU_DIV - 1)) ? 4'd0 : r_div_cnt + 4'd1;
            if (r_div_cnt == 4'(CPU_DIV / 2 - 1))
                r_cpu_clk <= 1'b1;
            else if (r_div_cnt == 4'(CPU_DIV - 1))
                r_cpu_clk <= 1'b0;
        end
    end : CLK_DIVIDER

    // 2-FF reset bridge: assert reset asynchronously from i_rst_n, release it
    // synchronously into the r_cpu_clk domain (avoids reset-recovery metastability).
    always_ff @(posedge r_cpu_clk, negedge i_rst_n) begin : RST_SYNC
        if (!i_rst_n) begin
            r_rst_n_sync <= 2'b00;
        end
        else begin
            r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
        end
    end : RST_SYNC

    // Free-running counter for the LED0 heartbeat; bit 24 at 3.571 MHz blinks ~0.1 Hz.
    always_ff @(posedge r_cpu_clk, negedge w_cpu_rst_n) begin : HEARTBEAT_COUNTER
        if (!w_cpu_rst_n) begin
            r_heartbeat <= 25'd0;
        end
        else begin
            r_heartbeat <= r_heartbeat + 25'd1;
        end
    end : HEARTBEAT_COUNTER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // The Mk3 uses a Z80A microprocessor, clocked at 3.58 MHz.
    z80
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                  ( 16                ), // Address bus width
        .D                  ( 8                 )) // Data bus width
    u_z80                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( r_cpu_clk         ), // [ 1] CPU clock
        .i_rst_n             ( w_cpu_rst_n        ), // [ 1] CPU reset
        .i_ce               ( 1'b1              ), // [ 1] Clock enable: r_cpu_clk is already divided
        //-----------------------------------------//------------------------------------
        // CPU memory and I/O bus                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_wait_n           ( 1'b1              ), // [ 1] WAIT inactive
        .i_int_n            ( w_cpu_int_n       ), // [ 1] INT input
`ifdef SMS_EXTERNAL_PAD
        .i_nmi_n            ( i_pause_n         ), // [ 1] Pause button
`else
        .i_nmi_n            ( 1'b1              ), // [ 1] NMI inactive
`endif
        .i_busrq_n          ( 1'b1              ), // [ 1] BUSRQ inactive
        .i_dat              ( w_cpu_dat_i       ), // [ 8] Read data bus
        .o_dat              ( w_cpu_dat_o       ), // [ 8] Write data bus
        .o_adr              ( w_cpu_adr         ), // [16] Address bus
        .o_m1_n             ( w_cpu_m1_n        ), // [ 1] M1 strobe
        .o_mreq_n           ( w_cpu_mreq_n      ), // [ 1] Memory request
        .o_iorq_n           ( w_cpu_iorq_n      ), // [ 1] I/O request
        .o_rd_n             ( w_cpu_rd_n        ), // [ 1] Read strobe
        .o_wr_n             ( w_cpu_wr_n        ), // [ 1] Write strobe
        .o_rfsh_n           ( w_cpu_rfsh_n      ), // [ 1] Refresh strobe
        .o_halt_n           ( w_cpu_halt_n      ), // [ 1] Halt status
        .o_busak_n          ( w_cpu_busak_n     ));// [ 1] Bus acknowledge

    sms_cpu_map #(
        .ROM_DEPTH          ( ROM_DEPTH         ),
        .ROM_ADDR_BITS      ( ROM_ADDR_BITS     )
    ) u_sms_cpu_map
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( r_cpu_clk         ), // [I][1]  CPU clock
        .i_rst_n             ( w_cpu_rst_n        ), // [I][1]  CPU reset
        //-----------------------------------------//------------------------------------
        // CPU memory and I/O bus                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_cpu_addr         ( w_cpu_adr         ), // [16] CPU address bus
        .i_cpu_wdata        ( w_cpu_dat_o       ), // [ 8]  CPU write data bus
        .i_cpu_mreq_n       ( w_cpu_mreq_n      ), // [ 1]  Memory request (active-low)
        .i_cpu_iorq_n       ( w_cpu_iorq_n      ), // [ 1] I/O request (active-low)
        .i_cpu_rd_n         ( w_cpu_rd_n        ), // [ 1]  Read strobe (active-low)
        .i_cpu_wr_n         ( w_cpu_wr_n        ), // [ 1]  Write strobe (active-low)
        .o_cpu_rdata        ( w_cpu_dat_i       ), // [ 8]  CPU read data bus
        //-----------------------------------------//------------------------------------
        // Joypad and VDP sideband                 // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_joypad1_state    ( w_joypad1_state   ), // [ 8] Joypad 1 state
        .i_joypad2_state    ( w_joypad2_state   ), // [ 8] Joypad 2 state
        //-----------------------------------------//------------------------------------
        // VDP/PSG outgoing control                // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_vdp_data_rdata   ( w_vdp_data_rdata  ), // [ 8] VDP data port read data
        .i_vdp_ctrl_rdata   ( w_vdp_ctrl_rdata  ), // [ 8] VDP ctrl port read data (status)
        .i_vdp_int_n        ( w_vdp_int_n       ), // [ 1] VDP interrupt (active-low)
        .o_vdp_data_wr      ( w_vdp_data_wr     ), // [ 1] VDP data port write pulse
        .o_vdp_data_rd      ( w_vdp_data_rd     ), // [ 1] VDP data port read pulse
        .o_vdp_ctrl_wr      ( w_vdp_ctrl_wr     ), // [ 1] VDP control port write pulse
        .o_vdp_ctrl_rd      ( w_vdp_ctrl_rd     ), // [ 1] VDP control port read pulse
        .o_vdp_wdata        ( w_vdp_wdata       ), // [ 8] VDP write data
        .o_psg_wr           ( w_psg_wr          ), // [ 1] PSG write pulse
        .o_psg_wdata        ( w_psg_wdata       ), // [ 8] PSG write data
        .o_cpu_int_n        ( w_map_int_n       ) // [ 1] INT passthrough from VDP int_n
`ifdef SMS_EXTERNAL_ROM
        ,.o_ext_rom_adr     ( o_ext_rom_adr     ), // [19] ROM byte address
        .i_ext_rom_rdat     ( i_ext_rom_rdat    )  // [ 8] ROM byte
`endif
        );

    sms_psg u_sms_psg
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( r_cpu_clk         ), // [I][1]  CPU clock (~3.58 MHz)
        .i_rst_n             ( w_cpu_rst_n        ), // [I][1]  CPU reset
        //-----------------------------------------//------------------------------------
        // CPU write interface                     // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_wr               ( w_psg_wr          ), // [ 1] Write strobe
        .i_data             ( w_psg_wdata       ), // [ 8] Write data
        //-----------------------------------------//------------------------------------
        // Audio output                            // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_audio            ( w_psg_audio       ), // [ 1] PWM audio output
        .o_level            ( o_audio_level     ));// [ 6] Mix level

    sms_vdp_regs u_sms_vdp_regs
    (   //-----------------------------------------//-----------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//-----------------------------------
        .i_clk              ( r_cpu_clk         ), // [1] CPU clock
        .i_rst_n             ( w_cpu_rst_n        ), // [1] CPU reset
        //-----------------------------------------//-----------------------------------
        // CPU-side VDP port strobes               // Size & Descriptions
        //-----------------------------------------//-----------------------------------
        .i_vdp_data_wr      ( w_vdp_data_wr     ), // [ 1] Data port write pulse
        .i_vdp_data_rd      ( w_vdp_data_rd     ), // [ 1] Data port read pulse
        .i_vdp_ctrl_wr      ( w_vdp_ctrl_wr     ), // [ 1] Ctrl port write pulse
        .i_vdp_ctrl_rd      ( w_vdp_ctrl_rd     ), // [ 1] Ctrl port read pulse
        .i_vdp_wdata        ( w_vdp_wdata       ), // [ 8] Write data
        .o_vdp_data_rdata   ( w_vdp_data_rdata  ), // [ 8] Data port read data
        .o_vdp_ctrl_rdata   ( w_vdp_ctrl_rdata  ), // [ 8] Ctrl port read data (status)
        //-----------------------------------------//-----------------------------------
        // VRAM CPU access path                    // Size & Descriptions
        //-----------------------------------------//-----------------------------------
        .o_vram_cpu_rd_addr ( w_vram_cpu_rd_addr), // [14] VRAM CPU read address
        .i_vram_cpu_rdata   ( w_vram_cpu_rdata  ), // [ 8] VRAM CPU read data
        .o_vram_wr          ( w_vram_wr         ), // [ 1] VRAM write enable
        .o_vram_addr        ( w_vram_addr       ), // [14] VRAM write address
        .o_vram_wdata       ( w_vram_wdata      ), // [ 8] VRAM write data
        .o_cram_wr          ( w_cram_wr         ), // [ 1] CRAM write enable
        .o_cram_addr        ( w_cram_addr       ), // [ 5] CRAM write address
        .o_cram_wdata       ( w_cram_wdata      ), // [ 8] CRAM write data
        //-----------------------------------------//-----------------------------------
        // VSYNC from VGA timing                   // Size & Descriptions
        //-----------------------------------------//-----------------------------------
        .i_vsync_n          ( o_vga_vsync       ), // [ 1] VGA vsync (active-low)
        .i_sprite_ovr       ( w_sprite_ovr      ), // [ 1] Sticky sprite overflow status
        .i_sprite_col       ( w_sprite_col      ), // [ 1] Sticky sprite collision status
        //-----------------------------------------//-----------------------------------
        // Interrupt output                        // Size & Descriptions
        //-----------------------------------------//-----------------------------------
        .o_vdp_int_n        ( w_vdp_int_n       ), // [ 1] VDP interrupt (active-low)
        //-----------------------------------------//-----------------------------------
        // Exposed register file                   // Size & Descriptions
        //-----------------------------------------//-----------------------------------
        .o_reg0             ( w_vdp_reg0        ), // [ 8] VDP register 0
        .o_reg1             ( w_vdp_reg1        ), // [ 8] VDP register 1
        .o_reg2             ( w_vdp_reg2        ), // [ 8] VDP register 2
        .o_reg3             ( w_vdp_reg3        ), // [ 8] VDP register 3
        .o_reg4             ( w_vdp_reg4        ), // [ 8] VDP register 4
        .o_reg5             ( w_vdp_reg5        ), // [ 8] VDP register 5
        .o_reg6             ( w_vdp_reg6        ), // [ 8] VDP register 6
        .o_reg7             ( w_vdp_reg7        ), // [ 8] VDP register 7
        .o_reg8             ( w_vdp_reg8        ), // [ 8] VDP register 8
        .o_reg9             ( w_vdp_reg9        ), // [ 8] VDP register 9
        .o_reg10            ( w_vdp_reg10       ));// [ 8] VDP register 10

    // Under XILINX_ISE the Basys 2's 1-bit stub renderer (sms_vdp_render_ise) is used
    // unless SMS_FULL_RENDER asks for the Mode-4 renderer (the ML505 image).
`ifdef XILINX_ISE
`ifndef SMS_FULL_RENDER
`define SMS_RENDER_STUB
`endif
`endif
`ifdef SMS_RENDER_STUB
    sms_vdp_render_ise u_sms_vdp_render
`else
    sms_vdp_render u_sms_vdp_render
`endif
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Board pixel clock
        .i_rst_n             ( i_rst_n            ), // [I][1]  Reset
        //-----------------------------------------//------------------------------------
        // CPU VRAM/CRAM write port                // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_vram_wr          ( w_vram_wr         ), // [ 1] VRAM write enable
        .i_vram_addr        ( w_vram_addr       ), // [14] VRAM write address
        .i_vram_wdata       ( w_vram_wdata      ), // [ 8] VRAM write data
        .i_cram_wr          ( w_cram_wr         ), // [ 1] CRAM write enable
        .i_cram_addr        ( w_cram_addr       ), // [ 5] CRAM write address
        .i_cram_wdata       ( w_cram_wdata      ), // [ 8] CRAM write data
        //-----------------------------------------//------------------------------------
        // CPU VRAM read port                      // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_vram_cpu_rd_addr ( w_vram_cpu_rd_addr), // [14] VRAM CPU read address
        .o_vram_cpu_rdata   ( w_vram_cpu_rdata  ), // [ 8] VRAM CPU read data
        //-----------------------------------------//------------------------------------
        // VDP register inputs                     // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_reg0             ( w_vdp_reg0        ), // [ 8] VDP register 0
        .i_reg1             ( w_vdp_reg1        ), // [ 8] VDP register 1
        .i_reg2             ( w_vdp_reg2        ), // [ 8] VDP register 2
        .i_reg5             ( w_vdp_reg5        ), // [ 8] VDP register 5
        .i_reg6             ( w_vdp_reg6        ), // [ 8] VDP register 6
        .i_reg7             ( w_vdp_reg7        ), // [ 8] VDP register 7
        .i_reg8             ( w_vdp_reg8        ), // [ 8] VDP register 8
        .i_reg9             ( w_vdp_reg9        ), // [ 8] VDP register 9
        .i_reg10            ( w_vdp_reg10       ), // [ 8] VDP register 10
        .i_status_clr       ( w_vdp_ctrl_rd     ), // [ 1] VDP status clear pulse (read from ctrl port)
        //-----------------------------------------//------------------------------------
        // VGA timing inputs                       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_h_count          ( w_h_count         ), // [11] Horizontal counter
        .i_v_count          ( w_v_count         ), // [11] Vertical counter
        .i_active_video     ( w_active_video    ), // [ 1] Active display area
        //-----------------------------------------//------------------------------------
        // Pixel output                            // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_r                ( w_pixel_r         ), // [ 8] VGA red pixel output
        .o_g                ( w_pixel_g         ), // [ 8] VGA green pixel output
        .o_b                ( w_pixel_b         ), // [ 8] VGA blue pixel output
        .o_line_int_n       ( w_line_int_n      ), // [ 1] Line interrupt (active-low)
        .o_sprite_ovr       ( w_sprite_ovr      ), // [ 1] Sprite overflow flag
        .o_sprite_col       ( w_sprite_col      ));// [ 1] Sprite collision flag

    vga_syn_counters u_vga_syn_counters
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] Pixel clock (board 50 MHz)
        .i_rst_n             ( i_rst_n            ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // VGA timing outputs                      // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_h_count          ( w_h_count         ), // [11] Horizontal pixel counter
        .o_v_count          ( w_v_count         ), // [11] Vertical line counter
        .o_h_sync           ( o_vga_hsync       ), // [ 1] VGA horizontal sync output
        .o_v_sync           ( o_vga_vsync       ), // [ 1] VGA vertical sync output
        .o_h_blank          ( w_h_blank         ), // [ 1] High during horizontal blanking interval
        .o_v_blank          ( w_v_blank         ), // [ 1] High during vertical blanking interval
        .o_active_video     ( w_active_video    ));// [ 1] High during active video (not blanking)

endmodule : sms
`default_nettype wire
