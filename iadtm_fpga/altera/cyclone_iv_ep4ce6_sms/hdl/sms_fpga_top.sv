//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_fpga_top.sv
//  Module:      sms_fpga_top
//  Description:
//      Staged SMS-focused top-level wrapper for EP4CE6 bring-up. This wrapper
//      wires the repository Z80 core to sms_cpu_map and exports board-facing I/O
//      with standards-compliant i_/o_/t_ naming.
//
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
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_fpga_top
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // System clock (50 MHz)
    input  wire         i_rstn,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Board user I/O                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [3:0]   o_leds,                 // User LEDs (active-low)
    input  wire [3:0]   i_ckey,                 // User keys (active-low)
    output wire [3:0]   o_dig,                  // Seven-segment digit enables
    output wire [7:0]   o_seg,                  // Seven-segment segment outputs
    output wire         o_beep,                 // Buzzer output
    //------------------------------------------//---------------------------------------
    // VGA output                               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         o_vga_hsync,            // VGA horizontal sync
    output wire         o_vga_vsync,            // VGA vertical sync
    output wire [7:0]   o_vga_r,                // VGA red (8-bit)
    output wire [7:0]   o_vga_g,                // VGA green (8-bit)
    output wire [7:0]   o_vga_b                 // VGA blue (8-bit)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Clock divider for CPU clock (~3.58 MHz)  //---------------------------------------
    reg  [ 2:0] r_div_cnt    = 3'd0;            // 3-bit clock divider counter
    reg         r_cpu_clk    = 1'b0;            // CPU clock output
    reg  [ 1:0] r_rst_n_sync = 2'b00;           // Synchronized CPU reset (active-low)
    reg  [24:0] r_heartbeat  = 25'd0;           // Heartbeat counter for LED toggling
    // CPU Interface                            //---------------------------------------
    wire        w_cpu_rstn;                     // CPU reset (active-low)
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
    wire        w_cpu_busak_n;                  //  CPU bus acknowledge (active-low)
    // Joypad state                             //---------------------------------------
    wire [ 7:0] w_joypad1_state;                // SMS joypad 1 state (active-high)
    wire [ 7:0] w_joypad2_state;                // SMS joypad 2 state (active-high)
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
    // 

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_cpu_rstn = r_rst_n_sync[1];
    // CPU INT is active-low AND of all interrupt sources
    assign w_cpu_int_n = w_map_int_n & w_vdp_int_n & w_line_int_n;

    // Keys are active-low on this board; map to active-high SMS logical inputs.
    assign w_joypad1_state = {4'b1111, ~i_ckey[3], ~i_ckey[2], ~i_ckey[1], ~i_ckey[0]};
    assign w_joypad2_state = 8'hFF;

    // Board LEDs are active-low.
    assign o_leds[0] = ~r_heartbeat[24];
    assign o_leds[1] = ~w_cpu_mreq_n;
    assign o_leds[2] = ~w_cpu_iorq_n;
    assign o_leds[3] = ~w_cpu_halt_n;

    // Seven-segment display debug: lower nibble mirrors current address low nibble.
    assign o_dig = 4'hF;
    assign o_seg = {4'hF, ~w_cpu_adr[3:0]};

    assign o_beep = w_psg_audio;

    assign o_vga_r = w_pixel_r;
    assign o_vga_g = w_pixel_g;
    assign o_vga_b = w_pixel_b;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // 50 MHz / (2*7) ~= 3.571 MHz CPU clock.
    always_ff @(posedge i_clk, negedge i_rstn) begin : CLK_DIVIDER
        if (!i_rstn) begin
            r_div_cnt <= 3'd0;
            r_cpu_clk <= 1'b0;
        end
        else if (r_div_cnt == 3'd6) begin
            r_div_cnt <= 3'd0;
            r_cpu_clk <= ~r_cpu_clk;
        end
        else begin
            r_div_cnt <= r_div_cnt + 3'd1;
        end
    end : CLK_DIVIDER

    always_ff @(posedge r_cpu_clk, negedge i_rstn) begin : RST_SYNC
        if (!i_rstn) begin
            r_rst_n_sync <= 2'b00;
        end
        else begin
            r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
        end
    end : RST_SYNC

    always_ff @(posedge r_cpu_clk, negedge w_cpu_rstn) begin : HEARTBEAT_COUNTER
        if (!w_cpu_rstn) begin
            r_heartbeat <= 25'd0;
        end
        else begin
            r_heartbeat <= r_heartbeat + 25'd1;
        end
    end : HEARTBEAT_COUNTER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    z80
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                  ( 16                ), // Address bus width
        .D                  ( 8                 )) // Data bus width
    u_z80                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // GLobal Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( r_cpu_clk         ), // [ 1] CPU clock
        .i_rstn             ( w_cpu_rstn        ), // [ 1] CPU reset
        //-----------------------------------------//------------------------------------
        // CPU memory and I/O bus                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_wait_n           ( 1'b1              ), // [ 1] WAIT inactive
        .i_int_n            ( w_cpu_int_n       ), // [ 1] INT input
        .i_nmi_n            ( 1'b1              ), // [ 1] NMI inactive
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

    sms_cpu_map u_sms_cpu_map
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( r_cpu_clk         ), // [I][1]  CPU clock
        .i_rstn             ( w_cpu_rstn        ), // [I][1]  CPU reset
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
        .o_cpu_int_n        ( w_map_int_n       ));// [ 1] INT passthrough from VDP int_n

    sms_psg u_sms_psg
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( r_cpu_clk         ), // [I][1]  CPU clock (~3.58 MHz)
        .i_rstn             ( w_cpu_rstn        ), // [I][1]  CPU reset
        //-----------------------------------------//------------------------------------
        // CPU write interface                     // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_wr               ( w_psg_wr          ), // [ 1] Write strobe
        .i_data             ( w_psg_wdata       ), // [ 8] Write data
        //-----------------------------------------//------------------------------------
        // Audio output                            // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_audio            ( w_psg_audio       ));// [ 1] PWM audio output

    sms_vdp_regs u_sms_vdp_regs
    (   //-----------------------------------------//-----------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//-----------------------------------
        .i_clk              ( r_cpu_clk         ), // [1] CPU clock
        .i_rstn             ( w_cpu_rstn        ), // [1] CPU reset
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

    sms_vdp_render u_sms_vdp_render
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Board pixel clock
        .i_rstn             ( i_rstn            ), // [I][1]  Reset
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
        .i_reg1             ( w_vdp_reg1        ), // [ 8] VDP register 1
        .i_reg2             ( w_vdp_reg2        ), // [ 8] VDP register 2
        .i_reg5             ( w_vdp_reg5        ), // [ 8] VDP register 5
        .i_reg6             ( w_vdp_reg6        ), // [ 8] VDP register 6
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
        .i_rstn             ( i_rstn            ), // [ 1] Active-low reset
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

endmodule : sms_fpga_top
`default_nettype wire



// VDP Registers


//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |VScroll|HScroll| LEFT  |       |Sprite |       |       |       |
//           R0  |Inhibit|Inhibit| Col   |  IE1  |Shift  |   1   |   1   |   0   |
//               |Bit    |Bit    | Blank |       |Bit    |       |  (M1) |       |
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |Screen |       |       |       |       |Sprite |Sprite |
//           R1  |   1   |Enable |  IE   |   0   |   0   |   0   | Size  |Mag Bit|
//               |       |Bit    |       |  (M1) |  (M2) |       | 8/16  |       |
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |       |       |       | SCRN  | SCRN  | SCRN  |       |
//           R2  |   1   |   1   |   1   |   1   | BASE  | BASE  | BASE  |   1   | $FF(Screen Base at $3800)
//               |       |       |       |       |2      |1      |0      |       |
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |       |       |       |       |       |       |       |
//           R3  |   1   |   1   |   1   |   1   |   1   |   1   |   1   |   1   | $FF
//               |       |       |       |       |       |       |       |       |
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |       |       |       |       |       |       |       |
//           R4  |   1   |   1   |   1   |   1   |   1   |   1   |   1   |   1   | $FF
//               |       |       |       |       |       |       |       |       |
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |  SAT  |  SAT  |  SAT  |  SAT  |  SAT  |  SAT  |       | $FF (SAT at $3F00)
//           R5  |   1   |  BASE |  BASE |  BASE |  BASE |  BASE |  BASE |   1   | SAT=Sprite Attribute
//               |       |5      |4      |3      |2      |1      |0      |       |     Table
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |       |       |       |       |  CGEN |       |       | $FB (CG at $0000)
//           R6  |   1   |   1   |   1   |   1   |   1   |  BANK |   1   |   1   | CGEN=Character
//               |       |       |       |       |       |   0   |       |       |      Generataor
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |       |       |       |       |       |       |       |
//           R7  |   1   |   1   |   1   |   1   |BORDER |BORDER |BORSER |BORDER |   Border Color
//               |       |       |       |       |3      |2      |1      |0      |
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |       |       |       |       |       |       |       | $00 Horizontal
//           R8  |HSCROLL|HSCROLL|HSCROLL|HSCROLL|HSCROLL|HSCROLL|HSCROLL|HSCROLL|     Scroll
//               |7      |6      |5      |4      |3      |2      |1      |0      |     <-----
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |       |       |       |       |       |       |       | $00 Vertival
//           R9  |VSCROLL|VSCROLL|VSCROLL|VSCROLL|VSCROLL|VSCROLL|VSCROLL|VSCROLL|     Scroll
//               |7      |6      |5      |4      |3      |2      |1      |0      |              
//               +-------+-------+-------+-------+-------+-------+-------+-------+

//               +-------+-------+-------+-------+-------+-------+-------+-------+
//               |       |       |       |       |       |       |       |       | $FF Horizontal
//           R10 |  HLI  |  HLI  |  HLI  |  HLI  |  HLI  |  HLI  |  HLI  |  HLI  |     Line Interrupt
//               |7      |6      |5      |4      |3      |2      |1      |0      | ($C1-$FF=Disable)
//               +-------+-------+-------+-------+-------+-------+-------+-------+


//               +-------+-------+-------+-------+-------+-------+-------+-------+
// Read Port $BF | INTR  | NINE  |SPRITES|       |       |       |       |       |
// (VDP STATUS)  |SOURCE |SPRITES|COLLIDE|   X   |   X   |   X   |   X   |   X   |
//               | (VBL) | FLAG  | FLAG  |       |       |       |       |       |
//               +-------+-------+-------+-------+-------+-------+-------+-------+

// Write Port $BF                                +--+--+--+--+--+--+--+--+
// (VDP CONTROL)                     First Byte: |     Register Data     |
// To write VDP Register                         +--+--+--+--+--+--+--+--+
// r3:r2:r1:r0 = Reg. No.           Second Byte: |1 |0 |X |X |r3|r2|r1|r0|
//                                               +--+--+--+--+--+--+--+--+

// NOTE: First disable interrupts since VDP command register must be written to twice always.
//       (interrupts read the status register and VDP register accesses are sequence sensitive)



//                        APPENDIX B - INPUT/OUTPUT SYSTEM


//          +-------+-------+-------+-------+-------+-------+-------+-------+
//          |  ___  | ____  | ____  |  ___  | _____ |  ___  |       |       |
//     $3E  |  EXT  | CART  | CARD  |  RAM  | OSROM |  JOY  |   X   |   X   | MEMORY ENABLES
//          |       |       |       |       |       |       |       |       |
//          +-------+-------+-------+-------+-------+-------+-------+-------+

//          +-------+-------+-------+-------+-------+-------+-------+-------+
//          |P2 TRIG| P2 TH |P1 TRIG| P1 TH |P2 TRIG| P2 TH |P1 TRIG| P1 TH | DATA DIRECTION REGISTERS
//     $3F  |OUTPUT |OUTPUT |OUTPUT |OUTPUT | DATA  | DATA  | DATA  | DATA  | AND OUTPUT DATA LEVELS
//          |LEVEL  |LEVEL  |LEVEL  |LEVEL  |DIRECTN|DIRECTN|DIRECTN|DIRECTN| 1 = Input, 0 = Output
//          +-------+-------+-------+-------+-------+-------+-------+-------+


//          +-------+-------+-------+-------+-------+-------+-------+-------+
//          |       |       |       |       |       |       |       |       |
//     $7E  |  V7   |  V6   |  V5   |  V4   |  V3   |  V2   |  V1   |  V0   | --+
//          |       |       |       |       |       |       |       |       |   |
//          +-------+-------+-------+-------+-------+-------+-------+-------+   |
//                                                                              +--- Read: Gun Position
//          +-------+-------+-------+-------+-------+-------+-------+-------+   |
//          |       |       |       |       |       |       |       |       |   |
//     $7F  |  H7   |  H6   |  H5   |  H4   |  H3   |  H2   |  H1   |  H0   | --+
//          |       |       |       |       |       |       |       |       |
//          +-------+-------+-------+-------+-------+-------+-------+-------+

//          +-------+-------+-------+-------+-------+-------+-------+-------+
//          |       |       |       |       |       |       |       |       |  Write: Programmable
//     $7F  |   -   |   -   |   -   |   -   |   -   |   -   |   -   |   -   |         Sound Generator
//          |       |       |       |       |       |       |       |       |         (PSG) control.
//          +-------+-------+-------+-------+-------+-------+-------+-------+


//          +-------+-------+-------+-------+-------+-------+-------+-------+
//          |       |       |       |       |       |       |       |       |  Read:  VDP Data
//     $BE  |   -   |   -   |   -   |   -   |   -   |   -   |   -   |   -   |
//          |       |       |       |       |       |       |       |       |  Write: VDP Data
//          +-------+-------+-------+-------+-------+-------+-------+-------+

//          +-------+-------+-------+-------+-------+-------+-------+-------+
//          |       |       |       |       |       |       |       |       |
//     $BF  |   -   |   -   |   -   |   -   |   -   |   -   |   -   |   -   |  Write: VDP Command
//          |       |       |       |       |       |       |       |       |
//          +-------+-------+-------+-------+-------+-------+-------+-------+

//          +-------+-------+-------+-------+-------+-------+-------+-------+
//          |INTER- |SPRITE |SPRITE |       |       |       |       |       |
//     $BF  |RUPT   |OVER-  |COLLIS-|   X   |   X   |   X   |   X   |   X   |  Read:  VDP Status
//          |SOURCE |FLOW   |ION    |       |       |       |       |       |
//          +-------+-------+-------+-------+-------+-------+-------+-------+
//              |       |       |
//              |       |       |______ 1: Two sprites touched.        -+
//              |       |______________ 1: Too many sprites on a line.  |_____ Latched at HBlank time,
//              |______________________ 0: Line interrupt.              |      cleared by reading $BF.
//                                      1: Vertical interrupt.         -+


//          +-------+-------+-------+-------+-------+-------+-------+-------+
//          |       |       |       |       |       |       |       |       |
//     $DC  | P2 DN | P2 UP | P1 S2 | P1 S1 | P1 RT | P1 LF | P1 DN | P1 UP | -+
//          |       |       |       | (TRG) |       |       |       |       |  |
//          +-------+-------+-------+-------+-------+-------+-------+-------+  |
//                                                                             +--- Read: Joystick Ports
//          +-------+-------+-------+-------+-------+-------+-------+-------+  |
//          | P2 TH | P1 TH |       | _____ |       |       |       |       |  |
//     $DD  |(L.Gun |(L.Gun |   X   | RESET | P2 S2 | P2 S1 | P2 RT | P2 LF | -+
//          | Synch)| Synch)|       |       |       | (TRG) |       |       |
//          +-------+-------+-------+-------+-------+-------+-------+-------+



//    1:
//    2:
//    3:         CDATA   EQU     0C100H          ; Gun Status Work (1)
//    4:         HVCNT   EQU     CDATA+1         ; RAM Save Counter (1)
//    5:         HVDATA  EQU     HVCNT+1         ; V.H Counter Save Work (40H)
//    6:         GCHKCT  EQU     HVDATA+040H     ; (1)
//    7:         GCHKWK  EQU     GCHKCT+1        ; (10)
//    8:         SHOOTF  EQU     GCHKWK+10       ; Gun Shot Flag (1)
//    9:         HPOSI   EQU     SHOOTF+1        ; H.Position Data (1)
//   10:         VPOSI   EQU     HPOSI+1         ; V.Position Data (1)
//   11:         SWDATA  EQU     VPOSI+1         ; Switch Data (2)
//   12:
//   13:
//   14:
//   15:
//   16:
//   17: ;=======================================================;
//   18: ;                                                       ;
//   19: ;       ******   GUN SHOOT ADDRESS SEARCH   *****       ;
//   20: ;                                                       ;
//   21: ;=======================================================;
//   22:
//   23: GUNS::
//   24:         LD      HL,HVCNT
//   25:         LD      DE,HVDATA
//   26:         LD      C,32
//   27: GUNS1::
//   28:         LD      A,(CDATA)        ; Color Data Flag Work
//   29:         DEC     A
//   30:         RET     NZ
//   31: GUNSPP:
//   32:         IN      A,(0DDH)
//   33:         AND     040H             ; bit 6, a Player 1 Pulse
//   34:         JP      NZ,GUNSPP        ; wait for low
//   35:         LD      A,(HL)
//   36:         CP      C
//   37:         JR      NC,GUNSPP
//   38:         INC     (HL)             ; Counter Up
//   39:         IN      A,(07FH)         ; H.Counter Read
//   40:         LD      (DE),A           ; RAM Save
//   41:         INC     DE
//   42:         IN      A,(07EH)         ; V.Counter Read
//   43:         LD      (DE),A           ; RAM Save
//   44:         INC     DE
//   45: GUNS2:
//   46:         IN      A,(0DDH)
//   47:         AND     040H             ; bit 6
//   48:         JP      Z,GUNS2
//   49:         JP      GUNSPP
//   50:
//   51: ;=======================================================;
//   52: ;       *****   V & H DATA CHECK   *****                ;
//   53: ;=======================================================;
//   54: GUNCHK::
//   55:         LD      A,(SHOOTF)       ; Gun Shoot Flag
//   56:         OR      A
//   57:         RET     Z
//   58:         XOR     A
//   59:         LD      (SHOOTF),A
//   60: GUNCHKTI:
//   61:         LD      A,(HVCNT)        ; V & H Counter
//   62:         CP      5
//   63:         RET     C
//   64: ;
//   65:         DEC     A
//   66:         LD      B,A
//   67:         LD      HL,HVDATA+1
//   68:         LD      E,0H
//   69: GUNNCH:
//   70:         LD      A,(HL)           ; V.Counter
//   71:         INC     E
//   72:         LD      C,A
//   73:         INC     HL
//   74:         INC     HL
//   75:         XOR     A
//   76:         LD      A,(HL)
//   77:         SUB     C
//   78:         CP      3
//   79:         CALL    NC,GCWKL2
//   80:         DJNZ    GUNNCH
//   81:         CALL    GCHKL2
//   82: ;
//   83:         CALL    CHGN
//   84:         ;
//   85:         LD      A,(HL)            ; H-COUNTER READ
//   86:         CP      0A0H
//   87:         RET     NC
//   88:         AND     A,A               ; CARRY FLAG = CLEAR
//   89:         SUB     016H              ; A=A-14H
//   90: ;
//   91: ;SUB    016H-004H :Right ?? ?????
//   92: ;SUB    016H+004H :Left ?? ?????
//   93: ;
//   94:         SLA     A                 ; A=A*2
//   95:         LD      B,A
//   96:         REPT    5
//   97:         RRA
//   98:         ENDM
//   99:         AND     A,07H             ; CARRY FLAG = CLEAR
//  100:         ADD     B                 ; A=A+A/16
//  101:         LD      (HPOSI),A
//  102:         INC     HL
//  103:         LD      A,(HL)            ; V.Counter Read
//  104:         AND     A,A               ; CARRY FLAG = CLEAR
//  105: ;SUB    018H              ; A=A-18H
//  106:         SUB     001H
//  107:         LD      (VPOSI),A
//  108: ;       * Color Data Set *        ;
//  109:         XOR     A
//  110:         OUT     (0BFH),A
//  111:         LD      A,0C0H
//  112:         OUT     (0BFH),A
//  113:         LD      BC,020BEH
//  114:         LD      HL,COLORTBL       ; Color Data Table
//  115:         OTIR
//  116:         RET
//  117: COLORTBL:
//  118:         DEFB    000H,000H,000H,000H,000H,000H,000H,000H
//  119:         DEFB    000H,000H,000H,000H,000H,000H,000H,000H
//  120:         DEFB    000H,000H,000H,000H,000H,000H,000H,000H
//  121:         DEFB    000H,000H,000H,000H,000H,000H,000H,000H
//  122:
//  123:
//  124:
//  125: ;
//  126: ;
//  127: GCHKL2:
//  128:         PUSH    HL
//  129:         LD      HL,GCHKCT
//  130:         LD      A,(HL)
//  131:         CP      5
//  132:         JP      NC,GCHL1
//  133:         INC     (HL)
//  134:         LD      HL,GCHKWK
//  135:         PUSH    DE
//  136:         LD      D,0
//  137:         LD      E,A
//  138:         ADD     HL,DE
//  139:         POP     DE
//  140:         LD      (HL),E
//  141: GCHL1:
//  142:         POP     HL
//  143:         LD      E,0H
//  144:         RET
//  145: ;
//  146:
//  147: CHGGN:
//  148:         LD      A,(HL)
//  149:         JP      CHGN4
//  150: ;
//  151: CHGN:
//  152:         LD      HL,GCHKWK
//  153:         LD      C,0
//  154:         LD      A,(GCHKCT)
//  155:         CP      1
//  156:         JP      Z,CHGGN
//  157:         LD      B,A
//  158: CHGN1:
//  159:         LD      A,(HL)
//  160: CHGN2:
//  161:         INC     HL
//  162:         CP      (HL)
//  163:         JP      C,CHGN3
//  164:         DJNZ    CHGN2
//  165:         JP      CHGN4
//  166: CHGN3:
//  167:         INC     C
//  168:         DJNZ    CHGN1
//  169: CHGN4:
//  170:         RRCA
//  171:         AND     07FH
//  172:         LD      B,C
//  173:         LD      C,A
//  174:         LD      A,B
//  175:         OR      A
//  176:         JP      Z,CHGN6
//  177:         LD      HL,GCHKWK
//  178:         XOR     A
//  179: CHGN5:
//  180:         ADD     A,(HL)
//  181:         DJNZ    CHGN5
//  182:         ADD     A,C
//  183: CHGN7:
//  184:         ADD     A,A
//  185:         LD      C,A
//  186:         LD      B,0
//  187:         LD      HL,HVDATA
//  188:         ADD     HL,BC
//  189:         RET
//  190: CHGN6:
//  191:         LD      A,C
//  192:         JP      CHGN7
//  193:
//  194:
//  195:
//  196:
//  197: ;=======================================================;
//  198: ;                                                       ;
//  199: ;                *****   GUN CHECK   *****              ;
//  200: ;                                                       ;
//  201: ;=======================================================;
//  202: GUNINT::
//  203:         LD      HL,CDATA           ; Flash States Work
//  204:         LD      A,(HL)
//  205:         LD      (HL),2             ;
//  206:         DEC     A                  ; CP 1
//  207:         RET     Z                  ;(CDATA) = 1 ---> (CDATA) = 2 , RET
//  208:         LD      (HL),0             ;
//  209:         DEC     A                  ; CP 2
//  210:         RET     Z                  ;(CDATA) = 2 ---> (CDATA) = 0 , RET
//  211:         ;
//  212:         CALL    SWSET
//  213:         AND     010H               ; bit 4
//  214:         RET     Z                  ;(CDATA) = 0 , TRI. = OFF ---> RET
//  215:         ;
//  216:         XOR     A
//  217:         LD      (HVCNT),A
//  218:         LD      A,1                ; A.res = 1
//  219:         LD      (CDATA),A          ;(CDATA) = 0 , TRI. = ON ---> (CDATA) = 1 , RET
//  220:         LD      (SHOOTF),A         ; Gun Shoot Flag Set
//  221: ;       * Screen Flash *
//  222:         XOR     A
//  223:         OUT     (0BFH),A
//  224:         LD      A,0C0H
//  225:         OUT     (0BFH),A
//  226:         LD      A,03FH
//  227:         OUT     (0BEH),A
//  228: ;       * RAM Clear *
//  229:         LD      HL,HVCNT
//  230:         LD      DE,HVCNT+1
//  231:         LD      BC,001H+040H+001H+10
//  232:         LD      (HL),0
//  233:         LDIR
//  234:         RET
//  235:
//  236:
//  237:
//  238:
//  239: ;=======================================================;
//  240: ;                                                       ;
//  241: ;                                                       ;
//  242: ;                                                       ;
//  243: ;=======================================================;
//  244: ;                                                       ;
//  245: ;               1.0.1.0       now                       ;
//  246: ;               ------- CPL                             ;
//  247: ;               0.1.0.1       now                       ;
//  248: ;               1.1.0.0       old                       ;
//  249: ;               ------- AND                             ;
//  250: ;               0.1.0.0                                 ;
//  251: ;               ------- CPL                             ;
//  252: ;               1.0.1.1                                 ;
//  253: ;=======================================================;
//  254: SWSET:
//  255:         IN      A,(0DCH)           ;
//  256:         AND     010H               ; bit 4
//  257:         LD      HL,SWDATA          ; Switch data save area
//  258:         CPL
//  259:         LD      C,A                ; Data save
//  260:         XOR     (HL)
//  261:         LD      (HL),C             ; New SW.data save
//  262:         INC     HL
//  263:         AND     C                  ; ACC : '0' --> '1' change but data
//  264:         LD      (HL),A             ; Data save
//  265:         RET
//  266:
//  267:
//  268:
//  269:
//  270:
//  271:
//  272: ;=======================================================;
//  273: ;       *** Interrupt Jump Check ***                    ;
//  274: ;=======================================================;
//  275: :ORG    038H
//  276:         PUSH    AF
//  277:         LD      A,(CDATA)          ; Gun Set ?
//  278:         DEC     A
//  279:         JR      NZ,INSS
//  280:         EX      (SP),HL            ; Stack Pointer Change
//  281:         POP     HL                 ;
//  282:         LD      HL,GUNS1           ;
//  283:         EX      (SP),HL            ;
//  284:         PUSH    AF
//  285: INSS:
//  286:         POP     AF
//  287:         JP      INT38


 
//    1:
//    2:           ;~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~;
//    3:           ;       TRACK BALL SWITCH READ                                          ;
//    4:           ;               RET     P1_TRX ~ PLAYER 1 CONDITION (-7FH ~ 7FH)        ;
//    5:           ;                       P1_TRY ~ PLAYER 1 CONDITION (-7FH ~ 7FH)        ;
//    6:           ;                       P2_TRX ~ PLAYER 2 CONDITION (-7FH ~ 7FH)        ;
//    7:           ;                       P2_TRY ~ PLAYER 2 CONDITION (-7FH ~ 7FH)        ;
//    8:           ;~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~;
//    9:   01D0'               T_BALL::
//   10:   01D0'               TRACK_X1:
//   11:   01D0'   3E 0D               LD      A,00001101B
//   12:   01D2'   D3 3F               OUT     (PSWC),A
//   13:   01D4'   06 19               LD      B,25
//   14:   01D6'   10 FE               DJNZ    $
//   15:   01D8'   DB DC               IN      A,(P1_SWPT)
//   16:
//   17:           MACRO-80 3.43       27-JUL-81       PAGE    1-13
//   18:
//   19:   01DA'   E6 0F               AND     0FH
//   20:                               REPT    4
//   21:                               RRCA
//   22:                               ENDM
//   23:   01DC'   0F          *       RRCA
//   24:   01DD'   0F          *       RRCA
//   25:   01DE'   0F          *       RRCA
//   26:   01DF'   0F          *       RRCA
//   27:   01E0'   57                  LD      D,A
//   28:   01E1'   3E 2D               LD      A,00101101B
//   29:   01E3'   D3 3F               OUT     (PSWC),A
//   30:   01E5'   06 0D               LD      B,13
//   31:   01E7'   10 FE               DJNZ    $
//   32:   01E9'   DB DC               IN      A,(P1_SWPT)
//   33:   01EB'   E6 0F               AND     0FH
//   34:   01ED'   B2                  OR      D
//   35:   01EE'   ED 44               NEG
//   36:   01F0'   32 C018             LD      (P1_TRX),A
//   37:   01F3'               TRACK_Y1:
//   38:   01F3'   3E 0D               LD      A,00001101B
//   39:   01F5'   D3 3F               OUT     (PSWC),A
//   40:   01F7'   06 0D               LD      B,13
//   41:   01F9'   10 FE               DJNZ    $
//   42:   01FB'   DB DC               IN      A,(P1_SWPT)
//   43:   01FD'   E6 0F               AND     0FH
//   44:                               REPT    4
//   45:                               RRCA
//   46:                               ENDM
//   47:   01FF'   0F          *       RRCA
//   48:   0200'   0F          *       RRCA
//   49:   0201'   0F          *       RRCA
//   50:   0202'   0F          *       RRCA
//   51:   0203'   57                  LD      D,A
//   52:   0204'   3E 2D               LD      A,00101101B
//   53:   0206'   D3 3F               OUT     (PSWC),A
//   54:   0208'   06 0D               LD      B,13
//   55:   020A'   10 FE               DJNZ    $
//   56:   020C'   DB DC               IN      A,(P1_SWPT)
//   57:   020E'   E6 0F               AND     0FH
//   58:   0210'   B2                  OR      D
//   59:   0211'   ED 44               NEG
//   60:   0213'   32 C019             LD      (P1_TRY),A
//   61:   0216'               TRACK_X2:
//   62:   0216'   3E 07               LD      A,00000111B
//   63:   0218'   D3 3F               OUT     (PSWC),A
//   64:   021A'   06 19               LD      B,25
//   65:   021C'   10 FE               DJNZ    $
//   66:   021E'   DB DC               IN      A,(P1_SWPT)
//   67:   0220'   E6 C0               AND     11000000B
//   68:   0222'   0F                  RRCA
//   69:   0223'   0F                  RRCA
//   70:   0224'   5F                  LD      E,A
//   71:   0225'   DB DD               IN      A,(P2_SWPT)
//   72:   0227'   E6 03               AND     11B
//   73:   0229'   0F                  RRCA
//   74:   022A'   0F                  RRCA
//   75:
//   76:           MACRO-80 3.43       27-JUL-81       PAGE    1-14
//   77:
//   78:   022B'   83                  OR      E
//   79:   022C'   57                  LD      D,A
//   80:   022D'   3E 87               LD      A,10000111B
//   81:   022F'   D3 3F               OUT     (PSWC),A
//   82:   0231'   06 0D               LD      B,13
//   83:   0233'   10 FE               DJNZ    $
//   84:   0235'   DB DC               IN      A,(P1_SWPT)
//   85:   0237'   E6 C0               AND     11000000B
//   86:   0239'   5F                  LD      E,A
//   87:   023A'   DB DD               IN      A,(P2_SWPT)
//   88:   023C'   E6 03               AND     11B
//   89:   023E'   B3                  OR      E
//   90:   023F'   07                  RLCA
//   91:   0240'   07                  RLCA
//   92:   0241'   B2                  OR      D
//   93:   0242'   ED 44               NEG
//   94:   0244'   32 C01A             LD      (P2_TRX),A
//   95:   0247'               TRACK_Y2:
//   96:   0247'   3E 07               LD      A,00000111B
//   97:   0249'   D3 3F               OUT     (PSWC),A
//   98:   024B'   06 19               LD      B,25
//   99:   024D'   10 FE               DJNZ    $
//  100:   024F'   DB DC               IN      A,(P1_SWPT)
//  101:   0251'   E6 C0               AND     11000000B
//  102:   0253'   0F                  RRCA
//  103:   0254'   0F                  RRCA
//  104:   0255'   5F                  LD      E,A
//  105:   0256'   DB DD               IN      A,(P2_SWPT)
//  106:   0258'   E6 03               AND     11B
//  107:   025A'   0F                  RRCA
//  108:   025B'   0F                  RRCA
//  109:   025C'   B3                  OR      E
//  110:   025D'   57                  LD      D,A
//  111:   025E'   3E 87               LD      A,10000111B
//  112:   0260'   D3 3F               OUT     (PSWC),A
//  113:   0262'   06 0D               LD      B,13
//  114:   0264'   10 FE               DJNZ    $
//  115:   0266'   DB DC               IN      A,(P1_SWPT)
//  116:   0268'   E6 C0               AND     11000000B
//  117:   026A'   5E                  LD      E,A
//  118:   026B'   DB DD               IN      A,(P2_SWPT)
//  119:   026D'   E6 03               AND     11B
//  120:   026F'   B3                  OR      E
//  121:   0270'   07                  RLCA
//  122:   0271'   07                  RLCA
//  123:   0272'   B2                  OR      D
//  124:   0273'   ED 44               NEG
//  125:   0275'   32 C01B             LD      (P2_TRY),A
//  126:   0278'   C9                  RET
//  127:



// (1)    Z80 - Memory Map

//        +---------------+  $FFFF
//        |               |
//        |    Frame 3    |
//        |               |
//        +---------------+  $C000
//        |               |
//        |    Frame 2    |       ------ $FFFF
//        |               |
//        +---------------+  $8000
//        |               |
//        |    Frame 1    |       ------ $FFFE
//        |               |
//        +---------------+  $4000
//        |               |
//        |    Frame 0    |       ------ $FFFD
//        |               |
//        +---------------+  $0000


// (2)   Memory Control Registers


//       *  $FFFF - Frame 2 Control Register

//           msb                         lsb
//          +---+---+---+---+---+---+---+---+
//          | 0 | 0 | 0 |   |   |   |   |   |
//          +---+---+---+---+---+---+---+---+
//                      |___________________|
//                                |
//                   ROM Page Number for Frame 2   


//       *  $FFFE - Frame 1 Control Register

//           msb                         lsb
//          +---+---+---+---+---+---+---+---+
//          | 0 | 0 | 0 |   |   |   |   |   |
//          +---+---+---+---+---+---+---+---+
//                      |___________________|
//                                |
//                   ROM Page Number for Frame 1   


//       *  $FFFD - Frame 0 Control Register

//           msb                         lsb
//          +---+---+---+---+---+---+---+---+
//          | 0 | 0 | 0 |   |   |   |   |   |
//          +---+---+---+---+---+---+---+---+
//                      |___________________|
//                                |
//                   ROM Page Number for Frame 0   


//       *  $FFFC - Frame 2 RAM Control Register

//       msb  7           4   3   2   1   0  lsb
//          +---+---+---+---+---+---+---+---+
//          |   | 0 | 0 |   |   |   |   |   |
//          +---+---+---+---+---+---+---+---+
//            |           |   |   | \___ ___/
//            |           |   |   |     +---- Bank Number Shift
//            |           |   |   +---------- Ext RAM Bank Number
//            |           |   +-------------- ROM/RAM SW. 0=ROM, 1=RAM
//            |           +------------------ RAM Write Protect Sw.?
//            +------------------------------ Dev Brd Write Protect Sw.?


// NOTE:  When power is applied, the following data is set
//        by the system ROM program:

//            $FFFF = 2
//            $FFFE = 1
//            $FFFD = 0
//            $FFFC = 0

//        Bit 7 of $FFFC is write protect bit for ROM Board
//        (Just for development board only)
           
//            0 = R/W
//            1 = Read Only


// * (4M Bit ROM)

//  $80000 ----+-----+--+-----+--+-----+--+-----+
//             | $1F |  | $17 |  | $0F |  | $07 |  <-- Bank Number
//             +-----+  +-----+  +-----+  +-----+
//             |  .  |  |  .  |  |  .  |  |  .  |
//             |  .  |  |  .  |  |  .  |  |  .  |  The address which is
//             |  .  |  |  .  |  |  .  |  |  .  |  set by Bank Shift 00
//             +-----+  +-----+  +-----+  +-----+  and Bank Number 09 can
//             | $19 |  | $11 |  | $09 |  | $01 |  also be accessed by
//             +-----+  +-----+  +-----+  +-----+  Bank Shift 01 and
//             | $18 |  | $10 |  | $08 |  | $00 |  Bank Number 1.
//  $60000 ----+-----+--+-----+--+-----+--+-----+
//             | $17 |  | $0F |  | $07 |  | $1F |
//             +-----+  +-----+  +-----+  +-----+
//             |  .  |  |  .  |  |  .  |  |  .  |
//             |  .  |  |  .  |  |  .  |  |  .  |
//             |  .  |  |  .  |  |  .  |  |  .  |
//             +-----+  +-----+  +-----+  +-----+
//             | $11 |  | $09 |  | $01 |  | $19 |
//             +-----+  +-----+  +-----+  +-----+
//             | $10 |  | $08 |  | $00 |  | $18 |
//  $40000 ----+-----+--+-----+--+-----+--+-----+
//             | $0F |  | $07 |  | $1F |  | $17 |
//             +-----+  +-----+  +-----+  +-----+
//             |  .  |  |  .  |  |  .  |  |  .  |
//             |  .  |  |  .  |  |  .  |  |  .  |
//             |  .  |  |  .  |  |  .  |  |  .  |
//             +-----+  +-----+  +-----+  +-----+
//             | $09 |  | $01 |  | $19 |  | $11 |
//             +-----+  +-----+  +-----+  +-----+
//             | $08 |  | $00 |  | $18 |  | $10 |
//  $20000 ----+-----+--+-----+--+-----+--+-----+
//             | $07 |  | $1F |  | $17 |  | $0F |
//             +-----+  +-----+  +-----+  +-----+
//             |  .  |  |  .  |  |  .  |  |  .  |
//             |  .  |  |  .  |  |  .  |  |  .  |
//             |  .  |  |  .  |  |  .  |  |  .  |
//             +-----+  +-----+  +-----+  +-----+
//             | $01 |  | $19 |  | $11 |  | $09 |
//             +-----+  +-----+  +-----+  +-----+
//             | $00 |  | $18 |  | $10 |  | $08 |
//  $00000 ----+-----+--+-----+--+-----+--+-----+

//                00	01       10       11    <-- Bits 0 & 1 of $FFFC 
//                                                     (Bank Number Shift)


// * Z80 Address $0000 - $03FF

//   The lower 1K (1024 bytes) of the Z80 address range is always mapped to
//   the lower 1K (1024 bytes) of ROM to ensure that the reset and interrupt 
//   vectors are always available. 

//   For example, if Bank #8 (ROM Address $20000 - $24000) were assigned to 
//   Frame 0 (Z80 Address $0000 - $4000) then ROM Address $20000 - $203FF
//   cannot be accessed as Z80 Address $0000 - $03FF remains mapped to ROM
//   Address $00000 - $003FF.

