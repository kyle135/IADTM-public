//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        usb_hid_dev_model.sv
//  Module:      usb_hid_dev_model
//  Description:
//      Behavioural USB 1.1 HID device for the usbh_hid_host bench, full or low speed.
//      It pulls up D+ (full speed) or D- (low speed) while i_attach is high, decodes
//      the host's packets bit by bit (NRZI, SYNC, unstuffing, CRC5, CRC16), answers
//      enumeration on endpoint 0 and interrupt-IN polls on its HID endpoint, and
//      counts anything unexpected in errors.
//
//      Requests it understands: GET_DESCRIPTOR (device, configuration, string, HID
//      report: 70 made-up bytes), SET_ADDRESS, SET_CONFIGURATION, SET_IDLE, SET_PROTOCOL (or STALLs
//      it when STALL_SETPROTO). Every SETUP
//      is logged in req_log for the bench to check.
//
//      Fault injection: NAK_FIRST_DATA NAKs the first IN of every control data stage;
//      CORRUPT_FIRST_RPT sends the first report once with a bad CRC16 (the host must
//      not ACK it, so the model sends it again).
//
//      XINPUT makes it an Xbox 360 style pad instead: the device and configuration
//      descriptors of an izdtech AD-T408 as read on a PC (lsusb, 2026-12-20; 139
//      bytes, four vendor interfaces), 20-byte reports on endpoint 0x81, and an answer
//      to the vendor request C1 01 (or a STALL with STALL_XINIT); xinit counts them.
//
//      Reports are queued with queue_report() and sent, one per poll, as DATA0/DATA1;
//      a report leaves the queue when the host ACKs it.
//
//  Date:        2026-12-08
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module usb_hid_dev_model
#(  parameter bit  LS               = 1'b1,     // 1 = low speed, 0 = full speed
    parameter int  MPS0             = 8,        // bMaxPacketSize0
    parameter int  HID_PROTOCOL     = 1,        // 1 keyboard, 2 mouse
    parameter bit  VENDOR_IF_FIRST  = 1'b0,     // A non-HID interface before the HID one
    parameter int  HID_EP           = 1,        // HID interrupt IN endpoint number
    parameter int  RPT_LEN          = 8,        // Report length
    parameter bit  STALL_SETPROTO   = 1'b0,     // STALL SET_PROTOCOL
    parameter bit  NAK_FIRST_DATA   = 1'b0,     // NAK the first IN of each data stage
    parameter bit  CORRUPT_FIRST_RPT = 1'b0,    // First report once with a bad CRC
    parameter bit  XINPUT           = 1'b0,     // An Xbox 360 style pad (see above)
    parameter bit  STALL_XINIT      = 1'b0      // STALL the XInput start request
)  (
    input  wire    i_attach,                    // Device plugged in
    inout  wire    dp,                          // D+
    inout  wire    dn                           // D-
);

    localparam real BIT = LS ? (1000.0 / 1.5) : (1000.0 / 12.0);   // Bit time, ns

    //-----------------------------------------------------------------------------------
    // Line
    //-----------------------------------------------------------------------------------
    logic d_oe = 1'b0, d_dp = 1'b0, d_dn = 1'b0;
    assign dp = d_oe ? d_dp : 1'bz;
    assign dn = d_oe ? d_dn : 1'bz;
    assign (pull1, highz0) dp = i_attach && !LS;            // 1.5 kohm pull-up
    assign (pull1, highz0) dn = i_attach &&  LS;

    // Line states as nets, so wait() statements wake on every change of D+ and D-.
    wire line_se0 = (dp === 1'b0) && (dn === 1'b0);
    wire line_j   = LS ? ((dn === 1'b1) && (dp === 1'b0)) : ((dp === 1'b1) && (dn === 1'b0));
    wire line_k   = LS ? ((dp === 1'b1) && (dn === 1'b0)) : ((dn === 1'b1) && (dp === 1'b0));

    //-----------------------------------------------------------------------------------
    // CRCs (LSB first, as on the wire)
    //-----------------------------------------------------------------------------------
    function automatic [4:0] crc5(input [10:0] v);
        reg [4:0] c; integer i;
        c = 5'h1F;
        for (i = 0; i < 11; i = i + 1)
            c = (c[0] ^ v[i]) ? ((c >> 1) ^ 5'h14) : (c >> 1);
        crc5 = c ^ 5'h1F;
    endfunction

    function automatic [15:0] crc16_upd(input [15:0] c_in, input [7:0] d);
        reg [15:0] c; integer i;
        c = c_in ^ {8'h00, d};
        for (i = 0; i < 8; i = i + 1)
            c = c[0] ? ((c >> 1) ^ 16'hA001) : (c >> 1);
        crc16_upd = c;
    endfunction

    //-----------------------------------------------------------------------------------
    // Descriptors
    //-----------------------------------------------------------------------------------
    reg [7:0] dev_desc [0:17];
    reg [7:0] cfg_desc [0:255];
    integer   cfg_len;

    initial begin : DESCRIPTORS
        integer i, n;
        dev_desc[0]  = 8'd18;  dev_desc[1]  = 8'h01;  dev_desc[2]  = 8'h10;  dev_desc[3]  = 8'h01;
        dev_desc[4]  = 8'h00;  dev_desc[5]  = 8'h00;  dev_desc[6]  = 8'h00;  dev_desc[7]  = MPS0[7:0];
        dev_desc[8]  = 8'h49;  dev_desc[9]  = 8'h41;  dev_desc[10] = 8'h44;  dev_desc[11] = 8'h54;
        dev_desc[12] = 8'h00;  dev_desc[13] = 8'h01;  dev_desc[14] = 8'h00;  dev_desc[15] = 8'h00;
        dev_desc[16] = 8'h00;  dev_desc[17] = 8'h01;
        for (i = 0; i < 64; i = i + 1) cfg_desc[i] = 8'h00;
        n = 9;                                          // Configuration header first
        if (VENDOR_IF_FIRST) begin                      // Vendor interface 0, EP 0x82 interrupt IN
            cfg_desc[n+0] = 8'd9; cfg_desc[n+1] = 8'h04; cfg_desc[n+2] = 8'd0; cfg_desc[n+3] = 8'd0;
            cfg_desc[n+4] = 8'd1; cfg_desc[n+5] = 8'hFF; cfg_desc[n+6] = 8'h00; cfg_desc[n+7] = 8'h00;
            cfg_desc[n+8] = 8'd0; n = n + 9;
            cfg_desc[n+0] = 8'd7; cfg_desc[n+1] = 8'h05; cfg_desc[n+2] = 8'h82; cfg_desc[n+3] = 8'h03;
            cfg_desc[n+4] = 8'd8; cfg_desc[n+5] = 8'h00; cfg_desc[n+6] = 8'd1; n = n + 7;
        end
        // HID interface (boot subclass), HID class descriptor, interrupt IN endpoint
        cfg_desc[n+0] = 8'd9; cfg_desc[n+1] = 8'h04; cfg_desc[n+2] = VENDOR_IF_FIRST ? 8'd1 : 8'd0;
        cfg_desc[n+3] = 8'd0; cfg_desc[n+4] = 8'd1; cfg_desc[n+5] = 8'h03; cfg_desc[n+6] = 8'h01;
        cfg_desc[n+7] = HID_PROTOCOL[7:0]; cfg_desc[n+8] = 8'd0; n = n + 9;
        cfg_desc[n+0] = 8'd9; cfg_desc[n+1] = 8'h21; cfg_desc[n+2] = 8'h11; cfg_desc[n+3] = 8'h01;
        cfg_desc[n+4] = 8'h00; cfg_desc[n+5] = 8'h01; cfg_desc[n+6] = 8'h22; cfg_desc[n+7] = 8'h3F;
        cfg_desc[n+8] = 8'h00; n = n + 9;
        cfg_desc[n+0] = 8'd7; cfg_desc[n+1] = 8'h05; cfg_desc[n+2] = 8'h80 | HID_EP[7:0];
        cfg_desc[n+3] = 8'h03; cfg_desc[n+4] = RPT_LEN[7:0]; cfg_desc[n+5] = 8'h00;
        cfg_desc[n+6] = 8'd10; n = n + 7;
        cfg_len = n;
        cfg_desc[0] = 8'd9; cfg_desc[1] = 8'h02; cfg_desc[2] = n[7:0]; cfg_desc[3] = 8'h00;
        cfg_desc[4] = VENDOR_IF_FIRST ? 8'd2 : 8'd1; cfg_desc[5] = 8'd1; cfg_desc[6] = 8'd0;
        cfg_desc[7] = 8'hA0; cfg_desc[8] = 8'd50;
        if (XINPUT) begin : XBOX360
            reg [8*18-1:0]  dd;
            reg [8*139-1:0] cd;
            dd = 144'h12_01_00_02_FF_FF_FF_08_5E_04_8E_02_05_01_00_02_03_01;
            cd = {72'h09_02_8B_00_04_01_00_A0_FA,
                  // Interface 0: FF/5D/01, EP 0x81 IN (32 bytes, 4 ms), EP 0x02 OUT
                  72'h09_04_00_00_02_FF_5D_01_00,
                  136'h11_21_10_01_01_25_81_14_03_03_03_04_13_02_08_03_03,
                  56'h07_05_81_03_20_00_04, 56'h07_05_02_03_20_00_08,
                  // Interface 1: FF/5D/03 (headset), EP 0x83 IN, EP 0x04 OUT
                  72'h09_04_01_00_02_FF_5D_03_00,
                  216'h1B_21_00_01_01_01_83_40_01_04_20_16_85_00_00_00_00_00_00_16_05_00_00_00_00_00_00,
                  56'h07_05_83_03_20_00_02, 56'h07_05_04_03_20_00_04,
                  // Interface 2: FF/5D/02, EP 0x86 IN
                  72'h09_04_02_00_01_FF_5D_02_00, 72'h09_21_00_01_01_22_86_07_00,
                  56'h07_05_86_03_20_00_10,
                  // Interface 3: FF/FD/13 (security), no endpoints
                  72'h09_04_03_00_00_FF_FD_13_04, 48'h06_41_00_01_01_03};
            for (i = 0; i < 18; i = i + 1)  dev_desc[i] = dd[8*(17-i) +: 8];
            for (i = 0; i < 139; i = i + 1) cfg_desc[i] = cd[8*(138-i) +: 8];
            cfg_len = 139;
        end
    end

    //-----------------------------------------------------------------------------------
    // State seen by the bench
    //-----------------------------------------------------------------------------------
    integer      errors      = 0;               // Protocol errors seen
    integer      resets      = 0;               // Bus resets seen
    reg  [6:0]   address     = 7'd0;
    reg  [7:0]   config_val  = 8'd0;
    reg  [7:0]   protocol    = 8'hFF;           // Last SET_PROTOCOL value (FF = none)
    reg  [63:0]  req_log [0:15];                // SETUP packets, in order
    integer      req_n       = 0;
    integer      polls       = 0;               // Interrupt-IN tokens seen
    integer      rpt_sent    = 0;               // Reports ACKed by the host
    integer      xinit       = 0;               // XInput start requests seen
    integer      strings     = 0;               // String requests seen

    reg  [255:0] rpt_q [0:15];
    integer      rpt_head = 0, rpt_tail = 0;

    task automatic queue_report(input [255:0] r);
        rpt_q[rpt_tail % 16] = r;
        rpt_tail = rpt_tail + 1;
    endtask

    task automatic fail(input [8*64-1:0] msg);
        errors = errors + 1;
        $display("[%0t] DEVICE(%s) ERROR: %0s", $time, LS ? "LS" : "FS", msg);
    endtask

    //-----------------------------------------------------------------------------------
    // Packet receive: returns the bytes after SYNC (PID first). n = -1 for a bare SE0
    // (keep-alive), -2 for a bus reset, -3 for a malformed packet.
    //-----------------------------------------------------------------------------------
    reg [7:0] rxb [0:79];

    task automatic rx_packet(output integer n);
        integer zeros, ones, nb, i;
        reg     prev_k, lvl_k, b, insync;
        reg [7:0] sh;
        realtime t0;
        n = 0;
        wait (!line_j);
        if (line_se0) begin
            t0 = $realtime;
            wait (!line_se0 || !i_attach);
            if ($realtime - t0 > 2500.0) n = -2; else n = -1;
            wait (line_j || !i_attach);
        end
        else begin
            prev_k = 1'b0; zeros = 0; ones = 0; nb = 0; insync = 1'b1; sh = 8'h00;
            #(BIT / 2.0);
            forever begin
                if (line_se0) break;
                lvl_k = line_k;
                b = (lvl_k == prev_k);
                prev_k = lvl_k;
                if (insync) begin
                    if (!b) zeros = zeros + 1;
                    else if (zeros >= 5) begin insync = 1'b0; ones = 1; end
                    else begin n = -3; break; end
                end
                else if (ones == 6) begin
                    if (b) begin n = -3; break; end
                    ones = 0;
                end
                else begin
                    ones = b ? ones + 1 : 0;
                    sh = {b, sh[7:1]};
                    nb = nb + 1;
                    if (nb % 8 == 0 && nb / 8 <= 80) rxb[nb/8 - 1] = sh;
                end
                #(BIT);
            end
            if (n == 0) begin
                if (nb % 8 != 0) n = -3; else n = nb / 8;
            end
            wait (line_j || !i_attach);
        end
    endtask

    // Wait up to `bits` bit times for the host to start a packet.
    task automatic wait_activity(input integer bits, output bit seen);
        integer i;
        seen = 1'b0;
        for (i = 0; i < bits * 4; i = i + 1) begin
            if (!line_j) begin seen = 1'b1; break; end
            #(BIT / 4.0);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Packet transmit (bytes after SYNC, PID first)
    //-----------------------------------------------------------------------------------
    reg [7:0] txb [0:79];

    task automatic drive(input bit se0, input bit lvl_j);
        if (se0) begin d_dp = 1'b0; d_dn = 1'b0; end
        else if (LS) begin d_dp = ~lvl_j; d_dn = lvl_j; end
        else begin d_dp = lvl_j; d_dn = ~lvl_j; end
    endtask

    task automatic tx_packet(input integer n);
        integer i, k, ones;
        reg lvl_j, b;
        reg [7:0] byt;
        #(2.5 * BIT);                                   // Turnaround
        lvl_j = 1'b1; ones = 0;
        drive(1'b0, lvl_j);
        d_oe = 1'b1;
        for (i = -1; i < n; i = i + 1) begin
            byt = (i < 0) ? 8'h80 : txb[i];
            for (k = 0; k < 8; k = k + 1) begin
                b = byt[k];
                if (!b) begin lvl_j = ~lvl_j; ones = 0; end else ones = ones + 1;
                drive(1'b0, lvl_j); #(BIT);
                if (ones == 6) begin lvl_j = ~lvl_j; ones = 0; drive(1'b0, lvl_j); #(BIT); end
            end
        end
        drive(1'b1, 1'b0); #(2.0 * BIT);
        drive(1'b0, 1'b1); #(BIT);
        d_oe = 1'b0;
    endtask

    task automatic tx_handshake(input [3:0] pid);
        txb[0] = {~pid, pid};
        tx_packet(1);
    endtask

    task automatic tx_data(input bit data1, input integer len, input bit bad_crc);
        reg [15:0] c; integer i;
        txb[0] = data1 ? 8'h4B : 8'hC3;
        c = 16'hFFFF;
        for (i = 0; i < len; i = i + 1) c = crc16_upd(c, txb[i+1]);
        c = ~c;
        if (bad_crc) c = c ^ 16'h0001;
        txb[len+1] = c[7:0];
        txb[len+2] = c[15:8];
        tx_packet(len + 3);
    endtask

    //-----------------------------------------------------------------------------------
    // Device behaviour
    //-----------------------------------------------------------------------------------
    localparam int PH_IDLE = 0, PH_DATAIN = 1, PH_STATIN = 2;

    initial begin : DEVICE
        integer    n, i, chunk, phase, resp_len, resp_ptr, n2;
        reg [7:0]  pid, rq_type, rq_req;
        reg [15:0] wvalue, wlength;
        reg [6:0]  tok_addr, pend_addr;
        reg [3:0]  tok_ep;
        reg        in_tog, rpt_tog, seen, nak_done, corrupt_done, stall_req, set_cfg;
        reg [7:0]  resp [0:255];
        reg [15:0] c;
        phase = PH_IDLE; resp_len = 0; resp_ptr = 0; in_tog = 1'b1; rpt_tog = 1'b0;
        nak_done = 1'b0; corrupt_done = 1'b0; stall_req = 1'b0; set_cfg = 1'b0;
        pend_addr = 7'd0;
        forever begin
            wait (i_attach);
            rx_packet(n);
            if (!i_attach) continue;
            if (n == -2) begin                          // Bus reset
                resets = resets + 1; address = 7'd0; config_val = 8'd0; phase = PH_IDLE;
                rpt_tog = 1'b0;
                continue;
            end
            if (n == -1) continue;                      // Keep-alive
            if (n < 0) begin fail("malformed packet from host"); continue; end
            pid = rxb[0];
            if (pid[7:4] != ~pid[3:0]) begin fail("bad PID check"); continue; end
            if (n != 3) begin $display("  (%0d bytes, PID %h)", n, rxb[0]); fail("expected a token"); continue; end
            if (crc5({rxb[2][2:0], rxb[1]}) != rxb[2][7:3]) begin fail("bad CRC5"); continue; end
            if (pid[3:0] == 4'b0101) continue;          // SOF
            tok_addr = rxb[1][6:0];
            tok_ep   = {rxb[2][2:0], rxb[1][7]};
            if (tok_addr != address) continue;          // Not for us

            case (pid[3:0])
                4'b1101: begin                          // SETUP
                    rx_packet(n2);
                    if (n2 != 11 || rxb[0] != 8'hC3) begin fail("SETUP data is not DATA0 x8"); continue; end
                    c = 16'hFFFF;
                    for (i = 1; i < 11; i = i + 1) c = crc16_upd(c, rxb[i]);
                    if (c != 16'hB001) begin fail("SETUP data CRC16"); continue; end
                    tx_handshake(4'b0010);              // ACK
                    if (req_n < 16) req_log[req_n] = {rxb[8], rxb[7], rxb[6], rxb[5],
                                                      rxb[4], rxb[3], rxb[2], rxb[1]};
                    req_n   = req_n + 1;
                    rq_type = rxb[1]; rq_req = rxb[2];
                    wvalue  = {rxb[4], rxb[3]};
                    wlength = {rxb[8], rxb[7]};
                    in_tog  = 1'b1; nak_done = 1'b0; stall_req = 1'b0; set_cfg = 1'b0;
                    if (rq_type == 8'h80 && rq_req == 8'h06 && wvalue[15:8] == 8'h06) begin
                        stall_req = 1'b1; phase = PH_STATIN;    // Device qualifier: full speed only
                    end
                    else if (rq_type == 8'h80 && rq_req == 8'h06 && wvalue[15:8] != 8'h03) begin
                        resp_ptr = 0;
                        if (wvalue[15:8] == 8'h01) begin
                            resp_len = (wlength < 18) ? wlength : 18;
                            for (i = 0; i < 18; i = i + 1) resp[i] = dev_desc[i];
                        end
                        else begin
                            resp_len = (wlength < cfg_len) ? wlength : cfg_len;
                            for (i = 0; i < 256; i = i + 1) resp[i] = cfg_desc[i];
                        end
                        phase = PH_DATAIN;
                    end
                    else if (rq_type == 8'h00 && rq_req == 8'h05) begin
                        pend_addr = wvalue[6:0]; phase = PH_STATIN;
                    end
                    else if (rq_type == 8'h00 && rq_req == 8'h09) begin
                        set_cfg = 1'b1; phase = PH_STATIN;
                    end
                    else if (rq_type == 8'h80 && rq_req == 8'h06 && wvalue[15:8] == 8'h03) begin
                        // Strings: 0 = English (US); any other = "Pad"
                        resp_ptr = 0;
                        if (wvalue[7:0] == 8'd0) begin
                            resp[0] = 8'd4; resp[1] = 8'h03; resp[2] = 8'h09; resp[3] = 8'h04;
                        end
                        else begin
                            resp[0] = 8'd8; resp[1] = 8'h03; resp[2] = "P"; resp[3] = 8'h00;
                            resp[4] = "a";  resp[5] = 8'h00; resp[6] = "d"; resp[7] = 8'h00;
                        end
                        resp_len = (wlength < resp[0]) ? wlength : resp[0];
                        strings = strings + 1;
                        phase = PH_DATAIN;
                    end
                    else if (!XINPUT && rq_type == 8'h81 && rq_req == 8'h06 &&
                             wvalue[15:8] == 8'h22) begin
                        resp_ptr = 0;
                        resp_len = (wlength < 70) ? wlength : 70;
                        for (i = 0; i < 70; i = i + 1) resp[i] = 8'(8'hA0 + i);
                        phase = PH_DATAIN;
                    end
                    else if (!XINPUT && rq_type == 8'h21 && rq_req == 8'h0A) begin
                        phase = PH_STATIN;
                    end
                    else if (rq_type == 8'h21 && rq_req == 8'h0B) begin
                        stall_req = STALL_SETPROTO;
                        if (!STALL_SETPROTO) protocol = wvalue[7:0];
                        phase = PH_STATIN;
                    end
                    else if (XINPUT && rq_type == 8'hC1 && rq_req == 8'h01) begin
                        xinit = xinit + 1;
                        if (wvalue != 16'h0100 || wlength != 16'd20)
                            fail("XInput start request: wValue/wLength");
                        resp_ptr = 0; resp_len = 20;
                        for (i = 0; i < 20; i = i + 1) resp[i] = 8'h00;
                        resp[1] = 8'h14;
                        if (STALL_XINIT) begin stall_req = 1'b1; phase = PH_STATIN; end
                        else             phase = PH_DATAIN;
                    end
                    else begin
                        fail("unexpected request"); stall_req = 1'b1; phase = PH_STATIN;
                    end
                end
                4'b0001: begin                          // OUT
                    rx_packet(n2);
                    if (n2 < 3) begin fail("OUT without data"); continue; end
                    if (tok_ep == 4'd0 && phase == PH_DATAIN) begin
                        if (n2 != 3 || rxb[0] != 8'h4B) fail("status OUT is not a DATA1 ZLP");
                        tx_handshake(4'b0010);
                        phase = PH_IDLE;
                    end
                    else begin
                        fail("unexpected OUT"); tx_handshake(4'b1110);
                    end
                end
                4'b1001: begin                          // IN
                    if (tok_ep == 4'd0) begin
                        if (phase == PH_DATAIN) begin
                            if (NAK_FIRST_DATA && !nak_done) begin
                                nak_done = 1'b1; tx_handshake(4'b1010);
                            end
                            else begin
                                chunk = resp_len - resp_ptr;
                                if (chunk > MPS0) chunk = MPS0;
                                for (i = 0; i < chunk; i = i + 1) txb[i+1] = resp[resp_ptr + i];
                                tx_data(in_tog, chunk, 1'b0);
                                wait_activity(16, seen);
                                if (seen) begin
                                    rx_packet(n2);
                                    if (n2 == 1 && rxb[0] == 8'hD2) begin
                                        resp_ptr = resp_ptr + chunk; in_tog = ~in_tog;
                                    end
                                    else fail("no ACK for control data");
                                end
                                else fail("ACK time-out (control data)");
                            end
                        end
                        else if (phase == PH_STATIN) begin
                            if (stall_req) begin
                                tx_handshake(4'b1110);
                                phase = PH_IDLE;
                            end
                            else begin
                                tx_data(1'b1, 0, 1'b0);
                                wait_activity(16, seen);
                                if (seen) begin
                                    rx_packet(n2);
                                    if (n2 == 1 && rxb[0] == 8'hD2) begin
                                        if (rq_req == 8'h05) address = pend_addr;
                                        if (set_cfg) begin config_val = wvalue[7:0]; rpt_tog = 1'b0; end
                                        phase = PH_IDLE;
                                    end
                                    else fail("no ACK for status ZLP");
                                end
                                else fail("ACK time-out (status)");
                            end
                        end
                        else begin
                            fail("IN on endpoint 0 outside a transfer"); tx_handshake(4'b1110);
                        end
                    end
                    else if (tok_ep == HID_EP[3:0]) begin
                        polls = polls + 1;
                        if (config_val == 8'd0) begin
                            fail("poll before SET_CONFIGURATION"); tx_handshake(4'b1010);
                        end
                        else if (rpt_head == rpt_tail) begin
                            tx_handshake(4'b1010);      // NAK: nothing new
                        end
                        else begin
                            for (i = 0; i < RPT_LEN; i = i + 1)
                                txb[i+1] = rpt_q[rpt_head % 16][8*i +: 8];
                            tx_data(rpt_tog, RPT_LEN, CORRUPT_FIRST_RPT && !corrupt_done);
                            if (CORRUPT_FIRST_RPT && !corrupt_done) begin
                                corrupt_done = 1'b1;
                                wait_activity(16, seen);
                                if (seen) begin
                                    rx_packet(n2);
                                    fail("host answered a report with a bad CRC");
                                end
                            end
                            else begin
                                wait_activity(16, seen);
                                if (seen) begin
                                    rx_packet(n2);
                                    if (n2 == 1 && rxb[0] == 8'hD2) begin
                                        rpt_head = rpt_head + 1; rpt_tog = ~rpt_tog;
                                        rpt_sent = rpt_sent + 1;
                                    end
                                    else fail("no ACK for report");
                                end
                                else fail("ACK time-out (report)");
                            end
                        end
                    end
                    else begin
                        fail("IN to an unknown endpoint"); tx_handshake(4'b1110);
                    end
                end
                default: fail("unexpected token");
            endcase
        end
    end

endmodule : usb_hid_dev_model
`default_nettype wire
