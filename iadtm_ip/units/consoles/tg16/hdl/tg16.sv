//---------------------------------------------------------------------------------------
// File Name: tg16.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Top-Level Module for the TurboGrafx-16 FPGA
//
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16
#(  //------------------------------//---------------------------------------------------
    // Parameters                   // Descriptions
    //------------------------------//---------------------------------------------------
    parameter ROM_HEX = "../sw/huc6280_system_smoke.hex",
    parameter bit CARTRIDGE_ENA = 1'b0,
    parameter bit EXTERNAL_CART_ENA = 1'b0,
    parameter CARTRIDGE_HEX = ""
) (//-------------------------------//---------------------------------------------------
    // Global Signals               // Descriptions
    //------------------------------//---------------------------------------------------
    input  wire       i_clk,        // Clock
    input  wire       i_rst_n,       // Asynchronous Reset (Active Low)
    //------------------------------//---------------------------------------------------
    // Board I/O Signals            // Descriptions
    //------------------------------//---------------------------------------------------
    output wire [1:0] o_leds,       // Board LEDs
    input  wire [1:0] i_ckey,       // Board Keys
    output wire [3:0] o_dig,        // Board 7-Segment Display Digits
    output wire [7:0] o_seg,        // Board 7-Segment Display Segments
    output wire       o_beep,       // Board Beeper
    output wire       o_vga_hsync,  // VGA HSync
    output wire       o_vga_vsync,  // VGA VSync
    output wire [4:0] o_vga_r,      // VGA Red Channel
    output wire [5:0] o_vga_g,      // VGA Green Channel
    output wire [4:0] o_vga_b,      // VGA Blue Channel
    output wire       o_sd_mosi,    // SD Card MOSI
    output wire       o_sd_cs_n,    // SD Card Chip Select (Active Low)
    input  wire       i_sd_miso,    // SD Card MISO
    output wire       o_sd_clk,     // SD Card Clock
    //------------------------------//---------------------------------------------------
    // External Cartridge Signals    // Descriptions
    //------------------------------//---------------------------------------------------
    output wire [20:0] o_cart_adr,   // External Cartridge Address Bus
    output wire        o_cart_cs_n,  // External Cartridge Chip Select (Active Low)
    output wire        o_cart_rd_n,  // External Cartridge Read (Active Low)
    output wire        o_cart_wr_n,  // External Cartridge Write (Active Low)
    output wire [7:0]  o_cart_wdat,  // External Cartridge Write Data Bus
    input  wire [7:0]  i_cart_rdat,  // External Cartridge Read Data Bus
    input  wire        i_cart_ready  // External Cartridge Ready Signal
);

    //-----------------------------------------------------------------------------------
    // Internals Signals
    //-----------------------------------------------------------------------------------
    logic [1:0]  r_cpu_rst_sync;      // CPU Reset Synchronizer
    logic [3:0]  r_controller_meta;     // Controller Port Meta-Stable Register
    logic [3:0]  r_controller_sync;     // Controller Port Synchronizer
    logic [7:0]  r_gpio_meta;           // GPIO Meta-Stable Register
    logic [7:0]  r_gpio_sync;           // GPIO Synchronizer
    logic [24:0] r_heartbeat;           // Heartbeat Counter
    logic [9:0]  r_audio_pwm;           // Audio PWM Counter
    logic        r_hsync_toggle;        // HSync Toggle
    logic        r_vblank_toggle;       // VBlank Toggle
    logic [2:0]  r_hsync_sync;          // HSync Synchronizer
    logic [2:0]  r_vblank_sync;         // VBlank Synchronizer
    wire         w_mst_clk;          // mst Clock
    wire         w_pixel_clk;          // Pixel/Board-Domain Clock
    wire         w_pll_locked;          // PLL Locked Signal
    wire         w_rst_n_mst;         // mst Reset (Active Low)
    wire [20:0] w_phy_adr;     // Physical Address Bus
    wire [10:0] w_h_count;              // HCount Bus
    wire [10:0] w_v_count;              // VCount Bus
    wire        w_h_blank;              // Horizontal Blanking
    wire        w_v_blank;              // Vertical Blanking
    wire [7:0]  w_gpio;                 // GPIO Bus
    wire        w_active_video;         // Active Video Signal
    wire        w_hsync_stb;            // HSync Strobe
    wire        w_vblank_stb;           // VBlank Strobe
    wire        w_hsync_mst_stb;     // HSync Strobe (mst Clock Domain)
    wire        w_vblank_mst_stb;    // VBlank Strobe (mst Clock Domain)
    wire        w_cpu_sync;             // CPU Sync Signal
    wire        w_cpu_high_speed;       // CPU High-Speed Signal
    wire [9:0]  w_psg_audio;            // PSG Audio Bus
    wire [3:0]  w_controller_dat_n;    // Controller Port Data (Active Low)
    wire        w_vdc_irq1_n;           // VDC IRQ1 (Active Low)
    wire        w_video_acc;         // Video Access Signal
    wire        w_video_vdc_sel;     // Video VDC Select Signal
    wire        w_video_wr;          // Video Write Signal
    wire [2:0]  w_video_adr;           // Video Address Bus
    wire [7:0]  w_video_wdat;          // Video Write Data Bus
    wire [7:0]  w_video_rdat;          // Video Read Data Bus
    wire [7:0]  w_vdc_rdat;            // VDC Read Data Bus
    wire [7:0]  w_vce_rdat;            // VCE Read Data Bus
    wire [8:0]  w_pixel_index;          // Composed Pixel Index Bus (Line Buffer Read Side)
    wire [7:0]  w_video_red;            // Video Red Bus
    wire [7:0]  w_video_green;          // Video Green Bus
    wire [7:0]  w_video_blue;           // Video Blue Bus
    wire [14:0] w_raster_vram_adr;      // Raster Engine VRAM Read Address
    wire        w_raster_vram_ena;      // Raster Engine VRAM Read Enable
    wire [15:0] w_raster_vram_rdat;     // Raster Engine VRAM Read Data
    wire [9:0]  w_scroll_x;             // Background Scroll X (BXR)
    wire [9:0]  w_scroll_y;             // Background Scroll Y (BYR)
    wire [1:0]  w_bat_size;             // Background Tilemap Size (MWR)
    wire [15:0] w_sat_base;             // SAT Base Address (DVSSR)
    wire        w_sprite_overflow;      // Sprite Overflow (>SLOT_COUNT hits/line)
    wire        w_new_line;             // Line Buffer Write-Bank Swap Strobe
    wire [8:0]  w_col_adr;              // Composed Column Address (Write Side)
    wire [8:0]  w_col_pixel;            // Composed Column Pixel (Write Side)
    wire        w_col_we;               // Composed Column Write Enable


    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_rst_n_mst = i_rst_n && w_pll_locked;

    assign o_leds = ~{w_pll_locked, r_heartbeat[24]};
    assign o_dig = 4'hF;
    assign o_seg = ~w_gpio;
    assign o_beep = (r_audio_pwm < w_psg_audio);
    assign o_vga_r = w_video_red[7:3];
    assign o_vga_g = w_video_green[7:2];
    assign o_vga_b = w_video_blue[7:3];

    // Park the card in SPI idle until the HuCard loader owns this interface.
    assign o_sd_mosi = 1'b1;
    assign o_sd_cs_n = 1'b1;
    assign o_sd_clk  = 1'b0;

    assign w_hsync_mst_stb = r_hsync_sync[2] ^ r_hsync_sync[1];
    assign w_vblank_mst_stb = r_vblank_sync[2] ^ r_vblank_sync[1];
    assign w_video_rdat = w_video_vdc_sel ? w_vdc_rdat : w_vce_rdat;    

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_mst_clk or negedge w_rst_n_mst) begin
        if (!w_rst_n_mst) begin
            r_cpu_rst_sync <= 2'b00;
            r_controller_meta <= 4'hF;
            r_controller_sync <= 4'hF;
            r_heartbeat <= 25'd0;
            r_audio_pwm <= 10'd0;
            r_hsync_sync <= 3'b000;
            r_vblank_sync <= 3'b000;
        end
        else begin
            r_cpu_rst_sync <= {r_cpu_rst_sync[0], 1'b1};
            r_controller_meta <= w_controller_dat_n;
            r_controller_sync <= r_controller_meta;
            r_heartbeat <= r_heartbeat + 1'b1;
            r_audio_pwm <= r_audio_pwm + 1'b1;
            r_hsync_sync <= {r_hsync_sync[1:0], r_hsync_toggle};
            r_vblank_sync <= {r_vblank_sync[1:0], r_vblank_toggle};
        end
    end

    always_ff @(posedge w_pixel_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_gpio_meta <= 8'hFF;
            r_gpio_sync <= 8'hFF;
            r_hsync_toggle <= 1'b0;
            r_vblank_toggle <= 1'b0;
        end
        else begin
            r_gpio_meta <= w_gpio;
            r_gpio_sync <= r_gpio_meta;
            if (w_hsync_stb)
                r_hsync_toggle <= ~r_hsync_toggle;
            if (w_vblank_stb)
                r_vblank_toggle <= ~r_vblank_toggle;
        end
    end

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
`ifdef VERILATOR
    assign w_mst_clk = i_clk;
    assign w_pixel_clk = i_clk;
    assign w_pll_locked = 1'b1;
`elsif XILINX_ISE
    wire w_mst_clk_ubuf;

    DCM_SP
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .CLK_FEEDBACK          ( "NONE"              ), // Feedback Source
        .CLKFX_MULTIPLY        ( 3                   ), // Multiply Value
        .CLKFX_DIVIDE          ( 7                   ), // Divide Value
        .CLKIN_PERIOD          ( 20.0                ), // Input Clock Period in ns
        .STARTUP_WAIT          ( "FALSE"             )) // Delay Configuration
    u_tg16_dcm
    (   .CLKIN                 ( i_clk               ), // [ 1] Input Clock
        .CLKFX                 ( w_mst_clk_ubuf      ), // [ 1] Output Clock
        .LOCKED                ( w_pll_locked        ), // [ 1] DCM Locked Signal
        .RST                   ( ~i_rst_n             )); // [ 1] DCM Reset (Active High)

    BUFG u_tg16_clkfx_bufg
    (   .I                     ( w_mst_clk_ubuf      ), // [ 1] Input Clock
        .O                     ( w_mst_clk           ));// [ 1] Output Clock

    assign w_pixel_clk = i_clk;
`elsif XILINX_VIVADO
    // Cmod A7-35T supplies a 12 MHz reference (no onboard 50 MHz source like
    // Basys2), so a single MMCM regenerates both clocks the rest of this
    // module expects: w_mst_clk at the original DCM_SP ratio (50 * 3/7) and
    // w_pixel_clk at Basys2's original 50 MHz board clock. Both taps are
    // exact (VCO = 12MHz * 50 = 600MHz, the Artix-7 -1 speed grade MMCM's
    // inclusive floor): 600/28 = 21.428571... MHz and 600/12 = 50 MHz.
    wire w_mst_clk_ubuf;
    wire w_pixel_clk_ubuf;
    wire w_fb_ubuf;
    wire w_fb;

    MMCME2_BASE
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .BANDWIDTH             ( "OPTIMIZED"         ), // Jitter programming
        .CLKFBOUT_MULT_F       ( 50.000              ), // VCO = 12MHz * 50 = 600MHz
        .CLKFBOUT_PHASE        ( 0.0                 ), // Feedback phase in degrees
        .CLKIN1_PERIOD         ( 83.333              ), // 12 MHz Cmod A7 sysclk
        .CLKOUT0_DIVIDE_F      ( 28.000              ), // 600/28 = 21.428571 MHz -> w_mst_clk
        .CLKOUT0_DUTY_CYCLE    ( 0.5                 ), // mst duty cycle
        .CLKOUT0_PHASE         ( 0.0                 ), // mst phase in degrees
        .CLKOUT1_DIVIDE        ( 12                  ), // 600/12 = 50.000000 MHz -> w_pixel_clk
        .CLKOUT1_DUTY_CYCLE    ( 0.5                 ), // pixel duty cycle
        .CLKOUT1_PHASE         ( 0.0                 ), // pixel phase in degrees
        .DIVCLK_DIVIDE         ( 1                   ), // Input divider
        .REF_JITTER1           ( 0.010               ), // Reference input jitter
        .STARTUP_WAIT          ( "FALSE"             )) // Delay configuration
    u_tg16_mmcm
    (   .CLKIN1                ( i_clk               ), // [ 1] 12 MHz board clock
        .CLKFBIN               ( w_fb                ), // [ 1] Feedback Input
        .CLKFBOUT              ( w_fb_ubuf           ), // [ 1] Feedback Output
        .CLKOUT0               ( w_mst_clk_ubuf      ), // [ 1] mst Clock Output
        .CLKOUT1               ( w_pixel_clk_ubuf    ), // [ 1] Pixel Clock Output
        .LOCKED                ( w_pll_locked        ), // [ 1] MMCM Locked Signal
        .PWRDWN                ( 1'b0                ), // [ 1] Power Down (Active High)
        .RST                   ( ~i_rst_n             )); // [ 1] MMCM Reset (Active High)

    BUFG u_tg16_fb_bufg
    (   .I                     ( w_fb_ubuf           ), // [ 1] Input Clock
        .O                     ( w_fb                ));// [ 1] Output Clock

    BUFG u_tg16_mst_bufg
    (   .I                     ( w_mst_clk_ubuf      ), // [ 1] Input Clock
        .O                     ( w_mst_clk           ));// [ 1] Output Clock

    BUFG u_tg16_pixel_bufg
    (   .I                     ( w_pixel_clk_ubuf    ), // [ 1] Input Clock
        .O                     ( w_pixel_clk         ));// [ 1] Output Clock
`else
    altpll
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .intended_device_family( "Cyclone IV E"      ), // Planned device family
        .operation_mode        ( "NORMAL"            ), // Operation mode
        .inclk0_input_frequency( 20000               ), // Input clock period in picoseconds
        .clk0_multiply_by      ( 189                 ), // Clock multiplication factor
        .clk0_divide_by        ( 440                 ), // Clock division factor
        .clk0_phase_shift      ( "0"                 ), // Phase shift in picoseconds
        .clk0_duty_cycle       ( 50                  ), // Duty cycle in percent
        .lpm_type              ( "altpll"            ), // LPM type
        .pll_type              ( "AUTO"              ), // PLL type
        .compensate_clock      ( "CLK0"              )) // Clock to be compensated
    u_tg16_pll                                          //-------------------------------
    (   //----------------------------------------------//-------------------------------
        //                                              // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .inclk                 ( {1'b0, i_clk}       ), // [ 1] Input Clock Bus
        .areset                ( 1'b0                ), // [ 1] Asynchronous Reset (Active High)
        .pllena                ( 1'b1                ), // [ 1] PLL Enable (Active High)
        .clkena                ( 6'h3f               ), // [ 6] Clock Enable Bus
        .extclkena             ( 4'hf                ), // [ 4] External Clock Enable Bus
        .fbin                  ( 1'b1                ), // [ 1] Feedback Clock Input
        .fbout                 (                     ), // [ 1] Feedback Clock Output
        .clkswitch             ( 1'b0                ), // [ 1] Clock Switch
        .pfdena                ( 1'b1                ), // [ 1] Phase Frequency Detector Enable (Active High)
        .scanclk               ( 1'b0                ), // [ 1] Scan Clock
        .scanclkena            ( 1'b1                ), // [ 1] Scan Clock Enable (Active High)
        .scanaclr              ( 1'b0                ), // [ 1] Scan Asynchronous Clear (Active High)
        .scandata              ( 1'b0                ), // [ 1] Scan Data
        .scanread              ( 1'b0                ), // [ 1] Scan Read
        .scanwrite             ( 1'b0                ), // [ 1] Scan Write
        .phasestep             ( 1'b0                ), // [ 1] Phase Step
        .phaseupdown           ( 1'b0                ), // [ 1] Phase Up/Down
        .phasecounterselect    ( 4'h0                ), // [ 4] Phase Counter Select
        .clk                   ( {5'b0, w_mst_clk}   ), // [ 6] Clock Output Bus
        .locked                ( w_pll_locked        ), // [ 1] PLL Locked Signal
        .activeclock           (                     ), // [ 1] Active Clock Output
        .clkbad                (                     ), // [ 6] Clock Bad Output Bus
        .enable0               (                     ), // [ 1] Enable Output 0
        .enable1               (                     ), // [ 1] Enable Output 1
        .extclk                (                     ), // [ 4] External Clock Output Bus
        .fbmimicbidir          (                     ), // [ 1] Feedback Mimic Bidir
        .fbout                 (                     ), // [ 1] Feedback Clock Output
        .fref                  (                     ), // [ 1] Reference Clock Output
        .icdrclk               (                     ), // [ 1] Internal Clock Output
        .phasedone             (                     ), // [ 1] Phase Done Output
        .scandataout           (                     ), // [ 1] Scan Data Output
        .scandone              (                     ), // [ 1] Scan Done Output
        .sclkout0              (                     ), // [ 1] SCLKOUT0 Output
        .sclkout1              (                     ), // [ 1] SCLKOUT1 Output
        .vcooverrange          (                     ), // [ 1] VCO Overrange Output
        .vcounderrange         (                     ));// [ 1] VCO Underrange Output

    assign w_pixel_clk = i_clk;
`endif

    tg16_system
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .ROM_HEX               ( ROM_HEX             ), // ROM HEX File
        .CARTRIDGE_ENA         ( CARTRIDGE_ENA       ), // Cartridge Enable
        .EXTERNAL_CART_ENA     ( EXTERNAL_CART_ENA   ), // External Cartridge Bus Enable
        .CARTRIDGE_HEX         ( CARTRIDGE_HEX       )) // Cartridge HEX File
    u_system                                            //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                 ( w_mst_clk           ), // [ 1] mst Clock
        .i_rst_n                ( r_cpu_rst_sync[1]   ), // [ 1] Asynchronous Reset (Active Low)
        .i_ready               ( 1'b1                ), // [ 1] Ready Signal
        .i_irq1_n              ( w_vdc_irq1_n        ), // [ 1] IRQ1 (Active Low)
        .i_irq2_n              ( 1'b1                ), // [ 1] IRQ2 (Active Low)
        .i_nmi_n               ( 1'b1                ), // [ 1] NMI (Active Low)
        .i_controller          ( {4'hF,                 // [ 8] Controller Port Data (Active Low)
                                  r_controller_sync} ), //
        .o_gpio                ( w_gpio              ), // [ 8] GPIO Bus
        .o_phy_adr             ( w_phy_adr           ), // [21] Physical Address Bus
        .o_rd_n                (                     ), // [ 1] Read (Active Low)
        .o_wr_n                (                     ), // [ 1] Write (Active Low)
        .i_video_rdat          ( w_video_rdat        ), // [ 8] Video Read Data Bus
        .o_video_acc           ( w_video_acc         ), // [ 1] Video Access Signal
        .o_video_vdc_sel       ( w_video_vdc_sel     ), // [ 1] Video VDC Select Signal
        .o_video_wr            ( w_video_wr          ), // [ 1] Video Write Signal
        .o_video_adr           ( w_video_adr         ), // [ 3] Video Address Bus
        .o_video_wdat          ( w_video_wdat        ), // [ 8] Video Write Data Bus
        .o_cart_adr            ( o_cart_adr          ), // [21] External Cartridge Address
        .o_cart_cs_n           ( o_cart_cs_n         ), // [ 1] External Cartridge Chip Select
        .o_cart_rd_n           ( o_cart_rd_n         ), // [ 1] External Cartridge Read
        .o_cart_wr_n           ( o_cart_wr_n         ), // [ 1] External Cartridge Write
        .o_cart_wdat           ( o_cart_wdat         ), // [ 8] External Cartridge Write Data
        .i_cart_rdat           ( i_cart_rdat         ), // [ 8] External Cartridge Read Data
        .i_cart_ready          ( i_cart_ready        ), // [ 1] External Cartridge Ready
        .o_sync                ( w_cpu_sync          ), // [ 1] CPU Sync Signal
        .o_high_speed          ( w_cpu_high_speed    ), // [ 1] CPU High-Speed Signal
        .o_audio               ( w_psg_audio         ), // [10] PSG Audio Bus
        .o_debug_wram0         (                     ), // [ 1] Debug WRAM0 Signal
        .o_debug_wram1         (                     ));// [ 1] Debug WRAM1 Signal

    tg16_vdc u_vdc                                      //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                 ( w_mst_clk           ), // [ 1] mst Clock
        .i_rst_n                ( r_cpu_rst_sync[1]   ), // [ 1] Asynchronous Reset (Active Low)
        .i_pixel_clk            ( w_pixel_clk         ), // [ 1] Pixel Clock (Raster Engine Domain)
        .i_pixel_rst_n          ( i_rst_n             ), // [ 1] Asynchronous Reset (Active Low)
        .i_cs                  ( w_video_acc &&         // [ 1] Chip Select (Active High)
                                 w_video_vdc_sel     ), //
        .i_write                ( w_video_wr          ), // [ 1] Write Signal (Active High)
        .i_adr                 ( w_video_adr[0]      ), // [ 1] Address Bus
        .i_wdata               ( w_video_wdat        ), // [ 8] Write Data Bus
        .i_hsync_stb           ( w_hsync_mst_stb     ), // [ 1] HSync Strobe
        .i_vblank_stb          ( w_vblank_mst_stb    ), // [ 1] VBlank Strobe
        .o_rdat                ( w_vdc_rdat          ), // [ 8] Read Data Bus
        .o_irq1_n              ( w_vdc_irq1_n        ), // [ 1] IRQ1 (Active Low)
        .i_raster_adr          ( w_raster_vram_adr   ), // [15] Raster-Side VRAM Read Address
        .i_raster_ena          ( w_raster_vram_ena   ), // [ 1] Raster-Side VRAM Read Enable
        .o_raster_rdat         ( w_raster_vram_rdat  ), // [16] Raster-Side VRAM Read Data
        .o_scroll_x            ( w_scroll_x          ), // [10] Background Scroll X
        .o_scroll_y            ( w_scroll_y          ), // [10] Background Scroll Y
        .o_bat_size            ( w_bat_size          ), // [ 2] Background Tilemap Size
        .o_sat_base            ( w_sat_base          ));// [16] SAT Base Address

    tg16_raster_engine u_raster_engine                  //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                 ( w_pixel_clk         ), // [ 1] Pixel Clock
        .i_rst_n                ( i_rst_n             ), // [ 1] Asynchronous Reset (Active Low)
        .i_h_count              ( w_h_count           ), // [11] Horizontal Pixel Counter
        .i_v_count              ( w_v_count           ), // [11] Vertical Line Counter
        .o_vram_adr             ( w_raster_vram_adr   ), // [15] VRAM Read Address
        .o_vram_ena             ( w_raster_vram_ena   ), // [ 1] VRAM Read Enable
        .i_vram_rdat            ( w_raster_vram_rdat  ), // [16] VRAM Read Data
        .i_scroll_x             ( w_scroll_x          ), // [10] Background Scroll X
        .i_scroll_y             ( w_scroll_y          ), // [10] Background Scroll Y
        .i_bat_size             ( w_bat_size          ), // [ 2] Background Tilemap Size
        .i_sat_base             ( w_sat_base          ), // [16] SAT Base Address
        .i_bg_enable            ( 1'b1                ), // [ 1] Background Renderer Enable
        .i_sprite_enable        ( 1'b1                ), // [ 1] Sprite Renderer Enable
        .o_sprite_overflow      ( w_sprite_overflow   ), // [ 1] Sprite Overflow Flag
        .o_new_line             ( w_new_line          ), // [ 1] Line Buffer Write-Bank Swap Strobe
        .o_col_adr              ( w_col_adr           ), // [ 9] Composed Column Address
        .o_col_pixel            ( w_col_pixel         ), // [ 9] Composed Column Pixel
        .o_col_we               ( w_col_we            ));// [ 1] Composed Column Write Enable

    tg16_line_buffer u_line_buffer                      //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                 ( w_pixel_clk         ), // [ 1] Pixel Clock
        .i_rst_n                ( i_rst_n             ), // [ 1] Asynchronous Reset (Active Low)
        .i_new_line             ( w_new_line          ), // [ 1] Write-Bank Swap Strobe
        .i_wadr                 ( w_col_adr           ), // [ 9] Column Being Written
        .i_wdat                 ( w_col_pixel         ), // [ 9] Composed Pixel Value
        .i_we                   ( w_col_we            ), // [ 1] Write Enable
        .i_radr                 ( w_h_count[9:1]      ), // [ 9] Column Being Scanned Out
        .o_rdat                 ( w_pixel_index       ));// [ 9] Composed Pixel Value

    tg16_vce u_vce
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                  ( w_mst_clk          ), // [ 1] mst Clock
        .i_pixel_clk            ( w_pixel_clk        ), // [ 1] Pixel Clock
        .i_rst_n                 ( r_cpu_rst_sync[1]  ), // [ 1] Asynchronous Reset (Active Low)
        .i_cpu_acc              ( w_video_acc &&        // [ 1] CPU Access Signal
                                 !w_video_vdc_sel    ), //
        .i_cpu_wr               ( w_video_wr         ), // [ 1] CPU Write Signal
        .i_cpu_adr              ( w_video_adr        ), // [ 3] CPU Address Bus
        .i_cpu_wdat             ( w_video_wdat       ), // [ 8] Write Data Bus
        .o_cpu_rdat             ( w_vce_rdat         ), // [ 8] Read Data Bus
        .i_pixel                ( w_pixel_index      ), // [ 9] Pixel Index Bus
        .i_active               ( w_active_video     ), // [ 1] Active Video Signal
        .o_pixel_ce             (                    ), // [ 1] Pixel Clock Enable
        .o_red                  ( w_video_red        ), // [ 8] Video Red Bus
        .o_green                ( w_video_green      ), // [ 8] Video Green Bus
        .o_blue                 ( w_video_blue       ));// [ 8] Video Blue Bus

    vga_syn_counters u_vga_timing
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                  ( w_pixel_clk        ), // [ 1] Pixel Clock
        .i_rst_n                 ( i_rst_n             ), // [ 1] Asynchronous Reset (Active Low)
        //----------------------------------------------//---------------------------------------
        // VGA Timing Signals                           // Size & Descriptions
        //----------------------------------------------//---------------------------------------
        .o_h_count              ( w_h_count          ), // [11] Horizontal Pixel Counter
        .o_v_count              ( w_v_count          ), // [11] Vertical Line Counter
        .o_h_sync               ( o_vga_hsync        ), // [ 1] Horizontal Sync
        .o_v_sync               ( o_vga_vsync        ), // [ 1] Vertical Sync
        .o_h_blank              ( w_h_blank          ), // [ 1] Horizontal Blanking
        .o_v_blank              ( w_v_blank          ), // [ 1] Vertical Blanking
        .o_active_video         ( w_active_video     ));// [ 1] Active Display Area Indicator

    tg16_board_io u_board_io
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                  ( w_pixel_clk        ), // [ 1] Pixel Clock
        .i_rst_n                 ( i_rst_n             ), // [ 1] Asynchronous Reset (Active Low)
        //----------------------------------------------//---------------------------------------
        // Board I/O Signals                            // Size & Descriptions
        //----------------------------------------------//---------------------------------------
        .i_h_count              ( w_h_count          ), // [11] Horizontal Pixel Counter
        .i_v_count              ( w_v_count          ), // [11] Vertical Line Counter
        .i_keys_n               ( {2'b11, i_ckey}    ), // [ 4] Board Keys (Active Low)
        .i_gpio                 ( r_gpio_sync        ), // [ 8] GPIO Bus
        .o_controller_data_n    ( w_controller_dat_n ), // [ 4] Controller Port Data (Active Low)
        .o_hsync_stb            ( w_hsync_stb        ), // [ 1] HSync Strobe
        .o_vblank_stb           ( w_vblank_stb       ));// [ 1] VBlank Strobe

endmodule : tg16
`default_nettype wire
