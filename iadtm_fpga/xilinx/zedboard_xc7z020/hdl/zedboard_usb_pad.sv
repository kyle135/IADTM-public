//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        zedboard_usb_pad.sv
//  Module:      zedboard_usb_pad
//  Description:
//      An SNES-style or XInput (Xbox 360 style) USB controller as a game pad for the ZedBoard's consoles: two
//      usbh_hid_host ports (iadtm_ip units/peripheral/pmod/iCESugar_usbhost) on the
//      iCESugar PMOD-USBHOST in JC, their reports decoded to twelve buttons per socket
//      in the console's clock domain.
//
//      An MMCM makes the USB host's 48 MHz from GCLK. The host runs from the MMCM's lock,
//      not from the console's reset, so resetting the console does not unplug the pad.
//
//      Report (8 bytes, measured 2026-12-09; 7F 7F 00 80 80 0F 00 00 at rest):
//        byte 0  00 Left, FF Right        byte 1  00 Up, FF Down
//        byte 5  bit 7 Y, 6 B, 5 A, 4 X; bits 3-0 always 1111
//        byte 6  bit 5 Start, 4 Select, 1 R, 0 L
//
//      XInput report (20 bytes, starts 00 14; first seen on an izdtech AD-T408,
//      2026-12-20), buttons by position, so the bottom face button is B:
//        byte 2  bit 0 Up, 1 Down, 2 Left, 3 Right, 4 Start, 5 Back (Select)
//        byte 3  bit 0 LB (L), 1 RB (R), 4 A (bottom: B), 5 B (right: A),
//                6 X (left: Y), 7 Y (top: X)
//      Triggers and sticks are not used.
//
//      Any other report (another kind of device) is ignored.
//      Unplugging releases every button.
//
//      o_p1 and o_p2 are the same pads by player, for a console with two ports: a single
//      controller is player 1 in either socket; with two, the top socket is player 1 and
//      the bottom one player 2.
//
//  Date:        2026-12-09
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_usb_pad
#(  //------------------------------------------//---------------------------------------
    // Parameters (the host's; the bench shortens them)
    //------------------------------------------//---------------------------------------
    parameter int         MS_CYCLES   = 48_000, // 48 MHz clocks per 1 ms frame
    parameter int         CONNECT_MS  = 100,    // Pull-up must hold this long
    parameter int         RESET_MS    = 20,     // Bus reset length
    parameter int         RECOVER_MS  = 20,     // SOFs before the first request
    parameter int         POLL_MAX_MS = 8,      // Longest interval between polls
    parameter int         CLK_IN_MHZ  = 100     // i_clk_100: 100, or 50 (the XC7K325T board)
)  (//------------------------------------------//---------------------------------------
    // Clocks                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // CLK_IN_MHZ from the board (48 MHz outside Vivado)
    input  wire           i_clk,                // The console's clock, for the outputs
    //------------------------------------------//---------------------------------------
    // PMOD-USBHOST in JC                       // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire           io_usb1_dp,           // JC2: USB-1 (top socket) D+
    inout  wire           io_usb1_dn,           // JC8: USB-1 D-
    inout  wire           io_usb2_dp,           // JC1: USB-2 (bottom socket) D+
    inout  wire           io_usb2_dn,           // JC7: USB-2 D-
    //------------------------------------------//---------------------------------------
    // Pads (i_clk, pressed = 1)                // Descriptions
    //------------------------------------------//---------------------------------------
    // {Start, Select, R, L, X, Y, A, B, Right, Left, Down, Up}
    output wire  [11:0]   o_pad1,               // Top socket
    output wire  [11:0]   o_pad2,               // Bottom socket
    output wire  [1:0]    o_present,            // A controller is set up, per socket
    output wire  [11:0]   o_p1,                 // Player 1's buttons
    output wire  [11:0]   o_p2,                 // Player 2's: 0 unless o_two
    output wire           o_two                 // Two controllers
);

    //-----------------------------------------------------------------------------------
    // 48 MHz for the USB host
    //-----------------------------------------------------------------------------------
    wire                  w_clk48, w_locked;
`ifdef XILINX_VIVADO
    // The GCLK pin reaches one MMCM directly, and the console has it: this one is fed
    // through a global buffer.
    wire                  w_clk_100, w_fb, w_clk_unbuf;
    BUFG u_bufg_100 ( .I ( i_clk_100 ), .O ( w_clk_100 ) );
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( (CLK_IN_MHZ == 50) ? 20.0 : 10.0 ),
        .CLKFBOUT_MULT_F  ( (CLK_IN_MHZ == 50) ? 18.0 : 9.0  ),   // VCO 900 MHz
        .DIVCLK_DIVIDE    ( 1     ),
        .CLKOUT0_DIVIDE_F ( 18.75 )             // 48.000 MHz
    ) u_mmcm_usb (
        .CLKIN1   ( w_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg_usb ( .I ( w_clk_unbuf ), .O ( w_clk48 ) );
`else
    assign w_clk48  = i_clk_100;                // The bench drives 48 MHz here
    assign w_locked = 1'b1;
