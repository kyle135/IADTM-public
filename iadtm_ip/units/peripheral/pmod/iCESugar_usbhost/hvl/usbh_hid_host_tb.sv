//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        usbh_hid_host_tb.sv
//  Module:      usbh_hid_host_tb
//  Description:
//      Self-checking bench for usbh_hid_host (usbh_phy, usbh_xact) with two ports,
//      each wired to a behavioural device (usb_hid_dev_model) over a D+/D- pair with
//      weak pull-downs, as the PMOD-USBHOST and the pads' pull-downs give on the board.
//
//        Port A: low-speed boot keyboard, bMaxPacketSize0 8, endpoint 0x81. The first
//                IN of every control data stage is NAKed, and the first report comes
//                once with a bad CRC16 (the host must drop it and take the resend).
//        Port B: full-speed boot mouse, bMaxPacketSize0 64, a vendor interface (with
//                its own interrupt endpoint 0x82) before the HID interface, whose
//                endpoint is 0x83. SET_PROTOCOL is STALLed (the host must carry on).
//
//      Checks: both ports enumerate; speed, HID protocol and subclass found; the
//      devices see exactly GET_DESCRIPTOR(device, 8), SET_ADDRESS(1),
//      GET_DESCRIPTOR(configuration, 64), SET_CONFIGURATION(1), SET_PROTOCOL(boot) and
//      end at address 1, configuration 1; queued reports arrive once each, in order,
//      with their lengths; polls go to the right endpoint; the error counts are 1
//      (port A, the bad CRC) and 0 (port B); unplugging port B is seen.
//
//      The millisecond is shortened to 0.5 ms (MS_CYCLES) and the connect, reset and
//      recovery times to two of those, to keep the run short.
//
//  Date:        2026-12-08
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module usbh_hid_host_tb;

    localparam int MS = 24_000;                 // Clocks per (shortened) millisecond

    //-----------------------------------------------------------------------------------
    // Clock and reset
    //-----------------------------------------------------------------------------------
    logic clk = 1'b0, rst_n = 1'b0;
    always #(1000.0 / 96.0) clk = ~clk;         // 48 MHz

    //-----------------------------------------------------------------------------------
    // Port A: low-speed keyboard
    //-----------------------------------------------------------------------------------
    wire        a_dp, a_dn, a_dp_o, a_dn_o, a_oe;
    logic       a_attach = 1'b0;
    wire        a_conn, a_ls, a_cfg, a_hid, a_rv;
    wire [7:0]  a_sub, a_proto, a_errs, a_state;
    wire [63:0] a_rpt;
    wire [6:0]  a_rlen;

    assign a_dp = a_oe ? a_dp_o : 1'bz;
    assign a_dn = a_oe ? a_dn_o : 1'bz;
    assign (highz1, weak0) a_dp = 1'b0;         // Pad pull-downs
    assign (highz1, weak0) a_dn = 1'b0;

    usbh_hid_host #(
        .MS_CYCLES ( MS ), .CONNECT_MS ( 2 ), .RESET_MS ( 2 ), .RECOVER_MS ( 2 ),
        .POLL_MAX_MS ( 2 ), .DISC_CYCLES ( 480 ), .MAX_RETRY ( 8 )
    ) u_host_a (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_dp ( a_dp ), .i_dn ( a_dn ), .o_dp ( a_dp_o ), .o_dn ( a_dn_o ), .o_oe ( a_oe ),
        .o_connected ( a_conn ), .o_low_speed ( a_ls ), .o_configured ( a_cfg ),
        .o_hid_found ( a_hid ), .o_hid_subclass ( a_sub ), .o_hid_protocol ( a_proto ),
        .o_err_count ( a_errs ), .o_state ( a_state ),
        .o_report ( a_rpt ), .o_report_len ( a_rlen ), .o_report_valid ( a_rv ));

    usb_hid_dev_model #(
        .LS ( 1'b1 ), .MPS0 ( 8 ), .HID_PROTOCOL ( 1 ), .VENDOR_IF_FIRST ( 1'b0 ),
        .HID_EP ( 1 ), .RPT_LEN ( 8 ), .STALL_SETPROTO ( 1'b0 ),
        .NAK_FIRST_DATA ( 1'b1 ), .CORRUPT_FIRST_RPT ( 1'b1 )
    ) u_dev_a ( .i_attach ( a_attach ), .dp ( a_dp ), .dn ( a_dn ));

    //-----------------------------------------------------------------------------------
    // Port B: full-speed mouse
    //-----------------------------------------------------------------------------------
    wire        b_dp, b_dn, b_dp_o, b_dn_o, b_oe;
    logic       b_attach = 1'b0;
    wire        b_conn, b_ls, b_cfg, b_hid, b_rv;
    wire [7:0]  b_sub, b_proto, b_errs, b_state;
    wire [63:0] b_rpt;
    wire [6:0]  b_rlen;

    assign b_dp = b_oe ? b_dp_o : 1'bz;
    assign b_dn = b_oe ? b_dn_o : 1'bz;
    assign (highz1, weak0) b_dp = 1'b0;
    assign (highz1, weak0) b_dn = 1'b0;

    usbh_hid_host #(
        .MS_CYCLES ( MS ), .CONNECT_MS ( 2 ), .RESET_MS ( 2 ), .RECOVER_MS ( 2 ),
        .POLL_MAX_MS ( 2 ), .DISC_CYCLES ( 480 ), .MAX_RETRY ( 8 )
    ) u_host_b (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_dp ( b_dp ), .i_dn ( b_dn ), .o_dp ( b_dp_o ), .o_dn ( b_dn_o ), .o_oe ( b_oe ),
        .o_connected ( b_conn ), .o_low_speed ( b_ls ), .o_configured ( b_cfg ),
        .o_hid_found ( b_hid ), .o_hid_subclass ( b_sub ), .o_hid_protocol ( b_proto ),
        .o_err_count ( b_errs ), .o_state ( b_state ),
        .o_report ( b_rpt ), .o_report_len ( b_rlen ), .o_report_valid ( b_rv ));

    usb_hid_dev_model #(
        .LS ( 1'b0 ), .MPS0 ( 64 ), .HID_PROTOCOL ( 2 ), .VENDOR_IF_FIRST ( 1'b1 ),
        .HID_EP ( 3 ), .RPT_LEN ( 4 ), .STALL_SETPROTO ( 1'b1 ),
        .NAK_FIRST_DATA ( 1'b0 ), .CORRUPT_FIRST_RPT ( 1'b0 )
    ) u_dev_b ( .i_attach ( b_attach ), .dp ( b_dp ), .dn ( b_dn ));

    //-----------------------------------------------------------------------------------
    // Port C: full-speed XInput pad (the AD-T408's descriptors)
    //-----------------------------------------------------------------------------------
    wire        c_dp, c_dn, c_dp_o, c_dn_o, c_oe;
    logic       c_attach = 1'b0;
    wire        c_conn, c_ls, c_cfg, c_hid, c_rv;
    wire [7:0]  c_sub, c_proto, c_errs, c_state;
    wire [63:0] c_rpt;
    wire [6:0]  c_rlen;

    assign c_dp = c_oe ? c_dp_o : 1'bz;
    assign c_dn = c_oe ? c_dn_o : 1'bz;
    assign (highz1, weak0) c_dp = 1'b0;
    assign (highz1, weak0) c_dn = 1'b0;

    usbh_hid_host #(
        .MS_CYCLES ( MS ), .CONNECT_MS ( 2 ), .RESET_MS ( 2 ), .RECOVER_MS ( 2 ),
        .POLL_MAX_MS ( 2 ), .DISC_CYCLES ( 480 ), .MAX_RETRY ( 8 )
    ) u_host_c (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_dp ( c_dp ), .i_dn ( c_dn ), .o_dp ( c_dp_o ), .o_dn ( c_dn_o ), .o_oe ( c_oe ),
        .o_connected ( c_conn ), .o_low_speed ( c_ls ), .o_configured ( c_cfg ),
        .o_hid_found ( c_hid ), .o_hid_subclass ( c_sub ), .o_hid_protocol ( c_proto ),
        .o_err_count ( c_errs ), .o_state ( c_state ),
        .o_report ( c_rpt ), .o_report_len ( c_rlen ), .o_report_valid ( c_rv ));

    usb_hid_dev_model #(
        .LS ( 1'b0 ), .MPS0 ( 8 ), .HID_EP ( 1 ), .RPT_LEN ( 20 ),
        .NAK_FIRST_DATA ( 1'b1 ), .CORRUPT_FIRST_RPT ( 1'b0 ), .XINPUT ( 1'b1 )
    ) u_dev_c ( .i_attach ( c_attach ), .dp ( c_dp ), .dn ( c_dn ));

    //-----------------------------------------------------------------------------------
    // Checking
    //-----------------------------------------------------------------------------------
    int errors = 0;
    task automatic fail(input string msg);
        errors++;
        $display("[%0t] ERROR: %s", $time, msg);
    endtask

    // Reports seen by each host
    logic [63:0] a_seen [0:15];
    logic [6:0]  a_seen_len [0:15];
    int          a_n = 0;
    logic [63:0] b_seen [0:15];
    logic [6:0]  b_seen_len [0:15];
    int          b_n = 0;
    logic [63:0] c_seen [0:15];
    logic [6:0]  c_seen_len [0:15];
    int          c_n = 0;

    always @(posedge clk) begin
        if (a_rv) begin
            if (a_n < 16) begin a_seen[a_n] = a_rpt; a_seen_len[a_n] = a_rlen; end
            a_n++;
        end
        if (b_rv) begin
            if (b_n < 16) begin b_seen[b_n] = b_rpt; b_seen_len[b_n] = b_rlen; end
            b_n++;
        end
        if (c_rv) begin
            if (c_n < 16) begin c_seen[c_n] = c_rpt; c_seen_len[c_n] = c_rlen; end
            c_n++;
        end
    end

    // Expected SETUP packets (byte 0 in [7:0])
    localparam logic [63:0] REQ_GETDEV  = 64'h0040_0000_0100_0680;
    localparam logic [63:0] REQ_GETQUAL = 64'h000A_0000_0600_0680;
    localparam logic [63:0] REQ_GETCFG9 = 64'h0009_0000_0200_0680;
    localparam logic [63:0] REQ_SETADDR = 64'h0000_0000_0001_0500;
    localparam logic [63:0] REQ_GETDEV2 = 64'h0012_0000_0100_0680;
    // The whole configuration: wLength = the device's wTotalLength
    function automatic logic [63:0] req_getcfg(input int len);
        return {8'h00, 8'(len), 48'h0000_0200_0680};
    endfunction
    logic [63:0] a_getcfg, b_getcfg, c_getcfg;
    localparam logic [63:0] REQ_SETCFG  = 64'h0000_0000_0001_0900;

    // The SETUP packets a device saw, against the expected list
    task automatic check_requests(input string name, input int n, input logic [63:0] got [0:15],
                                  input logic [63:0] exp [0:9], input int n_exp);
        if (n != n_exp) fail($sformatf("%s: %0d SETUPs, expected %0d", name, n, n_exp));
        for (int i = 0; i < n_exp && i < 16; i++)
            if (got[i] !== exp[i]) fail($sformatf("%s: SETUP %0d %h, expected %h", name, i, got[i], exp[i]));
    endtask

    localparam logic [63:0] KBD0 = 64'h0000_0000_0004_0002;   // Shift + 'a'
    localparam logic [63:0] KBD1 = 64'h0000_0000_0005_0000;   // 'b'
    localparam logic [63:0] KBD2 = 64'h0000_0000_0000_0000;   // Released
    localparam logic [63:0] MOU0 = 64'h0000_0000_00FE_0301;   // Left button, X+3, Y-2
    localparam logic [63:0] MOU1 = 64'h0000_0000_0000_0000;
    // XInput: 00 14, buttons (A + D-pad up), triggers, then LX = 8000, LY = 7FFF
    localparam logic [255:0] XIN0 = 256'h7FFF_8000_0000_1001_1400;
    localparam logic [255:0] XIN1 = 256'h0000_0000_0000_0000_1400;

    initial begin : MAIN
        int t;
        $display("usbh_hid_host_tb: start");
        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        repeat (100) @(posedge clk);
        a_attach = 1'b1;
        b_attach = 1'b1;
        c_attach = 1'b1;

        // Enumeration: allow 120 (shortened) milliseconds (port C's 139-byte configuration
        // takes 18 frames at 8 bytes a packet).
        for (t = 0; t < 120 * MS && !(a_cfg && b_cfg && c_cfg); t++) @(posedge clk);
        if (!a_cfg) fail($sformatf("port A did not enumerate (state %h)", a_state));
        if (!b_cfg) fail($sformatf("port B did not enumerate (state %h)", b_state));
        if (!c_cfg) fail($sformatf("port C did not enumerate (state %h)", c_state));
        a_getcfg = req_getcfg(u_dev_a.cfg_len);
        b_getcfg = req_getcfg(u_dev_b.cfg_len);
        c_getcfg = req_getcfg(u_dev_c.cfg_len);
        if (!c_conn ||  c_ls)  fail("port C: not seen as a full-speed device");
        if (!c_hid || c_sub != 8'h5D || c_proto != 8'd1) fail("port C: XInput interface not found");
        check_requests("port C", u_dev_c.req_n, u_dev_c.req_log, '{REQ_GETDEV, REQ_SETADDR,
                       REQ_GETDEV2, REQ_GETQUAL, REQ_GETCFG9, c_getcfg, 64'h00FF_0000_0300_0680,
                       64'h00FF_0409_0302_0680, REQ_SETCFG, 64'h0014_0000_0100_01C1}, 10);  // strings 0 and 2; XInput start
        if (u_dev_c.strings != 2) fail("port C device: two string requests expected");
        if (u_dev_c.xinit != 1) fail("port C device: XInput start request not seen once");
        if (u_dev_c.address != 7'd1 || u_dev_c.config_val != 8'd1)
            fail("port C device: not at address 1, configuration 1");

        if (!a_conn || !a_ls)  fail("port A: not seen as a low-speed device");
        if (!b_conn ||  b_ls)  fail("port B: not seen as a full-speed device");
        if (!a_hid || a_proto != 8'd1 || a_sub != 8'd1) fail("port A: boot keyboard not found");
        if (!b_hid || b_proto != 8'd2 || b_sub != 8'd1) fail("port B: boot mouse not found");

        check_requests("port A", u_dev_a.req_n, u_dev_a.req_log, '{REQ_GETDEV, REQ_SETADDR,
                       REQ_GETDEV2, REQ_GETQUAL, REQ_GETCFG9, a_getcfg, REQ_SETCFG, 64'h0000_0000_0000_0B21,
                       64'h0000_0000_0000_0A21, 64'h00FF_0000_2200_0681}, 10);
        check_requests("port B", u_dev_b.req_n, u_dev_b.req_log, '{REQ_GETDEV, REQ_SETADDR,
                       REQ_GETDEV2, REQ_GETQUAL, REQ_GETCFG9, b_getcfg, REQ_SETCFG, 64'h0000_0001_0000_0B21,
                       64'h0000_0001_0000_0A21, 64'h00FF_0001_2200_0681}, 10);  // wIndex = interface 1
        if (u_dev_a.address != 7'd1 || u_dev_a.config_val != 8'd1)
            fail("port A device: not at address 1, configuration 1");
        if (u_dev_b.address != 7'd1 || u_dev_b.config_val != 8'd1)
            fail("port B device: not at address 1, configuration 1");
        if (u_dev_a.protocol != 8'd0) fail("port A device: SET_PROTOCOL(boot) not seen");
        if (u_dev_a.resets != 2 || u_dev_b.resets != 2 || u_dev_c.resets != 2)
            fail("expected two bus resets per port");

        // Polls with nothing queued are NAKed; then queue reports.
        for (t = 0; t < 8 * MS; t++) @(posedge clk);
        if (u_dev_a.polls == 0 || u_dev_b.polls == 0 || u_dev_c.polls == 0)
            fail("no polls while idle");
        if (a_n != 0 || b_n != 0 || c_n != 0) fail("report seen before any was queued");

        u_dev_a.queue_report(KBD0);
        u_dev_a.queue_report(KBD1);
        u_dev_a.queue_report(KBD2);
        u_dev_b.queue_report(MOU0);
        u_dev_b.queue_report(MOU1);
        u_dev_c.queue_report(XIN0);
        u_dev_c.queue_report(XIN1);
        for (t = 0; t < 40 * MS && !(a_n >= 3 && b_n >= 2 && c_n >= 2); t++) @(posedge clk);
        for (t = 0; t < 8 * MS; t++) @(posedge clk);       // Anything extra?

        if (a_n != 3) fail($sformatf("port A: %0d reports, expected 3", a_n));
        if (b_n != 2) fail($sformatf("port B: %0d reports, expected 2", b_n));
        if (a_n >= 3) begin
            if (a_seen[0] != KBD0 || a_seen[1] != KBD1 || a_seen[2] != KBD2)
                fail($sformatf("port A reports %h %h %h", a_seen[0], a_seen[1], a_seen[2]));
            if (a_seen_len[0] != 7'd8) fail("port A: report length is not 8");
        end
        if (b_n >= 2) begin
            if (b_seen[0] != MOU0 || b_seen[1] != MOU1)
                fail($sformatf("port B reports %h %h", b_seen[0], b_seen[1]));
            if (b_seen_len[0] != 7'd4) fail("port B: report length is not 4");
        end
        if (c_n != 2) fail($sformatf("port C: %0d reports, expected 2", c_n));
        if (c_n >= 2) begin
            if (c_seen[0] != XIN0[63:0] || c_seen[1] != XIN1[63:0])
                fail($sformatf("port C reports %h %h", c_seen[0], c_seen[1]));
            if (c_seen_len[0] != 7'd20) fail("port C: report length is not 20");
        end
        if (c_errs != 8'd0) fail($sformatf("port C error count %0d, expected 0", c_errs));
        if (a_errs != 8'd1) fail($sformatf("port A error count %0d, expected 1 (bad CRC)", a_errs));
        if (b_errs != 8'd0) fail($sformatf("port B error count %0d, expected 0", b_errs));
        if (!a_cfg || !b_cfg) fail("a port fell out of the configured state");

        // Unplug port B.
        b_attach = 1'b0;
        for (t = 0; t < MS && b_conn; t++) @(posedge clk);
        if (b_conn) fail("port B: unplug not seen");
        if (!a_cfg) fail("port A disturbed by port B's unplug");

        if (u_dev_a.errors != 0) fail($sformatf("port A device saw %0d errors", u_dev_a.errors));
        if (u_dev_b.errors != 0) fail($sformatf("port B device saw %0d errors", u_dev_b.errors));
        if (u_dev_c.errors != 0) fail($sformatf("port C device saw %0d errors", u_dev_c.errors));

        if (errors == 0) $display("SIMULATION PASS");
        else             $display("SIMULATION FAIL: %0d errors", errors);
        $finish;
    end

    initial begin : WATCHDOG
        #200_000_000;
        $display("SIMULATION FAIL: watchdog");
        $finish;
    end

endmodule : usbh_hid_host_tb
`default_nettype wire
