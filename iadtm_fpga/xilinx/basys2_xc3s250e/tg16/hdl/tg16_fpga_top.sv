//---------------------------------------------------------------------------------------
// File Name: tg16_fpga_top.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Top-Level Module for the TurboGrafx-16 FPGA
//
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_fpga_top
#(  //------------------------------//---------------------------------------------------
    // Parameters                   // Descriptions
    //------------------------------//---------------------------------------------------
    parameter ROM_HEX = "../sw/huc6280_system_smoke.hex"
) (//-------------------------------//---------------------------------------------------
    // Global Signals               // Descriptions
    //------------------------------//---------------------------------------------------
    input  wire       i_clk,        // Clock
    input  wire       i_rstn,       // Asynchronous Reset (Active Low)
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
    output wire       o_sd_clk      // SD Card Clock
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
    wire         w_pll_locked;          // PLL Locked Signal
    wire         w_rstn_mst;         // mst Reset (Active Low)
    wire [20:0] w_phy_adr;     // Physical Address Bus
    wire [10:0] w_h_count;              // HCount Bus
    wire [10:0] w_v_count;              // VCount Bus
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
    wire [8:0]  w_pixel_index;          // Pixel Index Bus
    wire [7:0]  w_video_red;            // Video Red Bus
    wire [7:0]  w_video_green;          // Video Green Bus
    wire [7:0]  w_video_blue;           // Video Blue Bus


    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_rstn_mst = i_rstn && w_pll_locked;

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
    always_ff @(posedge w_mst_clk or negedge w_rstn_mst) begin
        if (!w_rstn_mst) begin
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

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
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
        .RST                   ( ~i_rstn             )); // [ 1] DCM Reset (Active High)

    BUFG u_tg16_clkfx_bufg
    (   .I                     ( w_mst_clk_ubuf      ), // [ 1] Input Clock
        .O                     ( w_mst_clk           ));// [ 1] Output Clock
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
`endif

    tg16_system
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .ROM_HEX               ( ROM_HEX             )) // ROM HEX File
    u_system                                            //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                 ( w_mst_clk           ), // [ 1] mst Clock
        .i_rstn                ( r_cpu_rst_sync[1]   ), // [ 1] Asynchronous Reset (Active Low)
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
        .o_sync                ( w_cpu_sync          ), // [ 1] CPU Sync Signal
        .o_high_speed          ( w_cpu_high_speed    ), // [ 1] CPU High-Speed Signal
        .o_audio               ( w_psg_audio         ), // [10] PSG Audio Bus
        .o_debug_wram0         (                     ), // [ 1] Debug WRAM0 Signal
        .o_debug_wram1         (                     ))//; [ 1] Debug WRAM1 Signal

    tg16_vdc
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .VRAM_adr_WIDTH        ( 4                   )) // VRAM Address Width
    u_vdc                                               //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                 ( w_mst_clk           ), // [ 1] mst Clock
        .i_rstn                ( r_cpu_rst_sync[1]   ), // [ 1] Asynchronous Reset (Active Low)
        .i_cs                  ( w_video_acc &&         // [ 1] Chip Select (Active High)
                                 w_video_vdc_sel     ), //
        .i_wr                  ( w_video_wr          ), // [ 1] Write Signal (Active High)
        .i_adr                 ( w_video_adr[0]      ), // [ 1] Address Bus
        .i_wdat                ( w_video_wdat        ), // [ 8] Write Data Bus
        .i_hsync_stb           ( w_hsync_mst_stb     ), // [ 1] HSync Strobe
        .i_vblank_stb          ( w_vblank_mst_stb    ), // [ 1] VBlank Strobe
        .o_rdat                ( w_vdc_rdat          ), // [ 8] Read Data Bus
        .o_irq1_n              ( w_vdc_irq1_n        ));// [ 1] IRQ1 (Active Low)

    tg16_vce u_vce
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk                  ( w_mst_clk          ), // [ 1] mst Clock
        .i_pixel_clk            ( i_clk              ), // [ 1] Pixel Clock
        .i_rstn                 ( r_cpu_rst_sync[1]  ), // [ 1] Asynchronous Reset (Active Low)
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
        .i_clk                  ( i_clk              ), // [ 1] Pixel Clock
        .i_rstn                 ( i_rstn             ), // [ 1] Asynchronous Reset (Active Low)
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
        .i_clk                  ( i_clk              ), // [ 1] Pixel Clock
        .i_rstn                 ( i_rstn             ), // [ 1] Asynchronous Reset (Active Low)
        //----------------------------------------------//---------------------------------------
        // Board I/O Signals                            // Size & Descriptions
        //----------------------------------------------//---------------------------------------
        .i_h_count              ( w_h_count          ), // [11] Horizontal Pixel Counter
        .i_v_count              ( w_v_count          ), // [11] Vertical Line Counter
        .i_active_video         ( w_active_video     ), // [ 1] Active Display Area Indicator
        .i_keys_n               ( {2'b11, i_ckey}    ), // [ 4] Board Keys (Active Low)
        .i_gpio                 ( r_gpio_sync        ), // [ 8] GPIO Bus
        .o_controller_dat_n     ( w_controller_dat_n ), // [ 4] Controller Port Data (Active Low)
        .o_hsync_stb            ( w_hsync_stb        ), // [ 1] HSync Strobe
        .o_vblank_stb           ( w_vblank_stb       ), // [ 1] VBlank Strobe
        .o_pixel                ( w_pixel_index      ));// [ 9] Pixel Index Bus

endmodule : tg16_fpga_top
`default_nettype wire