`endif

    logic [3:0]           r_rst_sr = 4'd0;      // Reset, released 4 clocks after lock
    wire                  w_rst_n = r_rst_sr[3];

    always_ff @(posedge w_clk48) begin : USB_RESET
        if (!w_locked) r_rst_sr <= 4'd0;
        else           r_rst_sr <= {r_rst_sr[2:0], 1'b1};
    end : USB_RESET

    //-----------------------------------------------------------------------------------
    // Two host ports and their report decoders
    //-----------------------------------------------------------------------------------
    wire  [1:0]           w_dp_o, w_dn_o, w_oe, w_dp_i, w_dn_i, w_cfg, w_hid, w_valid;
    wire  [63:0]          w_rpt     [0:1];
    wire  [6:0]           w_rpt_len [0:1];
    logic [1:0][11:0]     r_btn = '0;              // Buttons, 48 MHz domain
    logic [1:0]           r_ready = '0;            // Set up, with a HID endpoint

    assign io_usb1_dp = w_oe[0] ? w_dp_o[0] : 1'bz;
    assign io_usb1_dn = w_oe[0] ? w_dn_o[0] : 1'bz;
    assign io_usb2_dp = w_oe[1] ? w_dp_o[1] : 1'bz;
    assign io_usb2_dn = w_oe[1] ? w_dn_o[1] : 1'bz;
    assign w_dp_i     = {io_usb2_dp, io_usb1_dp};
    assign w_dn_i     = {io_usb2_dn, io_usb1_dn};

    genvar gp;
    generate
        for (gp = 0; gp < 2; gp = gp + 1) begin : GEN_PORT
            usbh_hid_host #(
                .MS_CYCLES      ( MS_CYCLES     ),
                .CONNECT_MS     ( CONNECT_MS    ),
                .RESET_MS       ( RESET_MS      ),
                .RECOVER_MS     ( RECOVER_MS    ),
                .POLL_MAX_MS    ( POLL_MAX_MS   )
            ) u_host (
                .i_clk          ( w_clk48       ),
                .i_rst_n        ( w_rst_n       ),
                .i_dp           ( w_dp_i[gp]    ),
                .i_dn           ( w_dn_i[gp]    ),
                .o_dp           ( w_dp_o[gp]    ),
                .o_dn           ( w_dn_o[gp]    ),
                .o_oe           ( w_oe[gp]      ),
                .o_connected    (               ),
                .o_low_speed    (               ),
                .o_configured   ( w_cfg[gp]     ),
                .o_hid_found    ( w_hid[gp]     ),
                .o_hid_subclass (               ),
                .o_hid_protocol (               ),
                .o_err_count    (               ),
                .o_state        (               ),
                .o_report       ( w_rpt[gp]     ),
                .o_report_len   ( w_rpt_len[gp] ),
                .o_report_valid ( w_valid[gp]   ));

            wire  [7:0]   w_x  = w_rpt[gp][7:0];
            wire  [7:0]   w_y  = w_rpt[gp][15:8];
            wire  [7:0]   w_b5 = w_rpt[gp][47:40];
            wire  [7:0]   w_b6 = w_rpt[gp][55:48];
            wire  [7:0]   w_x2 = w_rpt[gp][23:16];  // XInput buttons
            wire  [7:0]   w_x3 = w_rpt[gp][31:24];
            wire          w_xin = w_rpt_len[gp] == 7'd20 && w_rpt[gp][15:0] == 16'h1400;

            always_ff @(posedge w_clk48) begin : DECODE
                r_ready[gp] <= w_cfg[gp] && w_hid[gp];
                if (!w_cfg[gp]) begin
                    r_btn[gp] <= 12'd0;
                end
                else if (w_valid[gp] && w_rpt_len[gp] == 7'd8 && w_b5[3:0] == 4'hF) begin
                    r_btn[gp] <= {w_b6[5], w_b6[4], w_b6[1], w_b6[0],      // Start Select R L
                                  w_b5[4], w_b5[7], w_b5[5], w_b5[6],      // X Y A B
                                  w_x[7:6] == 2'b11, w_x[7:6] == 2'b00,    // Right Left
                                  w_y[7:6] == 2'b11, w_y[7:6] == 2'b00};   // Down Up
                end
                else if (w_valid[gp] && w_xin) begin
                    r_btn[gp] <= {w_x2[4], w_x2[5], w_x3[1], w_x3[0],      // Start Select R L
                                  w_x3[7], w_x3[6], w_x3[5], w_x3[4],      // X Y A B
                                  w_x2[3], w_x2[2], w_x2[1], w_x2[0]};     // Right Left Down Up
                end
            end : DECODE
        end : GEN_PORT
    endgenerate

    //-----------------------------------------------------------------------------------
    // Into the console's clock: every bit is an independent level that changes at most
    // once a poll (8 ms), so two flops a bit are enough
    //-----------------------------------------------------------------------------------
    (* ASYNC_REG = "TRUE" *) logic [25:0] r_meta = 26'd0;
    (* ASYNC_REG = "TRUE" *) logic [25:0] r_sync = 26'd0;

    always_ff @(posedge i_clk) begin : TO_CONSOLE
        r_meta <= {r_ready, r_btn};
        r_sync <= r_meta;
    end : TO_CONSOLE

    assign {o_present, o_pad2, o_pad1} = r_sync;
    assign o_two = &o_present;
    assign o_p1  = o_present[0] ? o_pad1 : o_pad2;
    assign o_p2  = o_two ? o_pad2 : 12'd0;

endmodule : zedboard_usb_pad
`default_nettype wire
