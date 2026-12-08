//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        usbhost_zedboard.sv
//  Module:      usbhost_zedboard
//  Description:
//      MuseLab/iCESugar PMOD-USBHOST v1.0 in the ZedBoard's JC: a USB 1.1 host in the
//      FPGA fabric for a keyboard, mouse or game pad, with no USB chip. The module
//      has two USB-A sockets wired straight to Pmod pins and a 3.3 V to 5 V boost
//      converter for VBUS; it has no resistors, so the pads' pull-downs (XDC) stand
//      in for the host's 15 kohm pull-downs.
//
//      An MMCM makes 48 MHz from GCLK. Each socket has its own usbh_hid_host, which
//      detects the device, resets and enumerates it and polls its HID report.
//
//      SW7:     port shown on the LEDs: 0 = USB-1 (top socket), 1 = USB-2 (bottom).
//      SW3 = 0: status. LD0 connected, LD1 low speed, LD2 configured, LD3 HID
//               interface found, LD5-LD4 bInterfaceProtocol (01 keyboard, 10 mouse),
//               LD6 toggles on every new report, LD7 heartbeat.
//               With SW6 up instead: the port's failed-transaction count.
//      SW3 = 1: report byte SW2-SW0 of the last report. For a boot keyboard byte 0 is
//               the modifiers and byte 2 the first key code; for a boot mouse byte 0
//               is the buttons and bytes 1-2 the X/Y movement.
//      BTNC:    reset.
//
//  Date:        2026-12-08
//---------------------------------------------------------------------------------------
`default_nettype none
module usbhost_zedboard
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset, active high
    input  wire  [7:0]    i_sw,                 // SW7-SW0
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // PMOD-USBHOST in JC                       // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire           io_usb1_dp,           // JC8: USB-1 D+
    inout  wire           io_usb1_dn,           // JC2: USB-1 D-
    inout  wire           io_usb2_dp,           // JC7: USB-2 D+
    inout  wire           io_usb2_dn            // JC1: USB-2 D-
);

    //-----------------------------------------------------------------------------------
    // Clock: 48 MHz from the 100 MHz GCLK
    //-----------------------------------------------------------------------------------
    wire                  w_clk;                // 48 MHz
    wire                  w_locked;             // MMCM locked
`ifdef XILINX_VIVADO
    wire                  w_fb, w_clk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0  ),
        .CLKFBOUT_MULT_F  ( 9.0   ),            // VCO 900 MHz
        .DIVCLK_DIVIDE    ( 1     ),
        .CLKOUT0_DIVIDE_F ( 18.75 )             // 48.000 MHz
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg ( .I ( w_clk_unbuf ), .O ( w_clk ) );
`else
    // Outside Vivado the input clock is passed through so the file elaborates; the
    // bench (hvl/usbh_hid_host_tb.sv) drives usbh_hid_host at 48 MHz directly.
    assign w_clk    = i_clk_100;
    assign w_locked = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Reset and switches
    //-----------------------------------------------------------------------------------
    logic [1:0]           r_rst_s = 2'b11;      // Reset synchroniser (active high)
    logic [1:0][7:0]      r_sw_s;               // Switch synchroniser
    wire                  w_rst_n = ~r_rst_s[1];
    wire  [7:0]           w_sw    = r_sw_s[1];

    always_ff @(posedge w_clk) begin : RESET_SYNC
        r_rst_s <= {r_rst_s[0], ~w_locked | i_btn_c};
    end : RESET_SYNC

    always_ff @(posedge w_clk) begin : SWITCH_SYNC
        r_sw_s <= {r_sw_s[0], i_sw};
    end : SWITCH_SYNC

    //-----------------------------------------------------------------------------------
    // Two host ports
    //-----------------------------------------------------------------------------------
    wire  [1:0]           w_dp_o, w_dn_o, w_oe; // Pad drive, per port
    wire  [1:0]           w_dp_i, w_dn_i;       // Pad levels, per port
    wire  [1:0]           w_conn, w_ls, w_cfg, w_hid, w_rpt_v;
    wire  [7:0]           w_proto [0:1];
    wire  [7:0]           w_errs  [0:1];
    wire  [63:0]          w_rpt   [0:1];

    assign io_usb1_dp = w_oe[0] ? w_dp_o[0] : 1'bz;
    assign io_usb1_dn = w_oe[0] ? w_dn_o[0] : 1'bz;
    assign io_usb2_dp = w_oe[1] ? w_dp_o[1] : 1'bz;
    assign io_usb2_dn = w_oe[1] ? w_dn_o[1] : 1'bz;
    assign w_dp_i     = {io_usb2_dp, io_usb1_dp};
    assign w_dn_i     = {io_usb2_dn, io_usb1_dn};

    genvar gp;
    generate
        for (gp = 0; gp < 2; gp = gp + 1) begin : GEN_PORT
            usbh_hid_host u_host
            (   //---------------------------------//------------------------------------
                // Ports                           // Direction, width, description
                //---------------------------------//------------------------------------
                .i_clk          ( w_clk         ), // [I][1]  48 MHz
                .i_rst_n        ( w_rst_n       ), // [I][1]  Reset
                .i_dp           ( w_dp_i[gp]    ), // [I][1]  D+ pad
                .i_dn           ( w_dn_i[gp]    ), // [I][1]  D- pad
                .o_dp           ( w_dp_o[gp]    ), // [O][1]  D+ value
                .o_dn           ( w_dn_o[gp]    ), // [O][1]  D- value
                .o_oe           ( w_oe[gp]      ), // [O][1]  Drive
                .o_connected    ( w_conn[gp]    ), // [O][1]  Attached
                .o_low_speed    ( w_ls[gp]      ), // [O][1]  Low speed
                .o_configured   ( w_cfg[gp]     ), // [O][1]  Enumerated
                .o_hid_found    ( w_hid[gp]     ), // [O][1]  HID interface found
                .o_hid_subclass (               ), // [O][8]  Unused
                .o_hid_protocol ( w_proto[gp]   ), // [O][8]  1 keyboard, 2 mouse
                .o_err_count    ( w_errs[gp]    ), // [O][8]  Failures
                .o_state        (               ), // [O][8]  Unused
                .o_report       ( w_rpt[gp]     ), // [O][64] Last report
                .o_report_len   (               ), // [O][7]  Unused
                .o_report_valid ( w_rpt_v[gp]   )); // [O][1] New report
        end : GEN_PORT
    endgenerate

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [1:0]           r_rpt_tog;            // Toggles on each report, per port
    logic [24:0]          r_hb;                 // Heartbeat counter (0.7 s period)
    wire                  w_p = w_sw[7];        // Port shown

    always_ff @(posedge w_clk) begin : REPORT_TOGGLE
        if (!w_rst_n) begin
            r_rpt_tog <= 2'b00;
            r_hb      <= 25'd0;
        end
        else begin
            r_rpt_tog <= r_rpt_tog ^ w_rpt_v;
            r_hb      <= r_hb + 25'd1;
        end
    end : REPORT_TOGGLE

    always_ff @(posedge w_clk) begin : LED_REG
        if (w_sw[3])
            o_led <= w_rpt[w_p][8*w_sw[2:0] +: 8];
        else if (w_sw[6])
            o_led <= w_errs[w_p];
        else
            o_led <= {r_hb[24], r_rpt_tog[w_p], w_proto[w_p][1:0], w_hid[w_p],
                      w_cfg[w_p], w_ls[w_p], w_conn[w_p]};
    end : LED_REG

endmodule : usbhost_zedboard
`default_nettype wire
