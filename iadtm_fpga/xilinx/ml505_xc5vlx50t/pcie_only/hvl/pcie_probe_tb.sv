//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        pcie_probe_tb.sv
//  Module:      pcie_probe_tb
//  Description:
//      pcie_probe against lane symbols it did not make: a scrambler written as a Galois
//      register per bit (pcie_sniffer works a byte at a time) sends training sets, SKP
//      sets, DLLPs and TLPs both ways, then everything is read back through the JTAG
//      register models. The scrambler is first checked against the sequence the PCI
//      Express specification lists for data 00 (FF 17 C0 14 B2 E7 02 82 72 6E 28 A6).
//      The dump goes to probe_dump.txt in the form host/pcie_probe.py reads from OpenOCD,
//      and check_probe_dump.py checks what the host tool makes of it.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module pcie_probe_tb;
    logic core_clk = 1'b0, user_clk = 1'b0;
    initial forever begin                       // 250 and 62.5 MHz, edges together
        for (int n = 0; n < 4; n++) begin
            core_clk = 1'b1; if (n == 0) user_clk = 1'b1; if (n == 2) user_clk = 1'b0;
            #2 core_clk = 1'b0; #2;
        end
    end

    logic        k [2];                         // 0 received, 1 transmitted
    logic [7:0]  d [2];
    logic [3:0]  ltssm = 4'd0;
    logic        up = 1'b0;
    logic [7:0]  dl = 8'd0, vc = 8'd0, tc = 8'd0;
    logic [9:0]  stats = '0;
    logic [6:0]  err = '0;
    logic [6:0]  sel = '0;
    logic [11:0] credit, credit_d;
    int          errors = 0, checks = 0;

    pcie_probe dut
    (   .i_core_clk ( core_clk ), .i_user_clk ( user_clk ), .i_rx_k ( k[0] ), .i_rx_data ( d[0] ),
        .i_tx_k ( k[1] ), .i_tx_data ( d[1] ), .i_ltssm ( ltssm ), .i_mac_link_up ( up ),
        .i_dl_up_down ( dl ), .i_vc_status ( vc ), .i_tc_status ( tc ), .i_dll_error ( err ),
        .i_mac_error ( 2'b00 ), .i_stats ( stats ), .i_live ( 16'h07FF ),
        .i_credit_sel ( sel ), .i_credit ( credit ));

    // The hard block's credit port: data two user clocks after the select.
    always @(posedge user_clk) begin
        sel <= {sel[6:2] + 5'd1, 2'b00};
        credit_d <= 12'h100 + 12'(sel[6:2]) * 12'd3;
        credit   <= credit_d;
    end

    function automatic void check(input bit ok, input string msg);
        checks++;
        if (!ok) begin errors++; $display("[FAIL] %s", msg); end
    endfunction

    // One bit at a time, each bit of the polynomial written out.
    logic [15:0] lfsr [2];
    function automatic logic [7:0] next_byte(input int way);
        logic [7:0] b;
        for (int n = 0; n < 8; n++) begin
            logic fb;
            fb = lfsr[way][15];
            b[n] = fb;
            lfsr[way] = {lfsr[way][14:5], lfsr[way][4] ^ fb, lfsr[way][3] ^ fb, lfsr[way][2] ^ fb,
                         lfsr[way][1:0], fb};
        end
        return b;
    endfunction

    task automatic sym(input int way, input logic is_k, input logic [7:0] v, input bit scramble = 1);
        logic [7:0] m;
        if (is_k && v == 8'hBC)      begin lfsr[way] = 16'hFFFF; m = v; end
        else if (is_k && v == 8'h1C) m = v;
        else begin
            m = next_byte(way);
            m = (is_k || !scramble) ? v : (v ^ m);
        end
        k[way] <= is_k;
        d[way] <= m;
        @(posedge core_clk);
    endtask

    task automatic idle(input int way, input int n); repeat (n) sym(way, 0, 8'h00); endtask
    task automatic skp(input int way); sym(way, 1, 8'hBC); repeat (3) sym(way, 1, 8'h1C); endtask
    task automatic ts1(input int way);          // ordered-set data is not scrambled
        sym(way, 1, 8'hBC); sym(way, 1, 8'hF7); sym(way, 1, 8'hF7);
        sym(way, 0, 8'h20, 0); sym(way, 0, 8'h02, 0); sym(way, 0, 8'h00, 0);
        repeat (10) sym(way, 0, 8'h4A, 0);
    endtask

    function automatic logic [15:0] dllp_crc(input logic [31:0] b);
        logic [15:0] c = 16'hFFFF;              // x^16+x^12+x^3+x+1, bit 0 first
        for (int n = 0; n < 32; n++)
            c = (c[15] ^ b[n]) ? ({c[14:0], 1'b0} ^ 16'h100B) : {c[14:0], 1'b0};
        for (int n = 0; n < 16; n++) dllp_crc[n] = ~c[15 - n];
    endfunction
    // Bytes in order in b[7:0], b[15:8], ...
    task automatic dllp(input int way, input logic [31:0] b);
        logic [15:0] c;
        c = dllp_crc(b);
        sym(way, 1, 8'h5C);
        for (int n = 0; n < 4; n++) sym(way, 0, b[8*n +: 8]);
        sym(way, 0, c[7:0]); sym(way, 0, c[15:8]);
        sym(way, 1, 8'hFD);
    endtask
    function automatic logic [31:0] fc(input logic [3:0] kind, input logic [7:0] h, input logic [11:0] dat);
        return {dat[7:0], h[1:0], 2'b00, dat[11:8], 2'b00, h[7:2], kind, 4'h0};
    endfunction
    function automatic logic [31:0] crc32(input logic [7:0] q [$]);
        logic [31:0] c = 32'hFFFF_FFFF;
        foreach (q[i]) begin
            c ^= {24'd0, q[i]};
            repeat (8) c = c[0] ? ((c >> 1) ^ 32'hEDB8_8320) : (c >> 1);
        end
        return ~c;
    endfunction
    task automatic tlp(input int way, input logic [11:0] seq, input logic [31:0] dws [$], input bit nullify = 0);
        logic [7:0] q [$];
        logic [31:0] c;
        q = {8'(seq >> 8), 8'(seq)};
        foreach (dws[i]) for (int n = 3; n >= 0; n--) q.push_back(dws[i][8*n +: 8]);
        c = crc32(q);
        if (nullify) c = ~c;
        for (int n = 0; n < 4; n++) q.push_back(c[8*n +: 8]);
        sym(way, 1, 8'hFB);
        foreach (q[i]) sym(way, 0, q[i]);
        sym(way, 1, nullify ? 8'hFE : 8'hFD);
    endtask

    // JTAG
    task automatic scan(input int chain, input int w, input logic [1791:0] tx, output logic [1791:0] rx);
        bscan_sim_pkg::chain = chain; bscan_sim_pkg::sel = 1'b1; rx = '0;
        bscan_sim_pkg::capture = 1'b1; #40 bscan_sim_pkg::drck = 1'b1; #40 bscan_sim_pkg::drck = 1'b0;
        bscan_sim_pkg::capture = 1'b0; bscan_sim_pkg::shift = 1'b1;
        for (int n = 0; n < w; n++) begin
            bscan_sim_pkg::tdi = tx[n]; #40 rx[n] = bscan_sim_pkg::tdo;
            bscan_sim_pkg::drck = 1'b1; #40 bscan_sim_pkg::drck = 1'b0;
        end
        bscan_sim_pkg::shift = 1'b0; #40 bscan_sim_pkg::update = 1'b1; #100 bscan_sim_pkg::update = 1'b0; #200;
    endtask
    logic [1791:0] st, en;
    function automatic logic [31:0] word(input int n); return st[32*n +: 32]; endfunction
    int fd;
    task automatic dump(input int mem, input int len);
        for (int n = 0; n <= len; n++) begin    // each scan returns the previous selection
            scan(3, 88, 1792'({1'b0, 3'(mem), 12'(n), 8'hA7}), en);
            if (n > 0) begin
                check(en[87:72] == {1'b0, 3'(mem), 12'(n - 1)}, $sformatf("entry address %h", en[87:72]));
                $fdisplay(fd, "ENTRY %022h", en[87:0]);
            end
        end
    endtask

    logic [7:0] known [12] = '{8'hFF, 8'h17, 8'hC0, 8'h14, 8'hB2, 8'hE7, 8'h02, 8'h82, 8'h72, 8'h6E, 8'h28, 8'hA6};
    initial begin
        k = '{0, 0}; d = '{0, 0}; lfsr = '{16'hFFFF, 16'hFFFF};
        foreach (known[i]) begin
            logic [7:0] b;
            b = next_byte(0);
            check(b == known[i], $sformatf("scrambler byte %0d: %h, expected %h", i, b, known[i]));
        end
        repeat (20) @(posedge core_clk);
        // Training, then a packet that the link-up must wipe from the memories.
        ltssm <= 4'd2; repeat (4) ts1(0); dllp(0, 32'h0); ltssm <= 4'd3; repeat (4) ts1(0);
        up <= 1'b1; ltssm <= 4'd4; skp(0); skp(1); idle(0, 20);
        fork
            begin                               // received: InitFC1, InitFC2, a TLP, UpdateFC
                for (int r = 0; r < 3; r++) begin
                    dllp(0, fc(4'h4, 8'd32, 12'd180)); dllp(0, fc(4'h5, 8'd16, 12'd0)); dllp(0, fc(4'h6, 8'd0, 12'd0));
                    idle(0, 5); skp(0);
                end
                dllp(0, fc(4'hC, 8'd32, 12'd180)); dllp(0, fc(4'hD, 8'd16, 12'd0)); dllp(0, fc(4'hE, 8'd0, 12'd0));
                idle(0, 30);
                tlp(0, 12'd0, {32'h0400_0001, 32'h0000_000F, 32'h0300_0000});   // CfgRd0 03:00.0 reg 0
                idle(0, 3);
                tlp(0, 12'd1, {32'h0400_0001, 32'h0000_010F, 32'h0300_0008}, 1);
                sym(0, 1, 8'h5C); sym(0, 0, 8'h80); skp(0);                     // a DLLP cut short
                dllp(0, fc(4'h8, 8'd33, 12'd184));
            end
            begin                               // transmitted: InitFC1, then an Ack and a completion
                for (int r = 0; r < 2; r++) begin
                    dllp(1, fc(4'h4, 8'd8, 12'd64)); dllp(1, fc(4'h5, 8'd8, 12'd1)); dllp(1, fc(4'h6, 8'd0, 12'd0));
                end
                idle(1, 60); skp(1); idle(1, 200);
                dllp(1, 32'h0000_0000);
                tlp(1, 12'd0, {32'h4A00_0001, 32'h0300_0004, 32'h0000_0000, 32'hEE10_0700});
            end
        join
        dl <= 8'h01; repeat (10) @(posedge core_clk); vc <= 8'h01; tc <= 8'h01;
        repeat (3) begin stats <= 10'h001; @(posedge core_clk); end
        stats <= 10'h000; err <= 7'h10; @(posedge core_clk); err <= '0;
        repeat (700) @(posedge core_clk);       // every credit select comes round
        repeat (60) begin ltssm <= ltssm ^ 4'd1; repeat (3) @(posedge core_clk); end

        scan(2, 1792, '0, st);
        check(word(0) == 32'hB7E1_0001, $sformatf("signature %h", word(0)));
        check(word(1) == {11'd0, 1'b1, 4'd4, 16'h07FF}, $sformatf("live %h", word(1)));
        check(word(2) == 32'h0101_0100, $sformatf("state %h", word(2)));
        check(word(4) == 3 && word(5) == 0 && word(18) == 1, "statistics and error counts");
        check(word(22) == 1 && word(24) == 9 && word(25) == 3 && word(26) == 2 && word(28) == 1 && word(29) == 1 &&
              word(30) == 1 && word(23) == 0 && word(27) == 0,
              $sformatf("rx kinds %h", st[32*22 +: 288]));
        check(word(32) == 1 && word(34) == 6 && word(35) == 0 && word(38) == 1 && word(40) == 0, "tx kinds");
        for (int n = 0; n < 32; n++)
            check(st[32*42 + 12*n +: 12] == 12'h100 + 12'(n * 3), $sformatf("credit %0d = %h", n, st[32*42 + 12*n +: 12]));
        fd = $fopen("probe_dump.txt", "w");
        $fdisplay(fd, "STATUS %0448h", st);
        dump(0, word(31)[15:0]); dump(1, word(31)[31:16]);
        dump(2, word(41)[15:0]); dump(3, word(41)[31:16]);
        dump(4, word(3)[31:16]);
        $fclose(fd);
        // 0xA5 empties everything.
        scan(3, 88, 1792'(8'hA5), en); #500;
        scan(2, 1792, '0, st);
        check(word(31) == 0 && word(41) == 0 && word(3)[31:16] == 0, "cleared");
        // The state log keeps the first 256 changes and the latest after that.
        repeat (600) begin ltssm <= ltssm ^ 4'd1; repeat (3) @(posedge core_clk); end
        scan(2, 1792, '0, st);
        check(word(3)[31:16] == 600, $sformatf("log count %0d", word(3)[31:16]));
        begin
            logic [39:0] t255, t256;
            logic [39:0] t511;
            scan(3, 88, 1792'({16'h40FF, 8'hA7}), en); scan(3, 88, 1792'({16'h4100, 8'hA7}), en); t255 = en[39:0];
            scan(3, 88, 1792'({16'h41FF, 8'hA7}), en); t256 = en[39:0];
            scan(3, 88, '0, en); t511 = en[39:0];
            // 600 changes: entry 256 holds change 512, entry 511 change 511.
            check(t256 - t511 == 3 && t511 - t255 == 256 * 3, $sformatf("log wrap %0d %0d %0d", t255, t256, t511));
        end
        if (errors == 0) $display("SIMULATION PASS: pcie_probe, %0d checks", checks);
        else $display("SIMULATION FAIL: %0d of %0d checks", errors, checks);
        $finish;
    end
    initial begin #20ms $display("[TIMEOUT]"); $finish; end
endmodule
