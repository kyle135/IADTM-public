//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_zedboard_top.sv
//  Module:      s32x_zedboard_top
//  Description:
//      The Sega 32X on the ZedBoard: s32x_zed_core with the clocks, the PS7 (for its DDR,
//      and its GPIO as a monitor over JTAG) and the codec's MCLK. The cartridge uses
//      S_AXI_HP0 and the 32X's SDRAM S_AXI_HP1, with the PS1's two-port PS wrapper.
//
//      Clocks: one MMCM from GCLK, VCO 100 MHz x 23.625 / 2 = 1,181.25 MHz:
//        CLKOUT0 / 22 = 53.693182 MHz, the console's master clock (NTSC 53.693175, +0.13 ppm);
//                       the SH-2s run on it too, 3 of every 7 clocks
//        CLKOUT1 / 44 = 26.846591 MHz, the codec's clock and MCLK (fs = 52.43 kHz)
//      Reset: BTNC or loss of lock; s32x_zed_core also waits for the PS's FCLK_RESET0_N.
//      The cartridge comes from an SD card in JA (s32x_zed_core), or is written into the DDR
//      by make program (xsdb) before the PL starts.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_zedboard_top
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
    output logic [3:0]    o_vga_r,
    output logic [3:0]    o_vga_g,
    output logic [3:0]    o_vga_b,
    output logic          o_vga_hs,
    output logic          o_vga_vs,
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
    inout  wire           io_ac_sda,
    //------------------------------------------//---------------------------------------
    // iCESugar PMOD-USBHOST in JC              // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire           io_usb1_dp,           // JC2: top socket D+
    inout  wire           io_usb1_dn,           // JC8: top socket D-
    inout  wire           io_usb2_dp,           // JC1: bottom socket D+
    inout  wire           io_usb2_dn,           // JC7: bottom socket D-
    //------------------------------------------//---------------------------------------
    // Digilent PmodSD in JA                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_cs,
    output wire           o_sd_mosi,
    input  wire           i_sd_miso,
    output wire           o_sd_sclk
);

    //-----------------------------------------------------------------------------------
    // Clocks
    //-----------------------------------------------------------------------------------
    wire                  w_clk, w_clk_codec, w_locked;
`ifdef XILINX_VIVADO
    wire                  w_fb, w_clk_unbuf, w_codec_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0   ),
        .DIVCLK_DIVIDE    ( 2      ),
        .CLKFBOUT_MULT_F  ( 23.625 ),           // VCO 1,181.25 MHz
        .CLKOUT0_DIVIDE_F ( 22.0   ),           // 53.693 MHz
        .CLKOUT1_DIVIDE   ( 44     )            // 26.847 MHz
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .CLKOUT1  ( w_codec_unbuf ), .LOCKED ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg       ( .I ( w_clk_unbuf   ), .O ( w_clk       ) );
    BUFG u_bufg_codec ( .I ( w_codec_unbuf ), .O ( w_clk_codec ) );
`else
    logic                 r_c = 1'b0, r_cc = 1'b0;  // Behavioural clocks for lint
    always #9.312 r_c = ~r_c;
    always @(posedge r_c) r_cc <= ~r_cc;
    assign w_clk       = r_c;
    assign w_clk_codec = r_cc;
    assign w_locked    = 1'b1;
