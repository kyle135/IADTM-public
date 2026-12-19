//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_fit.sv
//  Module:      s32x_fit, s32x_fit_sh2
//  Description:
//      32X Gate 0 fit trial (doc/S32X_SCOPE.md), for `make s32x_fit` only, out of
//      context. Not a 32X: it holds the parts that exist already and the 32X's largest
//      memories, to measure whether they fit the XC7Z020 together and meet timing:
//
//        u_core   md_zed_core, the whole Mega Drive board core as it ships
//        u_sh2    two hit_sh2 on ss_cbus; the clock enable, the interrupt levels, the
//                 frame buffers (2 x 128 KB of block RAM, one drawn and one shown) and a
//                 port for the memories that go to the DDR
//
//      MD_ONLY leaves u_sh2 out: the baseline for the same flow.
//
//      The SH-2s run at 3/7 of the master clock (23.011 MHz): i_ce on clocks 0, 2 and 4
//      of every 7, so never on two clocks in a row (the Saturn's decision D7), and their
//      paths have two clocks in s32x_fit_sh2.xdc. SH2_CLK instead gives u_sh2 its own
//      23.011 MHz clock with i_ce always on, so an SH-2 path has 43.5 ns and not 37.2;
//      u_sh2's crossings to the master clock are ports here, so they are not timed.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_fit_sh2
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock, 53.693175 MHz
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Requests                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_irq,                // {V, H, CMD, PWM}
    input  wire  [1:0]    i_dreq,               // {PWM, FIFO}
    //------------------------------------------//---------------------------------------
    // Memories in the DDR (ROM, SDRAM)         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,
    output logic [26:0]   o_mem_adr,
    output logic          o_mem_we,
    output logic [3:0]    o_mem_be,
    output logic [31:0]   o_mem_wdat,
    input  wire           i_mem_ready,
    input  wire  [31:0]   i_mem_rdat,
    //------------------------------------------//---------------------------------------
    // Scan-out of the shown frame buffer       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_fs,                 // Bank shown
    input  wire  [16:2]   i_scan_adr,
    output logic [31:0]   o_scan_dat
);
    // Clock enable: 3 of every 7 clocks, 2, 2 and 3 apart
    logic [2:0]  r_div;
    logic        r_ce;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_div <= '0; r_ce <= 1'b0;
        end else begin
            r_div <= (r_div == 3'd6) ? 3'd0 : r_div + 3'd1;
`ifdef SH2_CLK
            r_ce  <= 1'b1;                      // i_clk is the SH-2 clock itself
`else
            r_ce  <= (r_div == 3'd0) || (r_div == 3'd2) || (r_div == 3'd4);
`endif
        end
    end

    // Inputs of the SH-2s change on enabled clocks only
    logic        r_m_rst_n, r_s_rst_n;
    logic [3:0]  r_irq, r_mask_m, r_mask_s;
    logic [3:0]  r_irl_m, r_irl_s;
    logic [1:0]  r_dreq;
    function automatic logic [3:0] level(input logic [3:0] f);
        if (f[3]) return 4'd12;                 // V blank
        if (f[2]) return 4'd10;                 // H blank
        if (f[1]) return 4'd8;                  // Command
        if (f[0]) return 4'd6;                  // PWM
        return 4'd0;
    endfunction
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_m_rst_n <= 1'b0; r_s_rst_n <= 1'b0;
            r_irq <= '0; r_irl_m <= '0; r_irl_s <= '0; r_dreq <= '0;
        end else if (r_ce) begin
            r_m_rst_n <= 1'b1; r_s_rst_n <= 1'b1;
            r_irq     <= i_irq;
            r_irl_m   <= level(r_irq & r_mask_m);
            r_irl_s   <= level(r_irq & r_mask_s);
            r_dreq    <= i_dreq;
        end
    end

    // The SH-2s and their bus
    logic [2:0]  w_req, w_we, w_burst, w_ready;
    logic [26:0] w_adr  [3];
    logic [3:0]  w_be   [3];
    logic [31:0] w_wdat [3];
    logic [31:0] w_rdat;
    assign w_req[0] = 1'b0;  assign w_we[0] = 1'b0;  assign w_burst[0] = 1'b0;
    assign w_adr[0] = '0;    assign w_be[0] = '0;    assign w_wdat[0]  = '0;

    hit_sh2 #( .MASTER ( 1'b1 ) ) u_sh2_master (
        .i_clk        ( i_clk      ), .i_ce         ( r_ce       ),
        .i_rst_n      ( r_m_rst_n  ),
        .o_bus_req    ( w_req[1]   ), .o_bus_adr    ( w_adr[1]   ),
        .o_bus_we     ( w_we[1]    ), .o_bus_be     ( w_be[1]    ),
        .o_bus_wdat   ( w_wdat[1]  ), .o_bus_burst  ( w_burst[1] ),
        .i_bus_ready  ( w_ready[1] ), .i_bus_rdat   ( w_rdat     ),
        .i_irl        ( r_irl_m    ), .o_iack       (            ),
        .o_iack_lvl   (            ), .i_ivec_ready ( 1'b1       ),
        .i_ivec       ( 8'd0       ), .i_nmi        ( 1'b1       ),
        .i_fti        ( 1'b1       ), .i_dreq       ( r_dreq     ),
        .o_pc         (            ), .o_retire     (            ));

    hit_sh2 #( .MASTER ( 1'b0 ) ) u_sh2_slave (
        .i_clk        ( i_clk      ), .i_ce         ( r_ce       ),
        .i_rst_n      ( r_s_rst_n  ),
        .o_bus_req    ( w_req[2]   ), .o_bus_adr    ( w_adr[2]   ),
        .o_bus_we     ( w_we[2]    ), .o_bus_be     ( w_be[2]    ),
        .o_bus_wdat   ( w_wdat[2]  ), .o_bus_burst  ( w_burst[2] ),
        .i_bus_ready  ( w_ready[2] ), .i_bus_rdat   ( w_rdat     ),
        .i_irl        ( r_irl_s    ), .o_iack       (            ),
        .o_iack_lvl   (            ), .i_ivec_ready ( 1'b1       ),
        .i_ivec       ( 8'd0       ), .i_nmi        ( 1'b1       ),
        .i_fti        ( 1'b1       ), .i_dreq       ( r_dreq     ),
        .o_pc         (            ), .o_retire     (            ));

    logic        w_dreq, w_dwe, r_dready;
    logic [26:0] w_dadr;
    logic [3:0]  w_dbe;
    logic [31:0] w_dwdat, r_drdat;
    logic [1:0]  w_owner;
    ss_cbus u_cbus (
        .i_clk     ( i_clk    ), .i_ce     ( r_ce    ), .i_rst_n   ( i_rst_n ),
        .i_m_req   ( w_req    ), .i_m_adr  ( w_adr   ), .i_m_we    ( w_we    ),
        .i_m_be    ( w_be     ), .i_m_wdat ( w_wdat  ), .i_m_burst ( w_burst ),
        .i_m_off   ( 3'b000   ), .o_m_ready( w_ready ), .o_m_rdat  ( w_rdat  ),
        .o_req     ( w_dreq   ), .o_adr    ( w_dadr  ), .o_we      ( w_dwe   ),
        .o_be      ( w_dbe    ), .o_wdat   ( w_dwdat ), .o_owner   ( w_owner ),
        .i_ready   ( r_dready ), .i_rdat   ( r_drdat ));

    // Devices: CS2 the frame buffer, H'4000 the registers, the rest the DDR port
    wire         w_fb  = (w_dadr[26:25] == 2'b10);
    wire         w_reg = (w_dadr[26:25] == 2'b00) && w_dadr[14];
    wire         w_mem = !w_fb && !w_reg;
    logic [1:0]  r_st;
    (* ram_style = "block" *) logic [31:0] m_fb0 [0:32767];
    (* ram_style = "block" *) logic [31:0] m_fb1 [0:32767];
    logic [31:0] r_fb0, r_fb1;
    logic        r_fs_q;
    logic [16:2] r_a0, r_a1;
    logic [3:0]  r_we0, r_we1;
    logic [31:0] r_fwd;
    wire  [3:0]  w_fbwe = (w_dreq && w_fb && w_dwe && (r_st == 2'd0)) ? w_dbe : 4'd0;

    always_ff @(posedge i_clk) begin
        r_a0   <= i_fs ? w_dadr[16:2] : i_scan_adr;
        r_a1   <= i_fs ? i_scan_adr   : w_dadr[16:2];
        r_we0  <= i_fs ? w_fbwe : 4'd0;
        r_we1  <= i_fs ? 4'd0   : w_fbwe;
        r_fwd  <= w_dwdat;
        r_fs_q <= i_fs;
        o_scan_dat <= r_fs_q ? r_fb1 : r_fb0;
    end
    always_ff @(posedge i_clk) begin
        for (int b = 0; b < 4; b++) if (r_we0[b]) m_fb0[r_a0][8*b +: 8] <= r_fwd[8*b +: 8];
        r_fb0 <= m_fb0[r_a0];
    end
    always_ff @(posedge i_clk) begin
        for (int b = 0; b < 4; b++) if (r_we1[b]) m_fb1[r_a1][8*b +: 8] <= r_fwd[8*b +: 8];
        r_fb1 <= m_fb1[r_a1];
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_st <= '0; r_dready <= 1'b0; r_drdat <= '0;
            r_mask_m <= '0; r_mask_s <= '0;
        end else begin
            r_dready <= 1'b0;
            if (!w_dreq || r_dready) r_st <= 2'd0;
            else if (w_mem) begin
                r_dready <= i_mem_ready;
                r_drdat  <= i_mem_rdat;
            end else begin
                r_st <= r_st + 2'd1;
                if (r_st == 2'd2) begin
                    r_dready <= 1'b1;
                    r_drdat  <= w_reg ? {24'd0, r_mask_m, r_mask_s} : (r_fs_q ? r_fb0 : r_fb1);
                    if (w_reg && w_dwe) begin
                        if (w_owner == 2'd1) r_mask_m <= w_dwdat[3:0];
                        else                 r_mask_s <= w_dwdat[3:0];
                    end
                end
            end
        end
    end
    assign o_mem_req  = w_dreq && w_mem && !r_dready;
    assign o_mem_adr  = w_dadr;
    assign o_mem_we   = w_dwe;
    assign o_mem_be   = w_dbe;
    assign o_mem_wdat = w_dwdat;
endmodule

module s32x_fit
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_p,              // Master clock, 53.693175 MHz
    input  wire           i_clk_codec_p,        // Half of it, in phase
    input  wire           i_clk_100_p,          // 100 MHz
    input  wire           i_clk_sh2_p,          // 3/7 of the master clock (SH2_CLK only)
    input  wire           i_locked,
    input  wire           i_rst_n,
    input  wire           i_ps_rst_n,
    //------------------------------------------//---------------------------------------
    // md_zed_core's board pins and AXI port    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_btn,
    input  wire  [7:0]    i_sw,
    output logic [7:0]    o_led,
    output logic [11:0]   o_vga,
    output logic          o_vga_hs, o_vga_vs,
    output wire           o_ac_bclk, o_ac_lrclk, o_ac_sdata, o_ac_scl_oen, o_ac_sda_oen,
    input  wire           i_ac_scl, i_ac_sda,
    inout  wire           io_usb1_dp, io_usb1_dn, io_usb2_dp, io_usb2_dn,
    output wire           o_sd_cs, o_sd_sclk, o_sd_mosi,
    input  wire           i_sd_miso,
    output logic [31:0]   o_araddr,
    output logic          o_arvalid,
    input  wire           i_arready,
    output logic [3:0]    o_arlen,
    input  wire  [63:0]   i_rdata,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast, i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic [3:0]    o_awlen,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic          o_wlast, o_wvalid,
    input  wire           i_wready,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready,
    //------------------------------------------//---------------------------------------
    // s32x_fit_sh2's memory and scan ports     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_irq,
    input  wire  [1:0]    i_dreq,
    output logic          o_mem_req,
    output logic [26:0]   o_mem_adr,
    output logic          o_mem_we,
    output logic [3:0]    o_mem_be,
    output logic [31:0]   o_mem_wdat,
    input  wire           i_mem_ready,
    input  wire  [31:0]   i_mem_rdat,
    input  wire           i_fs,
    input  wire  [16:2]   i_scan_adr,
    output logic [31:0]   o_scan_dat
);
    wire w_clk, w_clk_codec, w_clk_100, w_clk_sh2;
`ifdef SH2_CLK
    BUFG u_bufg_sh2   ( .I ( i_clk_sh2_p   ), .O ( w_clk_sh2   ) );
`else
    assign w_clk_sh2 = w_clk;
`endif
    BUFG u_bufg       ( .I ( i_clk_p       ), .O ( w_clk       ) );
    BUFG u_bufg_codec ( .I ( i_clk_codec_p ), .O ( w_clk_codec ) );
    BUFG u_bufg_100   ( .I ( i_clk_100_p   ), .O ( w_clk_100   ) );

    md_zed_core u_core (
        .i_clk        ( w_clk        ), .i_clk_codec ( w_clk_codec  ),
        .i_clk_100    ( w_clk_100    ), .i_locked    ( i_locked     ),
        .i_rst_n      ( i_rst_n      ), .i_ps_rst_n  ( i_ps_rst_n   ),
        .i_btn        ( i_btn        ), .i_sw        ( i_sw         ),
        .o_led        ( o_led        ),
        .o_vga_r      ( o_vga[11:8]  ), .o_vga_g     ( o_vga[7:4]   ),
        .o_vga_b      ( o_vga[3:0]   ), .o_vga_hs    ( o_vga_hs     ),
        .o_vga_vs     ( o_vga_vs     ),
        .o_ac_bclk    ( o_ac_bclk    ), .o_ac_lrclk  ( o_ac_lrclk   ),
        .o_ac_sdata   ( o_ac_sdata   ), .o_ac_scl_oen( o_ac_scl_oen ),
        .i_ac_scl     ( i_ac_scl     ), .o_ac_sda_oen( o_ac_sda_oen ),
        .i_ac_sda     ( i_ac_sda     ),
        .io_usb1_dp   ( io_usb1_dp   ), .io_usb1_dn  ( io_usb1_dn   ),
        .io_usb2_dp   ( io_usb2_dp   ), .io_usb2_dn  ( io_usb2_dn   ),
        .o_sd_cs      ( o_sd_cs      ), .o_sd_sclk   ( o_sd_sclk    ),
        .o_sd_mosi    ( o_sd_mosi    ), .i_sd_miso   ( i_sd_miso    ),
        .o_araddr     ( o_araddr     ), .o_arvalid   ( o_arvalid    ),
        .i_arready    ( i_arready    ), .o_arlen     ( o_arlen      ),
        .i_rdata      ( i_rdata      ), .i_rresp     ( i_rresp      ),
        .i_rlast      ( i_rlast      ), .i_rvalid    ( i_rvalid     ),
        .o_rready     ( o_rready     ), .o_awaddr    ( o_awaddr     ),
        .o_awlen      ( o_awlen      ), .o_awvalid   ( o_awvalid    ),
        .i_awready    ( i_awready    ), .o_wdata     ( o_wdata      ),
        .o_wlast      ( o_wlast      ), .o_wvalid    ( o_wvalid     ),
        .i_wready     ( i_wready     ), .i_bresp     ( i_bresp      ),
        .i_bvalid     ( i_bvalid     ), .o_bready    ( o_bready     ),
        .o_run        (              ), .o_no_rom    (              ),
        .o_sd_loaded  (              ), .o_frame     (              ),
        .o_snd_l      (              ), .o_snd_r     (              ),
        .o_halted     (              ));

`ifdef MD_ONLY
    assign o_mem_req = 1'b0; assign o_mem_adr = '0;  assign o_mem_we   = 1'b0;
    assign o_mem_be  = '0;   assign o_mem_wdat = '0; assign o_scan_dat = '0;
`else
    s32x_fit_sh2 u_sh2 (
        .i_clk       ( w_clk_sh2   ), .i_rst_n    ( i_rst_n    ),
        .i_irq       ( i_irq       ), .i_dreq     ( i_dreq     ),
        .o_mem_req   ( o_mem_req   ), .o_mem_adr  ( o_mem_adr  ),
        .o_mem_we    ( o_mem_we    ), .o_mem_be   ( o_mem_be   ),
        .o_mem_wdat  ( o_mem_wdat  ), .i_mem_ready( i_mem_ready),
        .i_mem_rdat  ( i_mem_rdat  ), .i_fs       ( i_fs       ),
        .i_scan_adr  ( i_scan_adr  ), .o_scan_dat ( o_scan_dat ));
`endif
endmodule
`default_nettype wire
