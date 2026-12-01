//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_sms_top.sv
//  Module:      ml505_sms_top
//  Description:
//      The Sega Master System console (iadtm_ip/units/consoles/sms) on the ML505, as
//      its own image.
//
//      Clocks: a DCM makes 50 MHz from the 100 MHz oscillator, and a flip-flop
//      divides it by 2 for a 25 MHz BUFG that clocks the whole console: its VGA
//      counters and renderer (one clock per 640x480 pixel, 59.5 Hz) and its CPU clock
//      divider (CPU_DIV = 7: 3.571 MHz, the core's default rate). The VDP's frame
//      interrupt comes from that VGA frame, so the game runs locked to the picture
//      and does not tear.
//
//      Cartridge ROM: in the ZBT SRAM, one byte per word (up to 256 KB), through the
//      NES image's ml505_nes_prg_sram; the core is built with SMS_EXTERNAL_ROM and
//      puts out the mapped byte address. After configuration the console waits in
//      reset until the loader (scripts via JTAG USER1, signature 0x53) has written
//      and checked the ROM and set the run bit.
//
//      Video: the core's syncs and RGB come from the same counters in the same clock,
//      so DE is counted from the syncs and all are registered together into the
//      CH7301C (DVI; the DVI-to-VGA adapter gives analog VGA).
//
//      Controls (SMS_EXTERNAL_PAD): user buttons N, S, W, E = D-pad, C = button 1;
//      SW8 position 1 = button 1, 2 = button 2, 3 = Pause (NMI). The LEDs show
//      the pad (LED 0 Up ... LED 5 Button 2, LED 6 Pause, LED 7 running).
//      The CPU RESET button resets the console.
//
//  Date:        2026-11-28
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_sms_top
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz oscillator (AH15)
    input  wire           i_rst_n,              // CPU RESET button (active low)
    //------------------------------------------//---------------------------------------
    // Controls                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [4:0]    i_btn,                // User buttons: [0] C, [1] W, [2] S, [3] E, [4] N
    input  wire  [7:0]    i_sw,                 // SW8 positions 1-8 (on = 1)
    output wire  [7:0]    o_led,                // User LEDs
    //------------------------------------------//---------------------------------------
    // DVI (CH7301C)                            // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_dvi_reset_n,        // CH7301C reset (active low)
    output wire           o_dvi_clk_p,          // Pixel clock +
    output wire           o_dvi_clk_n,          // Pixel clock -
    output wire  [11:0]   o_dvi_data,           // 12-bit DDR pixel data
    output wire           o_dvi_hsync,          // HSync
    output wire           o_dvi_vsync,          // VSync
    output wire           o_dvi_de,             // Data enable
    input  wire           i_dvi_gpio1,          // CH7301C GPIO1 (unused)
    inout  wire           t_dvi_scl,            // Video I2C clock
    inout  wire           t_dvi_sda,            // Video I2C data
    //------------------------------------------//---------------------------------------
    // ZBT SRAM (the cartridge ROM)             // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [30:7]   o_sram_a,             // Address
    output wire           o_sram_cen,           // Chip enable (active low)
    output wire           o_sram_oen,           // Output enable (active low)
    output wire           o_sram_wen,           // Write enable (active low)
    output wire  [3:0]    o_sram_ben,           // Byte enables (active low)
    output wire           o_sram_adv_ldn,       // Advance/load (active low)
    inout  wire  [31:0]   t_sram_dq,            // Data
    output wire           o_sram_zbt_clk_out    // SRAM clock
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int H_ACTIVE     = 640;          // 640x480 at 59.5 Hz (the core's VGA timing)
    localparam int H_SYNC_START = 656;          // HSync falls at this pixel
    localparam int H_TOTAL      = 800;
    localparam int V_ACTIVE     = 480;
    localparam int V_SYNC_START = 490;          // VSync falls at this line
    localparam int V_TOTAL      = 525;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals: 50 MHz domain
    logic [1:0]    r_rst_sync;                  // Board reset and DCM lock, synchronized
    logic          r_pix_div;                   // 25 MHz clock, divided in a flip-flop
    // Registered signals: 25 MHz domain
    logic [1:0]    r_pix_rst_sync;              // Reset, synchronized to the 25 MHz clock
    logic [1:0]    r_btn_sync [5];              // Button synchronizers
    logic [1:0]    r_sw_sync  [3];              // DIP switch synchronizers (positions 1-3)
    logic          r_sms_rst_n;                 // The console's reset
    logic          r_hs_d;                      // HSync, one pixel earlier
    logic          r_vs_d;                      // VSync, one pixel earlier
    logic [9:0]    r_h;                         // Pixel within the line
    logic [9:0]    r_v;                         // Line within the frame
    logic [1:0]    r_init;                      // CH7301C init: 0 wait, 1 pulse, 2 done
    logic [17:0]   r_rgb;                       // Pixel: R, G, B (6 bits each), registered
    logic          r_hsync;                     // ... and its HSync, VSync and DE
    logic          r_vsync;
    logic          r_de;

    // Combinational signals
    logic          c_rst_n;                     // 50 MHz synchronous reset
    logic          c_pix_rst_n;                 // 25 MHz synchronous reset
    logic          c_de;                        // Active video
    logic          c_start_init;                // One-cycle CH7301C init request
    logic [5:0]    c_pad;                       // Up, Down, Left, Right, Button 1, Button 2
    logic          c_pause;                     // Pause

    // Wire / connectivity signals
    wire           w_dcm_clk0;                  // DCM 100 MHz output (feedback)
    wire           w_dcm_clkfb;                 // ... through its BUFG
    wire           w_dcm_clkdv;                 // DCM 50 MHz output
    wire           w_clk_50;                    // 50 MHz
    wire           w_dcm_locked;                // DCM locked
    wire           w_clk_pix;                   // 25 MHz console and pixel clock (BUFG)
    wire           w_hsync;                     // Core VGA output (syncs active low)
    wire           w_vsync;
    wire  [4:0]    w_r;                         // Core RGB (5/6/5; SMS colours are 2 bits
    wire  [5:0]    w_g;                         // per channel, repeated)
    wire  [4:0]    w_b;
    wire  [1:0]    w_leds;                      // Core board outputs (unused)
    wire  [3:0]    w_dig;
    wire  [7:0]    w_seg;
    wire           w_beep;                      // Core audio (not connected yet)
    wire           w_sd_mosi;
    wire           w_sd_cs_n;
    wire           w_sd_clk;
    wire           w_dvi_scl_oen;               // Video I2C drives (0 = pull low)
    wire           w_dvi_sda_oen;
    wire           w_init_done;                 // CH7301C configured
    wire           w_init_bus_err;              // CH7301C I2C error
    wire  [18:0]   w_ext_rom_adr;               // ROM byte address from the core
    wire  [7:0]    w_ext_rom_rdat;              // ROM byte from the SRAM
    wire           w_dbg_cmd;                   // JTAG register outputs
    wire  [7:0]    w_dbg_cfg;                   // [0] run: release the console
    wire           w_dbg_op;                    // 0xA7: a loader block
    wire  [1055:0] w_dbg_op_data;
    wire  [1023:0] w_readback;                  // Loader read-back block
    wire           w_loader_busy;               // Loader block running

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_rst_n       = r_rst_sync[1];
    assign c_pix_rst_n   = r_pix_rst_sync[1];
    assign c_de          = (r_h < H_ACTIVE) && (r_v < V_ACTIVE);
    assign c_start_init  = (r_init == 2'd1);
    assign c_pad         = {r_sw_sync[1][1],                         // Button 2
                            r_btn_sync[0][1] | r_sw_sync[0][1],      // Button 1
                            r_btn_sync[3][1], r_btn_sync[1][1],      // Right, Left
                            r_btn_sync[2][1], r_btn_sync[4][1]};     // Down, Up
    assign c_pause       = r_sw_sync[2][1];
    assign o_led         = {r_sms_rst_n, c_pause, c_pad};
    assign o_dvi_reset_n = c_rst_n;
    assign t_dvi_scl     = w_dvi_scl_oen ? 1'bz : 1'b0;
    assign t_dvi_sda     = w_dvi_sda_oen ? 1'bz : 1'b0;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // async reset: the reset synchronizer itself (CODING_STANDARDS.md §11): the
    // button and the DCM lock are not synchronous to w_clk_50.
    always_ff @(posedge w_clk_50 or negedge w_dcm_locked) begin : RESET_SYNC
        if (!w_dcm_locked) r_rst_sync <= 2'b00;
        else               r_rst_sync <= {r_rst_sync[0], i_rst_n};
    end : RESET_SYNC

    always_ff @(posedge w_clk_50) begin : PIXEL_DIVIDER
        if (!c_rst_n) r_pix_div <= 1'b0;
        else          r_pix_div <= ~r_pix_div;
    end : PIXEL_DIVIDER

    // async reset: the 25 MHz reset synchronizer (§11).
    always_ff @(posedge w_clk_pix or negedge c_rst_n) begin : PIXEL_RESET_SYNC
        if (!c_rst_n) r_pix_rst_sync <= 2'b00;
        else          r_pix_rst_sync <= {r_pix_rst_sync[0], 1'b1};
    end : PIXEL_RESET_SYNC

    // The console waits in reset for the loader's run bit (the JTAG register's cfg
    // is on this clock already).
    always_ff @(posedge w_clk_pix) begin : CONSOLE_RESET
        r_sms_rst_n <= c_pix_rst_n && w_dbg_cfg[0];
    end : CONSOLE_RESET

    // Synchronizers for the buttons and switches (no reset: §11's exception for
    // synchronizers; they settle within two clocks).
    always_ff @(posedge w_clk_pix) begin : INPUT_SYNC
        for (int k = 0; k < 5; k++) r_btn_sync[k] <= {r_btn_sync[k][0], i_btn[k]};
        for (int k = 0; k < 3; k++) r_sw_sync[k]  <= {r_sw_sync[k][0],  i_sw[k]};
    end : INPUT_SYNC

    // Pixel and line counts kept in step with the core's syncs. On the clock
    // where HSync falls the core is at pixel H_SYNC_START, so the count takes the
    // next pixel; VSync falls as a line starts (pixel 0), at line V_SYNC_START.
    always_ff @(posedge w_clk_pix) begin : VIDEO_TIMING
        if (!c_pix_rst_n) begin
            r_hs_d <= 1'b1;
            r_vs_d <= 1'b1;
            r_h    <= '0;
            r_v    <= '0;
        end
        else begin
            r_hs_d <= w_hsync;
            r_vs_d <= w_vsync;
            if (r_hs_d && !w_hsync)
                r_h <= 10'(H_SYNC_START + 1);
            else
                r_h <= (r_h == H_TOTAL - 1) ? '0 : r_h + 1'b1;
            if (r_vs_d && !w_vsync)
                r_v <= 10'(V_SYNC_START);
            else if (r_h == H_TOTAL - 1)
                r_v <= (r_v == V_TOTAL - 1) ? '0 : r_v + 1'b1;
        end
    end : VIDEO_TIMING

    // The core's RGB is combinational from its counters; register it with its syncs
    // and DE (all one pixel later) before ch7301c_video_if's ODDRs.
    always_ff @(posedge w_clk_pix) begin : PIXEL_REGISTER
        if (!c_pix_rst_n) begin
            r_rgb   <= '0;
            r_hsync <= 1'b1;
            r_vsync <= 1'b1;
            r_de    <= 1'b0;
        end
        else begin
            r_rgb   <= {w_r, w_r[4], w_g, w_b, w_b[4]};
            r_hsync <= w_hsync;
            r_vsync <= w_vsync;
            r_de    <= c_de;
        end
    end : PIXEL_REGISTER

    // Start the CH7301C's I2C set-up once, after reset.
    always_ff @(posedge w_clk_pix) begin : DVI_INIT
        if (!c_pix_rst_n)       r_init <= 2'd0;
        else if (r_init != 2'd2) r_init <= r_init + 1'b1;
    end : DVI_INIT

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    DCM_ADV
    #(  .CLKDV_DIVIDE        ( 2.0              ), // 100 MHz / 2 = 50 MHz
        .CLKIN_PERIOD        ( 10.0             )) // 100 MHz input period, ns
    u_dcm
    (   .CLKIN               ( i_clk_100        ), // [I][1] 100 MHz oscillator
        .CLKFB               ( w_dcm_clkfb      ), // [I][1] Feedback (CLK0 through BUFG)
        .RST                 ( ~i_rst_n         ), // [I][1] Raw button
        .CLK0                ( w_dcm_clk0       ), // [O][1] 100 MHz
        .CLKDV               ( w_dcm_clkdv      ), // [O][1] 50 MHz
        .LOCKED              ( w_dcm_locked     ), // [O][1] Locked
        .CLK90 (), .CLK180 (), .CLK270 (), .CLK2X (), .CLK2X180 (), .CLKFX (),
        .CLKFX180 (), .DO (), .DRDY (), .PSDONE (),
        .DADDR ( 7'b0 ), .DCLK ( 1'b0 ), .DEN ( 1'b0 ), .DI ( 16'b0 ), .DWE ( 1'b0 ),
        .PSCLK ( 1'b0 ), .PSEN ( 1'b0 ), .PSINCDEC ( 1'b0 ));

    BUFG u_clkfb_bufg  ( .I ( w_dcm_clk0  ), .O ( w_dcm_clkfb ) );
    BUFG u_clk50_bufg  ( .I ( w_dcm_clkdv ), .O ( w_clk_50    ) );
    BUFG u_clkpix_bufg ( .I ( r_pix_div   ), .O ( w_clk_pix   ) );

    sms #(.ROM_DEPTH(262144), .ROM_ADDR_BITS(18), .CPU_DIV(7)) u_sms
    (   .i_clk               ( w_clk_pix        ), // [I][1] 25 MHz
        .i_rst_n             ( r_sms_rst_n      ), // [I][1] Reset (synchronous to i_clk)
        .o_leds              ( w_leds           ), // [O][2] Unused
        .i_ckey              ( 2'b11            ), // [I][2] Unused (SMS_EXTERNAL_PAD)
        .o_dig               ( w_dig            ), // [O][4] Unused
        .o_seg               ( w_seg            ), // [O][8] Unused
        .o_beep              ( w_beep           ), // [O][1] Audio (unused)
        .o_vga_hsync         ( w_hsync          ), // [O][1] HSync (active low)
        .o_vga_vsync         ( w_vsync          ), // [O][1] VSync (active low)
        .o_vga_r             ( w_r              ), // [O][5]
        .o_vga_g             ( w_g              ), // [O][6]
        .o_vga_b             ( w_b              ), // [O][5]
        .o_sd_mosi           ( w_sd_mosi        ), // [O][1] Unused
        .o_sd_cs_n           ( w_sd_cs_n        ), // [O][1] Unused
        .i_sd_miso           ( 1'b1             ), // [I][1] Unused
        .o_sd_clk            ( w_sd_clk         ), // [O][1] Unused
        .o_ext_rom_adr       ( w_ext_rom_adr    ), // [O][19] ROM byte address
        .i_ext_rom_rdat      ( w_ext_rom_rdat   ), // [I][8] ROM byte
        .i_pad1_n            ( {2'b11, ~c_pad}  ), // [I][8] Port $DC (P2 Up/Down idle)
        .i_pause_n           ( ~c_pause         )); // [I][1] Pause (NMI)

    // Cartridge ROM loader and SRAM. USER1 register (1064 bits): Capture-DR returns
    // {read-back block, 24'b0, flags, 0x53}; 0xA6 sets cfg (bit 0 runs the console);
    // 0xA7 runs a 128-byte block (ml505_nes_prg_sram).
    ml505_jtag_debug #(.W(1064), .CHAIN(1), .CW(8), .OW(1056)) u_loader_jtag
    (   .i_clk               ( w_clk_pix        ), // [I][1]
        .i_rst_n             ( c_pix_rst_n      ), // [I][1]
        .i_status            ( {w_readback, 24'd0, 6'd0, w_dbg_cfg[0], w_loader_busy, 8'h53} ),
        .o_cmd               ( w_dbg_cmd        ), // [O][1]
        .o_cfg               ( w_dbg_cfg        ), // [O][8]
        .o_op                ( w_dbg_op         ), // [O][1]
        .o_op_data           ( w_dbg_op_data    )); // [O][1056]

    ml505_nes_prg_sram u_rom_sram
    (   .i_clk               ( w_clk_pix        ), // [I][1] 25 MHz
        .i_rst_n             ( c_pix_rst_n      ), // [I][1]
        .i_run               ( w_dbg_cfg[0]     ), // [I][1]
        .i_nes_adr           ( {1'b0, w_ext_rom_adr} ), // [I][20] (A18 and up wrap: 256 KB)
        .o_nes_rdat          ( w_ext_rom_rdat   ), // [O][8]
        .i_op                ( w_dbg_op         ), // [I][1]
        .i_op_data           ( w_dbg_op_data    ), // [I][1056]
        .o_readback          ( w_readback       ), // [O][1024]
        .o_busy              ( w_loader_busy    ), // [O][1]
        .o_sram_a            ( o_sram_a         ),
        .o_sram_cen          ( o_sram_cen       ),
        .o_sram_oen          ( o_sram_oen       ),
        .o_sram_wen          ( o_sram_wen       ),
        .o_sram_ben          ( o_sram_ben       ),
        .o_sram_adv_ldn      ( o_sram_adv_ldn   ),
        .t_sram_dq           ( t_sram_dq        ),
        .o_sram_zbt_clk_out  ( o_sram_zbt_clk_out ));

    ch7301c_video_if #(.TECHNOLOGY("VIRTEX5")) u_video_if
    (   .clk_pixel           ( w_clk_pix        ), // [I][1] 25 MHz
        .rst_n               ( c_pix_rst_n      ), // [I][1]
        .red_i               ( r_rgb[17:12]     ), // [I][6]
        .green_i             ( r_rgb[11:6]      ), // [I][6]
        .blue_i              ( r_rgb[5:0]       ), // [I][6]
        .hsync_i             ( r_hsync          ), // [I][1]
        .vsync_i             ( r_vsync          ), // [I][1]
        .de_i                ( r_de             ), // [I][1]
        .dvi_clk_p           ( o_dvi_clk_p      ), // [O][1]
        .dvi_clk_n           ( o_dvi_clk_n      ), // [O][1]
        .dvi_data            ( o_dvi_data       ), // [O][12]
        .dvi_hsync           ( o_dvi_hsync      ), // [O][1]
        .dvi_vsync           ( o_dvi_vsync      ), // [O][1]
        .dvi_de              ( o_dvi_de         )); // [O][1]

    ch7301c_init u_dvi_init
    (   .i_clk               ( w_clk_pix        ), // [I][1]
        .i_rst_n             ( c_pix_rst_n      ), // [I][1]
        .i_start             ( c_start_init     ), // [I][1]
        .o_done              ( w_init_done      ), // [O][1]
        .o_bus_err           ( w_init_bus_err   ), // [O][1]
        .o_scl_oen           ( w_dvi_scl_oen    ), // [O][1]
        .i_scl_in            ( t_dvi_scl        ), // [I][1]
        .o_sda_oen           ( w_dvi_sda_oen    ), // [O][1]
        .i_sda_in            ( t_dvi_sda        )); // [I][1]
endmodule : ml505_sms_top
`default_nettype wire
