//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_nes_top.sv
//  Module:      ml505_nes_top
//  Description:
//      The NES console (iadtm_ip/units/consoles/nes) on the ML505, as its own
//      bitstream. Its 640x480 VGA output goes to the DVI connector through the
//      Chrontel CH7301C (the supplied DVI-to-VGA adapter gives analog VGA too).
//
//      Clocks: a DCM divides the 100 MHz oscillator by 2 for the core's 50 MHz
//      input. The core makes its own 25 MHz system clock (PPU timing and VGA) by
//      toggling a flip-flop on that clock, reset with it; r_pix_div below is the
//      same flip-flop with the same reset, so the pixel clock driving the CH7301C
//      is in phase with the core's video (XST may merge the two).
//
//      Video: with NES_FRAME_BUFFER (the Makefile's default) the core renders each NES
//      frame into one of two frame buffers and ml505_nes_frame_buffer scans the other
//      out at 640x480 60 Hz, so the picture does not tear. Without it,
//      ch7301c_video_if takes the core's HSync, VSync and RGB (top 6 bits of each
//      8-bit channel) directly, registered together one pixel later. The core has no data-enable output, so DE comes from a
//      pixel and line count kept in step with its syncs: HSync falls at pixel 656
//      and VSync at line 490 (640x480 at 60 Hz, 800 x 525 in all).
//
//      Controller (player 1; player 2 is idle): the user buttons are the D-pad
//      (N up, S down, W left, E right) and C is Start; DIP switch SW8 positions 1,
//      2 and 3 are A, B and Select (on = pressed). The eight user LEDs show the
//      pad's buttons in NES order (A, B, Select, Start, Up, Down, Left, Right).
//      The CPU RESET button resets the console.
//
//  Date:        2026-11-28
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_nes_top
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
    inout  wire           t_dvi_sda             // Video I2C data
`ifdef NES_EXTERNAL_PRG
    //------------------------------------------//---------------------------------------
    // ZBT SRAM (the PRG ROM; NES_EXTERNAL_PRG) // Descriptions
    //------------------------------------------//---------------------------------------
    ,output wire [30:7]   o_sram_a,             // Address
    output wire           o_sram_cen,           // Chip enable (active low)
    output wire           o_sram_oen,           // Output enable (active low)
    output wire           o_sram_wen,           // Write enable (active low)
    output wire  [3:0]    o_sram_ben,           // Byte enables (active low)
    output wire           o_sram_adv_ldn,       // Advance/load (active low)
    inout  wire  [31:0]   t_sram_dq,            // Data
    output wire           o_sram_zbt_clk_out    // SRAM clock
`endif
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int H_ACTIVE     = 640;          // 640x480 at 60 Hz (the core's VGA timing)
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
    logic          r_pix_div;                   // 25 MHz pixel clock (the core's divider)
    logic [1:0]    r_btn_sync [5];              // Button synchronizers
    logic [1:0]    r_sw_sync  [3];              // DIP switch synchronizers (positions 1-3)
    // Registered signals: pixel domain
    logic [1:0]    r_pix_rst_sync;              // Reset, synchronized to the pixel clock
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
    logic          c_pix_rst_n;                 // Pixel-domain synchronous reset
    logic          c_de;                        // Active video
    logic          c_start_init;                // One-cycle CH7301C init request
    logic [7:0]    c_pad;                       // Player 1: A, B, Select, Start, Up, Down, Left, Right

    // Wire / connectivity signals
    wire           w_dcm_clk0;                  // DCM 100 MHz output (feedback)
    wire           w_dcm_clkfb;                 // ... through its BUFG
    wire           w_dcm_clkdv;                 // DCM 50 MHz output
    wire           w_clk_50;                    // 50 MHz console clock
    wire           w_dcm_locked;                // DCM locked
    wire           w_clk_pix;                   // 25 MHz pixel clock (BUFG)
    wire           w_hsync;                     // Core VGA output (syncs active low)
    wire           w_vsync;
    wire  [7:0]    w_r;
    wire  [7:0]    w_g;
    wire  [7:0]    w_b;
`ifdef NES_FRAME_BUFFER
    wire           w_fb_we;                     // Core frame-buffer pixels
    wire  [7:0]    w_fb_x;
    wire  [7:0]    w_fb_y;
    wire  [5:0]    w_fb_idx;
    wire  [17:0]   w_scan_rgb;                  // Frame-buffer scanout
    wire           w_scan_hsync;
    wire           w_scan_vsync;
    wire           w_scan_de;
`endif
    wire           w_beep;                      // Core audio (not connected yet)
    wire           w_dvi_scl_oen;               // Video I2C drives (0 = pull low)
    wire           w_dvi_sda_oen;
    wire           w_init_done;                 // CH7301C configured
    wire           w_init_bus_err;              // CH7301C I2C error
    logic          r_nes_rst_n;                 // The console's reset (50 MHz domain)
