//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_duo_zedboard_top.sv
//  Module:      tg16_duo_zedboard_top
//  Description:
//      The TurboDuo (iadtm_ip tg16 with CD_ENA, FEAT-049) on the ZedBoard: tg16_duo_board
//      with its cartridge bus in the PS DDR over S_AXI_HP0 and its disc on a Digilent
//      PmodSD in JA, the line-doubled picture on the VGA port, the sound through the
//      ADAU1761 at CD audio's rate, and the buttons and switches as the pad.
//
//      Before use: make program DUO=1 TG16_ROM=<Super System Card 3.0> runs ps7_init (the
//      DDR), writes the System Card (sw/tg16_cart_image.py, 1 MB) to DDR 0x1000_0000,
//      loads the bitstream and releases the PL (ps7_post_config). The SD card holds the
//      disc image from tg16_cd_image.py, raw from block 0. The console is held in reset
//      until the PS has released FCLK_RESET0_N.
//
//      Clock: an MMCM makes the 21.477 MHz master clock from GCLK, as the HuCard build.
//      Pad: BTNU / BTND / BTNL / BTNR the directions, SW0 I, SW1 II, SW6 Select, SW7 Run
//      (up = held). BTNC: reset (and the SD card set up again: change discs with it).
//      Six-button pad: hold BTNU while BTNC is pressed and released; SW2-SW5 are then
//      III-VI.
//      Audio: the mix of PSG, CD audio and ADPCM through adau1761_out, its core clock from
//      its PLL at 1024 x fs, fs = master clock / 487 = 44,101 Hz: one CD sample a frame,
//      no resampling. MCLK is the master clock.
//      LEDs: LD0 blinks every 30 frames, LD1 the SD card is set up (a disc in the drive),
//      LD2 the SD card is being read, LD3 the SD card failed, LD4 the DDR failed or never
//      answered (has ps7_init run?), LD5 the codec is set up, LD6 the pad is a six-button
//      one, LD7 MMCM locked.
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_duo_zedboard_top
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
    output wire           o_vga_vs,
    //------------------------------------------//---------------------------------------
    // Digilent PmodSD in JA (SPI mode)         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_cs,              // JA1 CS
    output wire           o_sd_mosi,            // JA2 MOSI (card CMD)
    input  wire           i_sd_miso,            // JA3 MISO (card DAT0)
    output wire           o_sd_sclk,            // JA4 SCLK
    //------------------------------------------//---------------------------------------
    // ADAU1761 audio codec                     // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_ac_mclk,            // Master clock, forwarded
    output wire           o_ac_bclk,
    output wire           o_ac_lrclk,
    output wire           o_ac_sdata,           // To the DACs
    output wire           o_ac_adr0,            // I2C address bits: 1, 1 = 0x3B
    output wire           o_ac_adr1,
    inout  wire           io_ac_scl,
    inout  wire           io_ac_sda
);

    localparam int BLINK_FRAMES = 30;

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
    // Reset (also held until the PS releases the PL) and synchronisers
    //-----------------------------------------------------------------------------------
    wire                  w_fclk_resetn;
    logic [1:0]           r_fclk_s;
    logic [3:0]           r_rst_sr;
    logic [1:0][11:0]     r_in_s;
    wire                  w_rst_n = r_rst_sr[3];

    always_ff @(posedge w_clk) begin
        r_fclk_s <= {r_fclk_s[0], w_fclk_resetn};
        if (i_btn_c || !w_locked || !r_fclk_s[1]) r_rst_sr <= '0;
        else                                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        r_in_s <= {r_in_s[0], {i_btn, i_sw}};
    end

    wire  [3:0]           w_dir = r_in_s[1][11:8];      // {U, D, L, R}
    wire  [7:0]           w_sw  = r_in_s[1][7:0];
    // tg16 i_pad, pressed = 1: Run Select II I Left Down Right Up
    wire  [7:0]           w_pad = {w_sw[7], w_sw[6], w_sw[1], w_sw[0],
                                   w_dir[1], w_dir[2], w_dir[0], w_dir[3]};
    wire  [3:0]           w_pad6 = w_sw[5:2];         // VI V IV III
    logic                 r_six;                      // BTNU held as the reset ended
    always_ff @(posedge w_clk)
        if (!w_rst_n) r_six <= w_dir[3];

    //-----------------------------------------------------------------------------------
    // The TurboDuo
    //-----------------------------------------------------------------------------------
    wire  [7:0]           w_r, w_g, w_b, w_gpio;
    wire                  w_frame, w_de, w_disc, w_sd_busy, w_sd_err, w_ddr_err;
    wire signed [15:0]    w_audio_l, w_audio_r;

    wire  [31:0]          w_araddr, w_awaddr;
    wire  [3:0]           w_arlen;
    wire                  w_arvalid, w_arready, w_rlast, w_rvalid, w_rready;
    wire                  w_awvalid, w_awready, w_wvalid, w_wready, w_bvalid, w_bready;
    wire  [63:0]          w_rdata, w_wdata;
    wire  [7:0]           w_wstrb;
    wire  [1:0]           w_rresp, w_bresp;

    tg16_duo_board u_board (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_pad          ( w_pad             ),
        .i_pad6         ( w_pad6            ),
        .i_pad6_ena     ( r_six             ),
        .o_vga_hs       ( o_vga_hs          ),
        .o_vga_vs       ( o_vga_vs          ),
        .o_vga_de       ( w_de              ),
        .o_vga_r        ( w_r               ),
        .o_vga_g        ( w_g               ),
        .o_vga_b        ( w_b               ),
        .o_audio_left   ( w_audio_l         ),
        .o_audio_right  ( w_audio_r         ),
        .o_frame        ( w_frame           ),
        .o_gpio         ( w_gpio            ),
        .o_sd_cs        ( o_sd_cs           ),
        .o_sd_sclk      ( o_sd_sclk         ),
        .o_sd_mosi      ( o_sd_mosi         ),
        .i_sd_miso      ( i_sd_miso         ),
        .o_disc         ( w_disc            ),
        .o_sd_busy      ( w_sd_busy         ),
        .o_sd_err       ( w_sd_err          ),
        .o_sd_err_code  (                   ),
        .o_ddr_err      ( w_ddr_err         ),
        .o_cd_play_state(                   ),
        .o_araddr       ( w_araddr          ), .o_arvalid ( w_arvalid ), .i_arready ( w_arready ),
        .o_arlen        ( w_arlen           ),
        .i_rdata        ( w_rdata           ), .i_rresp   ( w_rresp   ), .i_rlast   ( w_rlast   ),
        .i_rvalid       ( w_rvalid          ), .o_rready  ( w_rready  ),
        .o_awaddr       ( w_awaddr          ), .o_awvalid ( w_awvalid ), .i_awready ( w_awready ),
        .o_wdata        ( w_wdata           ), .o_wstrb   ( w_wstrb   ),
        .o_wvalid       ( w_wvalid          ), .i_wready  ( w_wready  ),
        .i_bresp        ( w_bresp           ), .i_bvalid  ( w_bvalid  ), .o_bready  ( w_bready  ));

    assign o_vga_r = w_r[7:4];                  // 4 bits per colour on the ZedBoard
    assign o_vga_g = w_g[7:4];
    assign o_vga_b = w_b[7:4];

    // The PS, only for its HP0 port (outside Vivado nothing answers: LD4)
    zedboard_ps7_hp0 u_ps7 (
        .i_aclk    ( w_clk     ),
        .i_araddr  ( w_araddr  ), .i_arid ( 6'd0 ), .i_arlen ( w_arlen ), .i_arsize ( 2'b11 ),
        .i_arburst ( 2'b01     ), .i_arvalid ( w_arvalid ), .o_arready ( w_arready ),
        .o_rdata   ( w_rdata   ), .o_rid  (      ), .o_rresp ( w_rresp ), .o_rlast  ( w_rlast ),
        .o_rvalid  ( w_rvalid  ), .i_rready  ( w_rready  ),
        .i_awaddr  ( w_awaddr  ), .i_awid ( 6'd0 ), .i_awlen ( 4'd0    ), .i_awsize ( 2'b11 ),
        .i_awburst ( 2'b01     ), .i_awvalid ( w_awvalid ), .o_awready ( w_awready ),
        .i_wdata   ( w_wdata   ), .i_wid  ( 6'd0 ), .i_wstrb ( w_wstrb ), .i_wlast  ( 1'b1 ),
        .i_wvalid  ( w_wvalid  ), .o_wready  ( w_wready  ),
        .o_bid     (           ), .o_bresp   ( w_bresp   ), .o_bvalid  ( w_bvalid ),
        .i_bready  ( w_bready  ),
        .o_fclk_resetn ( w_fclk_resetn ));

    //-----------------------------------------------------------------------------------
    // Audio: 44,101 Hz from the codec's PLL
    //-----------------------------------------------------------------------------------
    wire                  w_scl_oen, w_sda_oen, w_ac_ready, w_ac_error;

    adau1761_out #(
        .FRAME_CLKS     ( 487               ),
        .PLL_ENA        ( 1'b1              ),
        .PLL_X          ( 1                 ),  // 21.477 MHz / 2 into the PLL
        .PLL_R          ( 4                 ),  // x (4 + 100 / 487) = 45.16 MHz = 1024 x fs
        .PLL_N          ( 100               ),
        .PLL_M          ( 487               )
    ) u_codec (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_left         ( w_audio_l         ),
        .i_right        ( w_audio_r         ),
        .o_bclk         ( o_ac_bclk         ),
        .o_lrclk        ( o_ac_lrclk        ),
        .o_sdata        ( o_ac_sdata        ),
        .o_scl_oen      ( w_scl_oen         ),
        .i_scl          ( io_ac_scl         ),
        .o_sda_oen      ( w_sda_oen         ),
        .i_sda          ( io_ac_sda         ),
        .o_ready        ( w_ac_ready        ),
        .o_error        ( w_ac_error        ));

    assign io_ac_scl = w_scl_oen ? 1'bz : 1'b0;     // Open drain (board and pin pull-ups)
    assign io_ac_sda = w_sda_oen ? 1'bz : 1'b0;
    assign o_ac_adr0 = 1'b1;
    assign o_ac_adr1 = 1'b1;

`ifdef XILINX_VIVADO
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) u_mclk (     // MCLK = the master clock
        .C ( w_clk ), .CE ( 1'b1 ), .D1 ( 1'b1 ), .D2 ( 1'b0 ), .R ( 1'b0 ), .S ( 1'b0 ),
        .Q ( o_ac_mclk ));
`else
    assign o_ac_mclk = w_clk;
`endif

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
        o_led <= {w_locked, r_six, w_ac_ready && !w_ac_error, w_ddr_err, w_sd_err, w_sd_busy,
                  w_disc, r_blink};
    end

endmodule
`default_nettype wire
