//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        eth10_zedboard_tb.sv
//  Module:      eth10_zedboard_tb
//  Description:
//      Direct self-checking bench for eth10_zedboard (eth10_tx, eth10_rx,
//      eth10_responder), playing the PC at the other end of the cable.
//
//      Into the receive pair: frames Manchester-encoded by the bench, with the bit
//      period 0.05% long, +/-3 ns of random jitter on every transition and P and N
//      changing 2 ns apart. Between frames the pair idles with both wires reading 1.
//      Out of the transmit pair: the bench samples every half bit in its middle,
//      checks that the halves of each bit cell are complementary, the preamble and
//      SFD, TP_IDL (300 ns positive, then idle), and link pulses (100 ns, every
//      NLP_PERIOD clocks).
//
//      Checks: the bench CRC against the CRC-32 check value; link pulses out; link
//      pulses in (LD1); an ARP request for 192.168.10.2 answered byte for byte; one
//      for another address ignored; pings of 56 and 1000 bytes echoed with the
//      ICMP checksum recomputed from scratch here; a frame with a bad FCS dropped and
//      counted; the beacon's bytes, IP checksum and counters; both polarity switches.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module eth10_zedboard_tb;

    localparam int    NLP_PERIOD    = 3_200;    // 32 us (whole 800 ns byte slots)
    localparam int    BEACON_PERIOD = 60_000;   // 600 us
    localparam real   BIT_NS        = 100.05;   // PC's bit period (+500 ppm)
    localparam [47:0] MY_MAC = 48'h02_49_41_44_54_4D;
    localparam [31:0] MY_IP  = 32'hC0_A8_0A_02;
    localparam [47:0] PC_MAC = 48'h00_11_22_33_44_55;
    localparam [31:0] PC_IP  = 32'hC0_A8_0A_01;

    logic        clk = 1'b0;
    logic [7:0]  sw  = 8'h00;
    wire  [7:0]  led;
    wire         td_p, td_n;
    logic        rd_p = 1'b1, rd_n = 1'b1;

    always #5 clk = ~clk;

    eth10_zedboard #(
        .BEACON_PERIOD ( BEACON_PERIOD ), .NLP_PERIOD ( NLP_PERIOD ),
        .STRETCH       ( 500           ), .LINK_HOLD  ( 20_000     )
    ) dut (
        .i_clk_100 ( clk ), .i_sw ( sw ), .o_led ( led ),
        .o_td_p ( td_p ), .o_td_n ( td_n ), .i_rd_p ( rd_p ), .i_rd_n ( rd_n ));

    int errors = 0;
    task automatic fail(input string msg);
        errors++;
        $display("[%0t] ERROR: %s", $time, msg);
    endtask

    //-----------------------------------------------------------------------------------
    // CRC-32 (reflected, as Ethernet sends it)
    //-----------------------------------------------------------------------------------
    function automatic [31:0] crc_upd(input [31:0] c, input [7:0] d);
        logic [31:0] x;
        x = c;
        for (int b = 0; b < 8; b++)
            x = ((x[0] ^ d[b]) ? 32'hEDB88320 : 32'h0) ^ (x >> 1);
        return x;
    endfunction

    //-----------------------------------------------------------------------------------
    // Frame to send (pc) and frame captured from the DUT (cap)
    //-----------------------------------------------------------------------------------
    logic [7:0] pc  [0:2047];  int pcn;
    logic [7:0] cap [0:2047];  int capn;
    logic [7:0] ex  [0:2047];  int exn;
    int         cap_count = 0;
    int         nlp_count = 0;
    realtime    nlp_last = 0, nlp_period_seen = 0;

    task automatic put16(input int at, input [15:0] v);
        pc[at] = v[15:8]; pc[at+1] = v[7:0];
    endtask
    task automatic put_mac(input int at, input [47:0] m);
        for (int k = 0; k < 6; k++) pc[at+k] = m[47-8*k -: 8];
    endtask
    task automatic put_ip(input int at, input [31:0] a);
        for (int k = 0; k < 4; k++) pc[at+k] = a[31-8*k -: 8];
    endtask

    // One's-complement checksum over pc[from .. from+n-1]
    function automatic [15:0] csum_pc(input int from, input int n);
        logic [31:0] s;
        s = 0;
        for (int k = 0; k < n; k += 2)
            s += {pc[from+k], (k + 1 < n) ? pc[from+k+1] : 8'h00};
        while (s[31:16] != 0) s = s[15:0] + s[31:16];
        return ~s[15:0];
    endfunction
    function automatic [15:0] csum_ex(input int from, input int n);
        logic [31:0] s;
        s = 0;
        for (int k = 0; k < n; k += 2)
            s += {ex[from+k], (k + 1 < n) ? ex[from+k+1] : 8'h00};
        while (s[31:16] != 0) s = s[15:0] + s[31:16];
        return ~s[15:0];
    endfunction
    function automatic [15:0] csum_cap(input int from, input int n);
        logic [31:0] s;
        s = 0;
        for (int k = 0; k < n; k += 2)
            s += {cap[from+k], (k + 1 < n) ? cap[from+k+1] : 8'h00};
        while (s[31:16] != 0) s = s[15:0] + s[31:16];
        return ~s[15:0];
    endfunction

    // Append the FCS to pc (optionally wrong)
    task automatic add_fcs(input bit corrupt);
        logic [31:0] c;
        c = 32'hFFFFFFFF;
        for (int k = 0; k < pcn; k++) c = crc_upd(c, pc[k]);
        c = ~c;
        if (corrupt) c ^= 32'h0000_0100;
        for (int k = 0; k < 4; k++) pc[pcn+k] = c[8*k +: 8];
        pcn += 4;
    endtask

    //-----------------------------------------------------------------------------------
    // Line driver: Manchester with jitter and skew
    //-----------------------------------------------------------------------------------
    bit rx_invert_line = 0;

    task automatic drive(input bit lvl);       // P first, N 2 ns later
        bit l;
        l = lvl ^ rx_invert_line;
        rd_p = l;
        #2;
        rd_n = ~l;
    endtask

    task automatic half(input bit lvl);
        real j;
        j = ($urandom % 601) / 100.0 - 3.0;     // -3.00 .. +3.00 ns
        drive(lvl);
        #(BIT_NS / 2.0 - 2.0 + j);
    endtask

    task automatic send_bit(input bit b);
        half(~b);
        half(b);
    endtask

    task automatic send_pc();
        for (int k = 0; k < 7; k++) for (int b = 0; b < 8; b++) send_bit(b[0] ? 1'b0 : 1'b1);
        for (int b = 0; b < 8; b++) send_bit(8'hD5 >> b);
        for (int k = 0; k < pcn; k++) for (int b = 0; b < 8; b++) send_bit(pc[k][b]);
        drive(1'b1); #(300);                     // TP_IDL
        rd_p = 1'b1; rd_n = 1'b1;                // Idle: both wires read alike
    endtask

    task automatic send_nlp();
        drive(1'b1); #100;
        rd_p = 1'b1; rd_n = 1'b1;
    endtask

    //-----------------------------------------------------------------------------------
    // Transmit pair monitor
    //-----------------------------------------------------------------------------------
    bit tx_invert_line = 0;
    function automatic int lvl_now();           // 1 pos, 0 neg, -1 idle
        bit p, n;
        p = td_p ^ tx_invert_line; n = td_n ^ tx_invert_line;
        if (td_p == td_n) return -1;
        return (p && !n) ? 1 : 0;
    endfunction

    initial begin : monitor
        int a, b, nb;
        bit done;
        logic [63:0] pre;
        logic [7:0]  byte_v;
        forever begin
            wait (td_p != td_n);
            #25;
            a = lvl_now();
            #50;
            b = lvl_now();
            if (a == 1 && b == 1) begin         // Positive across a whole cell: link pulse
                #50;
                if (lvl_now() != -1) fail("link pulse longer than 125 ns");
                if (nlp_count > 0) nlp_period_seen = $realtime - nlp_last;
                nlp_last = $realtime;
                nlp_count++;
                wait (td_p == td_n);
            end else begin
                // Frame: a, b were bit 0's halves. Collect bits until TP_IDL.
                pre = 0; nb = 0; capn = 0; byte_v = 0; done = 0;
                while (!done) begin
                    if (a == 1 && b == 1) done = 1;  // TP_IDL
                    else if (a == b || a < 0 || b < 0) begin
                        fail($sformatf("bad bit cell (%0d,%0d) at bit %0d", a, b, nb));
                        done = 1;
                    end else begin
                        if (nb < 64) pre[nb] = b[0];
                        else begin
                            byte_v[(nb - 64) % 8] = b[0];
                            if ((nb - 64) % 8 == 7) begin cap[capn] = byte_v; capn++; end
                        end
                        nb++;
                        #50; a = lvl_now();
                        #50; b = lvl_now();
                    end
                end
                if (pre != 64'hD555_5555_5555_5555) fail($sformatf("preamble %h", pre));
                if ((nb - 64) % 8 != 0) fail($sformatf("%0d stray bits", (nb - 64) % 8));
                // TP_IDL: positive for 300 ns from its start, then idle
                #150;
                if (lvl_now() != 1) fail("TP_IDL too short");
                #100;
                if (lvl_now() != -1) fail("TP_IDL too long");
                cap_count++;
                begin
                    logic [31:0] c;
                    c = 32'hFFFFFFFF;
                    for (int k = 0; k < capn; k++) c = crc_upd(c, cap[k]);
                    if (c != 32'hDEBB20E3) fail($sformatf("frame %0d: bad FCS", cap_count));
                end
                wait (td_p == td_n);
            end
        end
    end

    // Wait for the next captured frame (or time out)
    task automatic expect_frame(input int timeout_us, output bit got);
        int start;
        start = cap_count;
        for (int t = 0; t < timeout_us * 10 && cap_count == start; t++) #100;
        got = (cap_count != start);
    endtask

    task automatic compare_ex(input string what);
        int bad;
        bad = -1;
        if (capn != exn + 4) begin
            fail($sformatf("%s: %0d bytes, expected %0d", what, capn, exn + 4));
        end else begin
            for (int k = exn - 1; k >= 0; k--) if (cap[k] !== ex[k]) bad = k;
            if (bad >= 0)
                fail($sformatf("%s: byte %0d is %h, expected %h", what, bad, cap[bad], ex[bad]));
            else
                $display("[%0t] %s: %0d bytes match", $time, what, capn);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Frames
    //-----------------------------------------------------------------------------------
    task automatic build_arp(input [31:0] target);
        for (int k = 0; k < 6; k++) pc[k] = 8'hFF;
        put_mac(6, PC_MAC); put16(12, 16'h0806);
        put16(14, 16'h0001); put16(16, 16'h0800); pc[18] = 8'd6; pc[19] = 8'd4;
        put16(20, 16'h0001);
        put_mac(22, PC_MAC); put_ip(28, PC_IP);
        for (int k = 0; k < 6; k++) pc[32+k] = 8'h00;
        put_ip(38, target);
        pcn = 42;
        while (pcn < 60) begin pc[pcn] = 8'h00; pcn++; end
        add_fcs(0);
    endtask

    task automatic expect_arp_reply();
        for (int k = 0; k < 60; k++) ex[k] = 8'h00;
        for (int k = 0; k < 6; k++) begin
            ex[k]    = PC_MAC[47-8*k -: 8];
            ex[6+k]  = MY_MAC[47-8*k -: 8];
            ex[22+k] = MY_MAC[47-8*k -: 8];
            ex[32+k] = PC_MAC[47-8*k -: 8];
        end
        ex[12] = 8'h08; ex[13] = 8'h06; ex[14] = 8'h00; ex[15] = 8'h01;
        ex[16] = 8'h08; ex[17] = 8'h00; ex[18] = 8'h06; ex[19] = 8'h04;
        ex[20] = 8'h00; ex[21] = 8'h02;
        for (int k = 0; k < 4; k++) begin
            ex[28+k] = MY_IP[31-8*k -: 8];
            ex[38+k] = PC_IP[31-8*k -: 8];
        end
        exn = 60;
    endtask

    task automatic build_ping(input int data_len, input [15:0] id, input [15:0] seq,
                              input bit corrupt);
        int ip_len;
        ip_len = 20 + 8 + data_len;
        put_mac(0, MY_MAC); put_mac(6, PC_MAC); put16(12, 16'h0800);
        pc[14] = 8'h45; pc[15] = 8'h00; put16(16, ip_len[15:0]);
        put16(18, 16'h1234); put16(20, 16'h4000); pc[22] = 8'd64; pc[23] = 8'd1;
        put16(24, 16'h0000); put_ip(26, PC_IP); put_ip(30, MY_IP);
        put16(24, csum_pc(14, 20));
        pc[34] = 8'd8; pc[35] = 8'd0; put16(36, 16'h0000); put16(38, id); put16(40, seq);
        for (int k = 0; k < data_len; k++) pc[42+k] = $urandom;
        put16(36, csum_pc(34, 8 + data_len));
        pcn = 14 + ip_len;
        add_fcs(corrupt);
        // Expected reply, built from scratch
        for (int k = 0; k < pcn - 4; k++) ex[k] = pc[k];
        for (int k = 0; k < 6; k++) begin
            ex[k] = PC_MAC[47-8*k -: 8]; ex[6+k] = MY_MAC[47-8*k -: 8];
        end
        for (int k = 0; k < 4; k++) begin
            ex[26+k] = MY_IP[31-8*k -: 8]; ex[30+k] = PC_IP[31-8*k -: 8];
        end
        ex[34] = 8'd0; ex[36] = 8'h00; ex[37] = 8'h00;
        {ex[36], ex[37]} = csum_ex(34, 8 + data_len);
        exn = pcn - 4;
    endtask

    //-----------------------------------------------------------------------------------
    // Sequence
    //-----------------------------------------------------------------------------------
    initial begin
        bit got;
        int good_sent, bad_sent;
        good_sent = 0; bad_sent = 0;

        begin : crc_check
            logic [31:0] c;
            string s;
            s = "123456789";
            c = 32'hFFFFFFFF;
            for (int k = 0; k < 9; k++) c = crc_upd(c, s[k]);
            if (~c != 32'hCBF43926) fail($sformatf("bench CRC %h", ~c));
        end

        #2000;

        // 1. Link pulses out
        wait (nlp_count >= 3);
        if (nlp_period_seen < NLP_PERIOD * 10 - 50 || nlp_period_seen > NLP_PERIOD * 10 + 50)
            fail($sformatf("link pulse period %0t", nlp_period_seen));
        else $display("[%0t] link pulses every %0.1f us", $time, nlp_period_seen / 1000.0);

        // 2. Link pulses in
        if (led[1]) fail("LD1 on before any link pulse");
        send_nlp(); #16000; send_nlp(); #1000;
        if (!led[1]) fail("LD1 off after link pulses");
        if (dut.w_good != 0 || dut.w_bad != 0) fail("link pulse counted as a frame");

        // 3. ARP request for us
        build_arp(MY_IP); send_pc(); good_sent++;
        expect_frame(250, got);
        if (!got) fail("no ARP reply");
        else begin expect_arp_reply(); compare_ex("ARP reply"); end

        // 4. ARP request for someone else
        #20000;
        build_arp(32'hC0_A8_0A_03); send_pc(); good_sent++;
        expect_frame(250, got);
        if (got) fail("answered an ARP request for another address");

        // 5. Ping, 56 bytes
        build_ping(56, 16'h0001, 16'h0001, 0); send_pc(); good_sent++;
        expect_frame(250, got);
        if (!got) fail("no ping reply (56)");
        else compare_ex("ping reply (56 bytes)");

        // 6. Ping with a bad FCS
        #20000;
        build_ping(56, 16'h0001, 16'h0002, 1); send_pc(); bad_sent++;
        expect_frame(250, got);
        if (got) fail("answered a frame with a bad FCS");

        // 7. Ping, 1000 bytes
        build_ping(1000, 16'h0001, 16'h0003, 0); send_pc(); good_sent++;
        expect_frame(1500, got);
        if (!got) fail("no ping reply (1000)");
        else compare_ex("ping reply (1000 bytes)");

        // 8. Both polarities swapped
        #20000;
        sw[1] = 1'b1; sw[2] = 1'b1; tx_invert_line = 1; rx_invert_line = 1;
        #1000;
        build_ping(64, 16'h0002, 16'h0001, 0); send_pc(); good_sent++;
        expect_frame(250, got);
        if (!got) fail("no ping reply with both polarities swapped");
        else compare_ex("ping reply (polarity swapped)");
        sw[1] = 1'b0; sw[2] = 1'b0; tx_invert_line = 0; rx_invert_line = 0;

        // 9. Beacon
        #20000;
        sw[0] = 1'b1;
        expect_frame(BEACON_PERIOD / 100 + 100, got);
        if (!got) fail("no beacon");
        else begin
            int seq0;
            for (int k = 0; k < 6; k++) begin
                if (cap[k] != 8'hFF) fail("beacon destination");
                if (cap[6+k] != MY_MAC[47-8*k -: 8]) fail("beacon source MAC");
            end
            if (capn != 66) fail($sformatf("beacon length %0d", capn));
            if ({cap[12], cap[13]} != 16'h0800 || cap[14] != 8'h45 || cap[23] != 8'h11)
                fail("beacon IPv4/UDP header");
            if (csum_cap(14, 20) != 16'h0000) fail("beacon IP checksum");
            for (int k = 0; k < 4; k++) begin
                if (cap[26+k] != MY_IP[31-8*k -: 8]) fail("beacon source IP");
                if (cap[30+k] != 8'hFF) fail("beacon destination IP");
            end
            if ({cap[34], cap[35], cap[36], cap[37]} != 32'h1388_1388) fail("beacon ports");
            if ({cap[16], cap[17]} != 16'd48 || {cap[38], cap[39]} != 16'd28)
                fail("beacon lengths");
            if ({cap[42], cap[43], cap[44], cap[45], cap[46], cap[47], cap[48], cap[49]}
                != "IADTM10T") fail("beacon tag");
            seq0 = {cap[50], cap[51], cap[52], cap[53]};
            if ({cap[54], cap[55]} != good_sent) fail($sformatf("beacon good %0d, sent %0d",
                                                       {cap[54], cap[55]}, good_sent));
            if ({cap[56], cap[57]} != bad_sent)  fail("beacon bad count");
            if ({cap[58], cap[59]} != 1)         fail("beacon ARP count");
            if ({cap[60], cap[61]} != 3)         fail("beacon ping count");
            $display("[%0t] beacon: seq %0d, good %0d, bad %0d, arp %0d, ping %0d", $time,
                     seq0, {cap[54], cap[55]}, {cap[56], cap[57]}, {cap[58], cap[59]},
                     {cap[60], cap[61]});
            expect_frame(BEACON_PERIOD / 100 + 100, got);
            if (!got) fail("no second beacon");
            else if ({cap[50], cap[51], cap[52], cap[53]} != seq0 + 1)
                fail("beacon sequence did not advance");
        end
        sw[0] = 1'b0;

        // LEDs that should have lit at some point are checked by the counters above.
        #5000;
        if (errors == 0) $display("SIMULATION PASS");
        else             $display("SIMULATION FAIL: %0d errors", errors);
        $finish;
    end

    initial begin
        #20_000_000;
        $display("SIMULATION FAIL: timeout");
        $finish;
    end

endmodule
`default_nettype wire