`ifdef NES_EXTERNAL_PRG
    logic [1:0]    r_run_sync;                  // Loader's run bit, synchronized to 50 MHz
    wire  [19:0]   w_ext_prg_adr;               // PRG byte address from the core
    wire  [7:0]    w_ext_prg_rdat;              // PRG byte from the SRAM
    wire           w_dbg_cmd;                   // JTAG register outputs
    wire  [7:0]    w_dbg_cfg;                   // [0] run: release the console
    wire           w_dbg_op;                    // 0xA7: a loader block
    wire  [1055:0] w_dbg_op_data;
    wire  [1023:0] w_readback;                  // Loader read-back block
    wire           w_loader_busy;               // Loader block running
`endif

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_rst_n       = r_rst_sync[1];
    assign c_pix_rst_n   = r_pix_rst_sync[1];
    assign c_de          = (r_h < H_ACTIVE) && (r_v < V_ACTIVE);
    assign c_start_init  = (r_init == 2'd1);
    assign c_pad         = {r_btn_sync[3][1], r_btn_sync[1][1], r_btn_sync[2][1],
                            r_btn_sync[4][1], r_btn_sync[0][1], r_sw_sync[2][1],
                            r_sw_sync[1][1],  r_sw_sync[0][1]};
    assign o_led         = c_pad;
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

    // The pixel clock: the same divider as the core's r_sys_clk_div (reset low,
    // then toggling), so the two stay in phase.
    always_ff @(posedge w_clk_50) begin : PIXEL_DIVIDER
        if (!c_rst_n) r_pix_div <= 1'b0;
        else          r_pix_div <= ~r_pix_div;
    end : PIXEL_DIVIDER

    // The console's reset. With the PRG ROM in the SRAM the console waits for the
    // loader's run bit. The core's divide-by-2 is held at 0 in reset while
    // r_pix_div keeps toggling, so the reset is released only on an edge where
    // r_pix_div is 1: both are then 0 after that edge and toggle together.
    always_ff @(posedge w_clk_50) begin : CONSOLE_RESET
`ifdef NES_EXTERNAL_PRG
        r_run_sync <= {r_run_sync[0], w_dbg_cfg[0]};
        if (!c_rst_n || !r_run_sync[1])
            r_nes_rst_n <= 1'b0;
        else if (r_pix_div)
            r_nes_rst_n <= 1'b1;
`else
        if (!c_rst_n)
            r_nes_rst_n <= 1'b0;
        else if (r_pix_div)
            r_nes_rst_n <= 1'b1;
`endif
    end : CONSOLE_RESET

    // Synchronizers for the buttons and switches (no reset: §11's exception for
    // synchronizers; they settle within two clocks).
    always_ff @(posedge w_clk_50) begin : INPUT_SYNC
        for (int k = 0; k < 5; k++) r_btn_sync[k] <= {r_btn_sync[k][0], i_btn[k]};
        for (int k = 0; k < 3; k++) r_sw_sync[k]  <= {r_sw_sync[k][0],  i_sw[k]};
    end : INPUT_SYNC

    // async reset: the pixel-domain reset synchronizer (§11).
    always_ff @(posedge w_clk_pix or negedge c_rst_n) begin : PIXEL_RESET_SYNC
        if (!c_rst_n) r_pix_rst_sync <= 2'b00;
        else          r_pix_rst_sync <= {r_pix_rst_sync[0], 1'b1};
    end : PIXEL_RESET_SYNC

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

    // The core's RGB is combinational from its pixel counters (about 23 ns of logic),
    // and ch7301c_video_if sends it straight to ODDRs, whose second half is taken on
    // the falling edge; registering the pixel with its syncs and DE gives that logic a
    // whole pixel and keeps all four aligned (one pixel later).
    always_ff @(posedge w_clk_pix) begin : PIXEL_REGISTER
        if (!c_pix_rst_n) begin
            r_rgb   <= '0;
            r_hsync <= 1'b1;
            r_vsync <= 1'b1;
            r_de    <= 1'b0;
        end
        else begin
            r_rgb   <= {w_r[7:2], w_g[7:2], w_b[7:2]};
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

    nes u_nes
    (   .i_clk               ( w_clk_50         ), // [I][1] 50 MHz
        .i_rst_n             ( r_nes_rst_n      ), // [I][1] Synchronous reset
        .i_btn1_a_n          ( ~c_pad[0]        ), // [I][1] Player 1 (active low)
        .i_btn1_b_n          ( ~c_pad[1]        ),
        .i_btn1_sel_n        ( ~c_pad[2]        ),
        .i_btn1_start_n      ( ~c_pad[3]        ),
        .i_btn1_up_n         ( ~c_pad[4]        ),
        .i_btn1_down_n       ( ~c_pad[5]        ),
        .i_btn1_left_n       ( ~c_pad[6]        ),
        .i_btn1_right_n      ( ~c_pad[7]        ),
        .i_btn2_a_n          ( 1'b1             ), // [I][1] Player 2: idle
        .i_btn2_b_n          ( 1'b1             ),
        .i_btn2_sel_n        ( 1'b1             ),
        .i_btn2_start_n      ( 1'b1             ),
        .i_btn2_up_n         ( 1'b1             ),
        .i_btn2_down_n       ( 1'b1             ),
        .i_btn2_left_n       ( 1'b1             ),
        .i_btn2_right_n      ( 1'b1             ),
        .o_beep              ( w_beep           ), // [O][1] Audio (unused)
        .o_vga_hsync         ( w_hsync          ), // [O][1] HSync (active low)
        .o_vga_vsync         ( w_vsync          ), // [O][1] VSync (active low)
        .o_vga_r             ( w_r              ), // [O][8]
        .o_vga_g             ( w_g              ), // [O][8]
        .o_vga_b             ( w_b              )  // [O][8]
`ifdef NES_EXTERNAL_PRG
        ,.o_ext_prg_adr      ( w_ext_prg_adr    ), // [O][20] PRG byte address
        .i_ext_prg_rdat      ( w_ext_prg_rdat   )  // [I][8] PRG byte
`endif
`ifdef NES_FRAME_BUFFER
        ,.o_fb_we            ( w_fb_we          ), // [O][1] Frame-buffer pixel
        .o_fb_x              ( w_fb_x           ), // [O][8]
        .o_fb_y              ( w_fb_y           ), // [O][8]
        .o_fb_idx            ( w_fb_idx         )  // [O][6]
`endif
        );

`ifdef NES_FRAME_BUFFER
    // Two frame buffers and a standard 640x480 scanout (no tearing; the core's raster
    // is locked to the NES frame and is not a monitor timing).
    ml505_nes_frame_buffer u_frame_buffer
    (   .i_clk               ( w_clk_pix        ), // [I][1] 25 MHz
        .i_rst_n             ( c_pix_rst_n      ), // [I][1]
        .i_we                ( w_fb_we          ), // [I][1]
        .i_x                 ( w_fb_x           ), // [I][8]
        .i_y                 ( w_fb_y           ), // [I][8]
        .i_idx               ( w_fb_idx         ), // [I][6]
        .o_rgb               ( w_scan_rgb       ), // [O][18]
        .o_hsync             ( w_scan_hsync     ), // [O][1]
        .o_vsync             ( w_scan_vsync     ), // [O][1]
        .o_de                ( w_scan_de        )); // [O][1]
`endif

`ifdef NES_EXTERNAL_PRG
    // PRG ROM loader and SRAM. USER1 register (1064 bits): Capture-DR returns
    // {read-back block, 24'b0, flags, 0x4E}; 0xA6 sets cfg (bit 0 runs the console);
    // 0xA7 runs a 128-byte block (ml505_nes_prg_sram).
    ml505_jtag_debug #(.W(1064), .CHAIN(1), .CW(8), .OW(1056)) u_loader_jtag
    (   .i_clk               ( w_clk_pix        ), // [I][1]
        .i_rst_n             ( c_pix_rst_n      ), // [I][1]
        .i_status            ( {w_readback, 24'd0, 6'd0, w_dbg_cfg[0], w_loader_busy, 8'h4E} ),
        .o_cmd               ( w_dbg_cmd        ), // [O][1]
        .o_cfg               ( w_dbg_cfg        ), // [O][8]
        .o_op                ( w_dbg_op         ), // [O][1]
        .o_op_data           ( w_dbg_op_data    )); // [O][1056]

    ml505_nes_prg_sram u_prg_sram
    (   .i_clk               ( w_clk_pix        ), // [I][1] 25 MHz
        .i_rst_n             ( c_pix_rst_n      ), // [I][1]
        .i_run               ( w_dbg_cfg[0]     ), // [I][1]
        .i_nes_adr           ( w_ext_prg_adr    ), // [I][20]
        .o_nes_rdat          ( w_ext_prg_rdat   ), // [O][8]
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
`endif

    ch7301c_video_if #(.TECHNOLOGY("VIRTEX5")) u_video_if
    (   .clk_pixel           ( w_clk_pix        ), // [I][1] 25 MHz
        .rst_n               ( c_pix_rst_n      ), // [I][1]
`ifdef NES_FRAME_BUFFER
        .red_i               ( w_scan_rgb[17:12] ), // [I][6]
        .green_i             ( w_scan_rgb[11:6]  ), // [I][6]
        .blue_i              ( w_scan_rgb[5:0]   ), // [I][6]
        .hsync_i             ( w_scan_hsync      ), // [I][1]
        .vsync_i             ( w_scan_vsync      ), // [I][1]
        .de_i                ( w_scan_de         ), // [I][1]
`else
        .red_i               ( r_rgb[17:12]     ), // [I][6]
        .green_i             ( r_rgb[11:6]      ), // [I][6]
        .blue_i              ( r_rgb[5:0]       ), // [I][6]
        .hsync_i             ( r_hsync          ), // [I][1]
        .vsync_i             ( r_vsync          ), // [I][1]
        .de_i                ( r_de             ), // [I][1]
`endif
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
endmodule : ml505_nes_top
`default_nettype wire