`endif

    logic [3:0]           r_rst_sr;             // BTNC and MMCM lock
    always_ff @(posedge w_clk) begin
        if (i_btn_c || !w_locked) r_rst_sr <= '0;
        else                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
    end

    //-----------------------------------------------------------------------------------
    // The PS: S_AXI_HP0 (cartridge) and S_AXI_HP1 (SDRAM) onto the DDR
    //-----------------------------------------------------------------------------------
    wire                  w_ps_rst_n;
    wire  [31:0]          w_araddr, w_awaddr, w_ram_araddr, w_ram_awaddr;
    wire  [3:0]           w_arlen, w_awlen, w_ram_arlen;
    wire                  w_arvalid, w_arready, w_rready, w_rvalid, w_rlast;
    wire                  w_awvalid, w_awready, w_wvalid, w_wready, w_wlast, w_bvalid, w_bready;
    wire                  w_ram_arvalid, w_ram_arready, w_ram_rready, w_ram_rvalid, w_ram_rlast;
    wire                  w_ram_awvalid, w_ram_awready, w_ram_wvalid, w_ram_wready;
    wire                  w_ram_bvalid, w_ram_bready;
    wire  [63:0]          w_rdata, w_wdata, w_ram_rdata, w_ram_wdata;
    wire  [7:0]           w_ram_wstrb;
    wire  [1:0]           w_rresp, w_bresp, w_ram_rresp, w_ram_bresp;
    wire  [63:0]          w_mon, w_gpio;

    ps1_zedboard_ps7 u_ps7 (
        .i_aclk        ( w_clk         ),
        .i_hp0_araddr  ( w_araddr      ), .i_hp0_arid    ( 6'd0          ),
        .i_hp0_arlen   ( w_arlen       ), .i_hp0_arsize  ( 2'b11         ),
        .i_hp0_arburst ( 2'b01         ), .i_hp0_arvalid ( w_arvalid     ),
        .o_hp0_arready ( w_arready     ),
        .o_hp0_rdata   ( w_rdata       ), .o_hp0_rid     (               ),
        .o_hp0_rresp   ( w_rresp       ), .o_hp0_rlast   ( w_rlast       ),
        .o_hp0_rvalid  ( w_rvalid      ), .i_hp0_rready  ( w_rready      ),
        .i_hp0_awaddr  ( w_awaddr      ), .i_hp0_awid    ( 6'd0          ),
        .i_hp0_awlen   ( w_awlen       ), .i_hp0_awsize  ( 2'b11         ),
        .i_hp0_awburst ( 2'b01         ), .i_hp0_awvalid ( w_awvalid     ),
        .o_hp0_awready ( w_awready     ),
        .i_hp0_wdata   ( w_wdata       ), .i_hp0_wid     ( 6'd0          ),
        .i_hp0_wstrb   ( 8'hFF         ), .i_hp0_wlast   ( w_wlast       ),
        .i_hp0_wvalid  ( w_wvalid      ), .o_hp0_wready  ( w_wready      ),
        .o_hp0_bid     (               ), .o_hp0_bresp   ( w_bresp       ),
        .o_hp0_bvalid  ( w_bvalid      ), .i_hp0_bready  ( w_bready      ),
        .i_hp1_araddr  ( w_ram_araddr  ), .i_hp1_arid    ( 6'd0          ),
        .i_hp1_arlen   ( w_ram_arlen   ), .i_hp1_arsize  ( 2'b11         ),
        .i_hp1_arburst ( 2'b01         ), .i_hp1_arvalid ( w_ram_arvalid ),
        .o_hp1_arready ( w_ram_arready ),
        .o_hp1_rdata   ( w_ram_rdata   ), .o_hp1_rid     (               ),
        .o_hp1_rresp   ( w_ram_rresp   ), .o_hp1_rlast   ( w_ram_rlast   ),
        .o_hp1_rvalid  ( w_ram_rvalid  ), .i_hp1_rready  ( w_ram_rready  ),
        .i_hp1_awaddr  ( w_ram_awaddr  ), .i_hp1_awid    ( 6'd0          ),
        .i_hp1_awlen   ( 4'd0          ), .i_hp1_awsize  ( 2'b11         ),
        .i_hp1_awburst ( 2'b01         ), .i_hp1_awvalid ( w_ram_awvalid ),
        .o_hp1_awready ( w_ram_awready ),
        .i_hp1_wdata   ( w_ram_wdata   ), .i_hp1_wid     ( 6'd0          ),
        .i_hp1_wstrb   ( w_ram_wstrb   ), .i_hp1_wlast   ( 1'b1          ),
        .i_hp1_wvalid  ( w_ram_wvalid  ), .o_hp1_wready  ( w_ram_wready  ),
        .o_hp1_bid     (               ), .o_hp1_bresp   ( w_ram_bresp   ),
        .o_hp1_bvalid  ( w_ram_bvalid  ), .i_hp1_bready  ( w_ram_bready  ),
        .o_fclk_resetn ( w_ps_rst_n    ),
        .i_gpio        ( w_mon         ), .o_gpio        ( w_gpio        ));

    //-----------------------------------------------------------------------------------
    // The console
    //-----------------------------------------------------------------------------------
    wire                  w_scl_oen, w_sda_oen;

    s32x_zed_core u_core (
        .i_clk          ( w_clk             ),
        .i_clk_codec    ( w_clk_codec       ),
        .i_clk_100      ( i_clk_100         ),
        .i_locked       ( w_locked          ),
        .i_rst_n        ( r_rst_sr[3]       ),
        .i_ps_rst_n     ( w_ps_rst_n        ),
        .i_btn          ( i_btn             ),
        .i_sw           ( i_sw              ),
        .o_led          ( o_led             ),
        .o_vga_r        ( o_vga_r           ),
        .o_vga_g        ( o_vga_g           ),
        .o_vga_b        ( o_vga_b           ),
        .o_vga_hs       ( o_vga_hs          ),
        .o_vga_vs       ( o_vga_vs          ),
        .o_ac_bclk      ( o_ac_bclk         ),
        .o_ac_lrclk     ( o_ac_lrclk        ),
        .o_ac_sdata     ( o_ac_sdata        ),
        .o_ac_scl_oen   ( w_scl_oen         ),
        .i_ac_scl       ( io_ac_scl         ),
        .o_ac_sda_oen   ( w_sda_oen         ),
        .i_ac_sda       ( io_ac_sda         ),
        .io_usb1_dp     ( io_usb1_dp        ),
        .io_usb1_dn     ( io_usb1_dn        ),
        .io_usb2_dp     ( io_usb2_dp        ),
        .io_usb2_dn     ( io_usb2_dn        ),
        .o_araddr       ( w_araddr          ),
        .o_arvalid      ( w_arvalid         ),
        .i_arready      ( w_arready         ),
        .o_arlen        ( w_arlen           ),
        .i_rdata        ( w_rdata           ),
        .i_rresp        ( w_rresp           ),
        .i_rlast        ( w_rlast           ),
        .i_rvalid       ( w_rvalid          ),
        .o_rready       ( w_rready          ),
        .o_awaddr       ( w_awaddr          ),
        .o_awlen        ( w_awlen           ),
        .o_awvalid      ( w_awvalid         ),
        .i_awready      ( w_awready         ),
        .o_wdata        ( w_wdata           ),
        .o_wlast        ( w_wlast           ),
        .o_wvalid       ( w_wvalid          ),
        .i_wready       ( w_wready          ),
        .i_bresp        ( w_bresp           ),
        .i_bvalid       ( w_bvalid          ),
        .o_bready       ( w_bready          ),
        .o_ram_araddr   ( w_ram_araddr      ),
        .o_ram_arvalid  ( w_ram_arvalid     ),
        .i_ram_arready  ( w_ram_arready     ),
        .o_ram_arlen    ( w_ram_arlen       ),
        .i_ram_rdata    ( w_ram_rdata       ),
        .i_ram_rresp    ( w_ram_rresp       ),
        .i_ram_rlast    ( w_ram_rlast       ),
        .i_ram_rvalid   ( w_ram_rvalid      ),
        .o_ram_rready   ( w_ram_rready      ),
        .o_ram_awaddr   ( w_ram_awaddr      ),
        .o_ram_awvalid  ( w_ram_awvalid     ),
        .i_ram_awready  ( w_ram_awready     ),
        .o_ram_wdata    ( w_ram_wdata       ),
        .o_ram_wstrb    ( w_ram_wstrb       ),
        .o_ram_wvalid   ( w_ram_wvalid      ),
        .i_ram_wready   ( w_ram_wready      ),
        .i_ram_bresp    ( w_ram_bresp       ),
        .i_ram_bvalid   ( w_ram_bvalid      ),
        .o_ram_bready   ( w_ram_bready      ),
        .i_mon_sel      ( w_gpio[0]         ),
        .o_mon          ( w_mon             ),
        .o_sd_cs        ( o_sd_cs           ),
        .o_sd_sclk      ( o_sd_sclk         ),
        .o_sd_mosi      ( o_sd_mosi         ),
        .i_sd_miso      ( i_sd_miso         ),
        .o_run          (                   ),
        .o_no_rom       (                   ),
        .o_sd_loaded    (                   ),
        .o_frame        (                   ),
        .o_snd_l        (                   ),
        .o_snd_r        (                   ),
        .o_halted       (                   ));

    assign io_ac_scl = w_scl_oen ? 1'bz : 1'b0;     // Open drain (board and pin pull-ups)
    assign io_ac_sda = w_sda_oen ? 1'bz : 1'b0;
    assign o_ac_adr0 = 1'b1;
    assign o_ac_adr1 = 1'b1;

`ifdef XILINX_VIVADO
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) u_mclk (     // MCLK = the codec clock
        .C ( w_clk_codec ), .CE ( 1'b1 ), .D1 ( 1'b1 ), .D2 ( 1'b0 ), .R ( 1'b0 ),
        .S ( 1'b0 ), .Q ( o_ac_mclk ));
`else
    assign o_ac_mclk = w_clk_codec;
`endif

endmodule : s32x_zedboard_top
`default_nettype wire
