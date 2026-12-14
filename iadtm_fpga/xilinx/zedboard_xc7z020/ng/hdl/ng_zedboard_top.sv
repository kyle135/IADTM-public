//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_zedboard_top.sv
//  Module:      ng_zedboard_top
//  Description:
//      The Neo Geo AES on the ZedBoard: ng_zed_core with the clocks, the PS7 (only for its
//      DDR, through S_AXI_HP0) and the codec's MCLK.
//
//      Clocks: one MMCM from GCLK, VCO 100 MHz x 10.875 = 1,087.5 MHz:
//        CLKOUT0 / 11.25 = 96.667 MHz, the DDR side (caches, arbiter, AXI) and VGA out
//        CLKOUT1 / 45    = 24.1667 MHz, the console's master clock and the codec's MCLK
//                          (AES 24.167829 MHz: 48 ppm slow)
//      Resets: BTNC or loss of lock resets ng (master clock); the DDR side is reset only
//      by loss of lock and waits for the PS's FCLK_RESET0_N.
//      The cartridge and system ROM come from an SD card in JA (ng_zed_core), or are written
//      into the DDR by make program (xsdb) before the PL starts.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_zedboard_top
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
    wire                  w_clk, w_fclk, w_locked;
`ifdef XILINX_VIVADO
    wire                  w_fb, w_clk_unbuf, w_fclk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0   ),
        .DIVCLK_DIVIDE    ( 1      ),
        .CLKFBOUT_MULT_F  ( 10.875 ),           // VCO 1,087.5 MHz
        .CLKOUT0_DIVIDE_F ( 11.25  ),           // 96.667 MHz
        .CLKOUT1_DIVIDE   ( 45     )            // 24.1667 MHz
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_fclk_unbuf ), .CLKOUT1 ( w_clk_unbuf ), .LOCKED ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg       ( .I ( w_clk_unbuf  ), .O ( w_clk  ) );
    BUFG u_bufg_fast  ( .I ( w_fclk_unbuf ), .O ( w_fclk ) );
`else
    logic                 r_f = 1'b0, r_c = 1'b0;   // Behavioural clocks for lint
    logic [1:0]           r_div = '0;
    always #5.172 r_f = ~r_f;
    always @(posedge r_f) begin r_div <= r_div + 2'd1; if (r_div[0]) r_c <= ~r_c; end
    assign w_clk    = r_c;
    assign w_fclk   = r_f;
    assign w_locked = 1'b1;
`endif

    logic [3:0]           r_rst_sr;             // BTNC and MMCM lock
    always_ff @(posedge w_clk) begin
        if (i_btn_c || !w_locked) r_rst_sr <= '0;
        else                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
    end

    wire                  w_ps_rst_n;           // The PS has released the PL
    logic [3:0]           r_frst_sr;            // Lock and the PS's release, on the fast clock
    always_ff @(posedge w_fclk) begin
        if (!w_locked || !w_ps_rst_n) r_frst_sr <= '0;
        else                          r_frst_sr <= {r_frst_sr[2:0], 1'b1};
    end

    //-----------------------------------------------------------------------------------
    // The PS: S_AXI_HP0 onto the DDR
    //-----------------------------------------------------------------------------------
    wire  [31:0]          w_araddr;
    wire  [3:0]           w_arlen;
    wire  [1:0]           w_arburst;
    wire                  w_arvalid, w_arready, w_rready, w_rvalid, w_rlast;
    wire  [63:0]          w_rdata;
    wire  [1:0]           w_rresp;
    wire  [31:0]          w_awaddr;
    wire  [3:0]           w_awlen;
    wire  [63:0]          w_wdata;
    wire                  w_awvalid, w_awready, w_wvalid, w_wready, w_wlast, w_bvalid, w_bready;
    wire  [1:0]           w_bresp;

    zedboard_ps7_hp0 u_ps7 (
        .i_aclk    ( w_fclk    ),
        .i_araddr  ( w_araddr  ), .i_arid ( 6'd0 ), .i_arlen ( w_arlen ), .i_arsize ( 2'b11 ),
        .i_arburst ( w_arburst ), .i_arvalid ( w_arvalid ), .o_arready ( w_arready ),
        .o_rdata   ( w_rdata   ), .o_rid  (      ), .o_rresp ( w_rresp ), .o_rlast  ( w_rlast ),
        .o_rvalid  ( w_rvalid  ), .i_rready  ( w_rready  ),
        .i_awaddr  ( w_awaddr  ), .i_awid ( 6'd0 ), .i_awlen ( w_awlen ), .i_awsize ( 2'b11 ),
        .i_awburst ( 2'b01     ), .i_awvalid ( w_awvalid ), .o_awready ( w_awready ),
        .i_wdata   ( w_wdata   ), .i_wid  ( 6'd0 ), .i_wstrb ( 8'hFF   ), .i_wlast  ( w_wlast ),
        .i_wvalid  ( w_wvalid  ), .o_wready  ( w_wready  ),
        .o_bid     (           ), .o_bresp   ( w_bresp   ), .o_bvalid  ( w_bvalid ),
        .i_bready  ( w_bready  ),
        .o_fclk_resetn ( w_ps_rst_n ),
        .i_gpio    ( 64'd0     ), .o_gpio    (           ));

    //-----------------------------------------------------------------------------------
    // The console
    //-----------------------------------------------------------------------------------
    wire                  w_scl_oen, w_sda_oen;

    ng_zed_core u_core (
        .i_clk          ( w_clk             ),
        .i_fclk         ( w_fclk            ),
        .i_clk_100      ( i_clk_100         ),
        .i_locked       ( w_locked          ),
        .i_rst_n        ( r_rst_sr[3]       ),
        .i_frst_n       ( r_frst_sr[3]      ),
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
        .o_arlen        ( w_arlen           ),
        .o_arburst      ( w_arburst         ),
        .o_arvalid      ( w_arvalid         ),
        .i_arready      ( w_arready         ),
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
        .o_sd_cs        ( o_sd_cs           ),
        .o_sd_sclk      ( o_sd_sclk         ),
        .o_sd_mosi      ( o_sd_mosi         ),
        .i_sd_miso      ( i_sd_miso         ),
        .o_run          (                   ),
        .o_no_rom       (                   ),
        .o_sd_loaded    (                   ),
        .o_frame        (                   ),
        .o_vga_de       (                   ),
        .o_spr_late     (                   ),
        .o_fix_late     (                   ),
        .o_snd_l        (                   ),
        .o_snd_r        (                   ),
        .o_halted       (                   ));

    assign io_ac_scl = w_scl_oen ? 1'bz : 1'b0;     // Open drain (board and pin pull-ups)
    assign io_ac_sda = w_sda_oen ? 1'bz : 1'b0;
    assign o_ac_adr0 = 1'b1;
    assign o_ac_adr1 = 1'b1;

`ifdef XILINX_VIVADO
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) u_mclk (     // MCLK = the master clock
        .C ( w_clk       ), .CE ( 1'b1 ), .D1 ( 1'b1 ), .D2 ( 1'b0 ), .R ( 1'b0 ),
        .S ( 1'b0 ), .Q ( o_ac_mclk ));
`else
    assign o_ac_mclk = w_clk;
`endif

endmodule : ng_zedboard_top
`default_nettype wire
