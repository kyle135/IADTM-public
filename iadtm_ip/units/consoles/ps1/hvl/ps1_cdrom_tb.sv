//---------------------------------------------------------------------------------------
// File Name: ps1_cdrom_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: Bench for the CD-ROM drive: ps1_cdrom with ps1_cd_disc_model
//      Drives the registers as a program does (the bus held until acknowledged, as ps1_cpu
//      holds it; DMA words every 5 clocks, ps1_dma's fastest) and checks, against psx-spx:
//      each command's responses, errors and parameter counts; sector data in both sizes by
//      byte, halfword and DMA, the padding, the request bit; the sector rate at both
//      speeds; what a slow CPU loses; Pause, Stop, Init and seeks with their status bits;
//      GetlocL, GetlocP (in a pregap too), GetTD and GetQ (every point, the lead-in's A0h-A2h,
//      the peak byte, its errors and timeout); audio samples, volumes, mute, report
//      and autopause; real-time audio sectors; XA-ADPCM (every coding, the filter, ADPBUSY,
//      ADPCTL's mute; the outputs written to +XA_LOG for sw/tools/ps1_xa_ref.py --check);
//      an audio disc, no disc, an unlicensed one; and the door. Delays are cut except the sector and sample times.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_cdrom_tb;
    localparam int SECTOR = 451584, SAMPLE = 768, LEADOUT = 420;

    logic        clk, rst_n;
    logic        sel, we, re, ack, irq;
    logic [31:0] wdat, rdat;
    logic [ 3:0] be;
    logic        dma_rd, dma_req, av;
    logic [31:0] dma_dat;
    logic [15:0] al, ar;
    logic        present, req, hdr, iv, audio_disc, bad_magic;
    logic [31:0] region;
    logic [19:0] lba;
    logic [ 7:0] id;
    int          reqs, checks, errors;

    always #5 clk = ~clk;

    ps1_cdrom #(.ACK_CLKS ( 300 ), .INIT_ACK_CLKS ( 600 ), .INT_GAP_CLKS ( 100 ), .GETID_CLKS ( 500 ),
                .PAUSED_CLKS ( 200 ), .PAUSE_CLKS ( 4000 ), .STOP_CLKS ( 8000 ), .INIT_CLKS ( 5000 ),
                .SPIN_CLKS ( 9000 ), .SEEK_CLKS ( 3000 ), .GETQ_TIMEOUT_CLKS ( 30000 )) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( sel ), .i_wdat ( wdat ), .i_byte_en ( be ), .i_we ( we ), .i_re ( re ),
        .o_rdat ( rdat ), .o_ack ( ack ),
        .i_dma_rd ( dma_rd ), .o_dma_rdat ( dma_dat ), .o_dma_req ( dma_req ),
        .o_cdda_l ( al ), .o_cdda_r ( ar ), .o_cdda_valid ( av ),
        .i_img_present ( present ), .o_img_req ( req ), .o_img_hdr ( hdr ), .o_img_lba ( lba ),
        .i_img_valid ( iv ), .i_img_data ( id ), .o_irq ( irq ));

    ps1_cd_disc_model u_disc (
        .i_clk ( clk ), .i_audio ( audio_disc ), .i_region ( region ), .i_bad_magic ( bad_magic ),
        .i_req ( req ), .i_hdr ( hdr ), .i_lba ( lba ), .o_valid ( iv ), .o_data ( id ), .o_reqs ( reqs ));

    //-----------------------------------------------------------------------------------
    //  Checks and bus accesses
    //-----------------------------------------------------------------------------------
    task automatic check(input string what, input logic [31:0] got, input logic [31:0] want);
        checks++;
        if (got !== want) begin
            errors++;
            if (errors < 40) $display("FAIL: %s: %h, expected %h (%0t)", what, got, want, $time);
        end
    endtask

    task automatic bus_wr(input int lane, input logic [7:0] v);
        @(negedge clk);
        sel = 1; we = 1; be = 4'(1 << lane); wdat = {4{v}};
        do @(negedge clk); while (!ack);
        sel = 0; we = 0;
    endtask
    task automatic bus_rd(input logic [3:0] lanes, output logic [31:0] v);
        int t;
        @(negedge clk);
        sel = 1; re = 1; be = lanes; t = 0;
        do begin @(negedge clk); t++; end while (!ack && t < 100);
        if (!ack) check("bus read acknowledged", 0, 1);
        v = rdat; sel = 0; re = 0;
        @(negedge clk);
    endtask
    task automatic rd(input int lane, output logic [7:0] v);
        logic [31:0] w;
        bus_rd(4'(1 << lane), w);
        v = w[8 * lane +: 8];
    endtask
    task automatic bank(input int b);
        bus_wr(0, 8'(b));
    endtask
    task automatic status(output logic [7:0] v);
        rd(0, v);
    endtask

    logic [7:0] par [$];
    logic [7:0] rsp [16];
    int         nrsp;
    task automatic send(input logic [7:0] c);
        bank(0);
        foreach (par[i]) bus_wr(2, par[i]);
        bus_wr(1, c);
        par.delete();
    endtask
    // Wait for an interrupt, read the response, leave it unacknowledged
    task automatic take(output int n, input int limit = 10000000);
        int         t;
        logic [7:0] v;
        t = 0;
        while (!irq && t < limit) begin @(negedge clk); t++; end
        if (!irq) begin n = 0; nrsp = 0; return; end
        bank(1);
        rd(3, v);
        n    = int'(v[2:0]);
        nrsp = 0;
        status(v);
        while (v[5] && nrsp < 16) begin
            rd(1, rsp[nrsp]);
            nrsp++;
            status(v);
        end
    endtask
    task automatic ackint();
        bank(1);
        bus_wr(3, 8'h07);
        bank(0);
    endtask
    // Wait for interrupt `want` with the given response, and acknowledge it
    task automatic expect_int(input string what, input int want, input logic [7:0] r []);
        int n;
        take(n);
        check({what, ": interrupt"}, n, want);
        check({what, ": length"}, nrsp, r.size());
        foreach (r[i]) if (i < nrsp) check($sformatf("%s: byte %0d", what, i), 32'(rsp[i]), 32'(r[i]));
        ackint();
    endtask
    task automatic quiet(input string what, input int clks);
        repeat (clks) begin
            @(negedge clk);
            if (irq) begin check({what, ": no interrupt"}, 1, 0); return; end
        end
        check({what, ": no interrupt"}, 0, 0);
    endtask
    function automatic logic [7:0] bcd(input int v);
        return 8'((v / 10) * 16 + v % 10);
    endfunction
    task automatic setloc(input int n);
        int f;
        f = n + 150;
        par = '{bcd(f / 4500), bcd(f / 75 % 60), bcd(f % 75)};
        send(8'h02);
        take(f);
        check("Setloc", f, 3);
        ackint();
    endtask
    task automatic setmode(input logic [7:0] m);
        int n;
        par = '{m};
        send(8'h0E);
        take(n);
        check("Setmode", n, 3);
        ackint();
    endtask

    // Data of sector n from byte `first`: by bytes (0), halfwords (1) or DMA words (2)
    task automatic data(input int n, input int first, input int len, input int how);
        logic [31:0] w;
        logic [ 7:0] v;
        int          bad;
        bad = 0;
        bank(0);
        bus_wr(3, 8'h80);
        if (how == 2) begin
            while (!dma_req) @(negedge clk);
            for (int i = 0; i < len; i += 4) begin
                @(negedge clk); dma_rd = 1; #1 w = dma_dat;
                @(negedge clk); dma_rd = 0;
                repeat (3) @(negedge clk);
                for (int b = 0; b < 4; b++) if (w[8 * b +: 8] !== u_disc.sector(n, first + i + b)) bad++;
            end
        end else if (how == 1) begin
            for (int i = 0; i < len; i += 2) begin
                bus_rd(4'b1100, w);
                if (w[31:16] !== {u_disc.sector(n, first + i + 1), u_disc.sector(n, first + i)}) bad++;
            end
        end else begin
            for (int i = 0; i < len; i++) begin
                rd(2, v);
                if (v !== u_disc.sector(n, first + i)) bad++;
            end
        end
        check($sformatf("sector %0d data, %0d bytes, way %0d", n, len, how), bad, 0);
        status(v);
        check("data FIFO empty", 32'(v[6]), 0);
    endtask

    // The samples going out, and when
    int          ntick, tlast, cyc, tick_bad;
    logic [15:0] ql [$], qr [$];
    logic        rec;
    always @(posedge clk) begin
        cyc <= cyc + 1;
        if (av) begin
            if (rec) begin ql.push_back(al); qr.push_back(ar); end
            if (rec && ntick > 0 && cyc - tlast != SAMPLE) tick_bad++;
            tlast <= cyc; ntick <= rec ? ntick + 1 : 0;
        end
    end

    // XA-ADPCM: the decoder's steps for ps1_xa_ref.py (+XA_LOG): R reset, D drop, X sector
    // moved in (its LBA), O an output computed. In the XA section (xa_chk) each output played
    // must be the next one computed (volumes 80h, 00h), or zero with ADPCTL's mute.
    int          xa_fd, xa_outs, xa_played, xa_nz, xa_bad, xa_lost, xa_other;
    int          xa_lba [4];
    logic [ 7:0] xa_codings;
    logic        xa_chk, xa_mix, xa_mute;
    logic [15:0] xq_l [$], xq_r [$];
    logic [15:0] xa_l, xa_r;
    always @(posedge clk) if (rst_n) begin
        if (dut.w_rx_take && dut.w_rx_xa) xa_lba[dut.r_rx_slot] <= int'(dut.r_fetch);
        if (dut.w_xa_rst) begin $fdisplay(xa_fd, "R"); xq_l.delete(); xq_r.delete(); end
        if (dut.w_xa_drop) begin
            $fdisplay(xa_fd, "D");
            if (dut.r_xo_v) xa_lost++;
            xq_l.delete(); xq_r.delete();
        end
        if (dut.w_xa_move) begin
            $fdisplay(xa_fd, "X %0d", xa_lba[dut.r_xnslot]);
            if (xa_chk) begin
                xa_codings[{dut.r_xnci[4], dut.r_xnci[2], dut.r_xnci[0]}] <= 1'b1;
                if (xa_lba[dut.r_xnslot] % 16 != 7) xa_other++;     // channel 1's
            end
        end
        if (int'(dut.r_xe) == 8) begin                      // XE_OUT
            $fdisplay(xa_fd, "O %h %h", dut.r_xo_l, dut.r_xo_r);
            xa_outs++;
            xq_l.push_back(dut.r_xo_l); xq_r.push_back(dut.r_xo_r);
        end
        if (dut.r_mix_on && dut.r_mix == 3'd1 && dut.r_mix_x) begin
            xa_mix <= 1'b1;
            xa_l   <= xq_l.size() ? xq_l.pop_front() : 16'hDEAD;
            xa_r   <= xq_r.size() ? xq_r.pop_front() : 16'hDEAD;
        end
        if (av) begin
            xa_mix <= 1'b0;
            if (xa_mix && xa_chk) begin
                xa_played++;
                if (xa_mute ? ({al, ar} != 32'd0) : ((al != xa_l) || (ar != xa_r))) xa_bad++;
                if (!xa_mute && (al != 16'd0)) xa_nz++;
            end
        end
    end

    task automatic disc(input logic a, input logic [31:0] r, input logic bad);
        present = 0; audio_disc = a; region = r; bad_magic = bad;
        rst_n = 0; repeat (12000) @(negedge clk);           // (the model ends its sector)
        rst_n = 1; repeat (5) @(negedge clk);
        bank(1); bus_wr(2, 8'h1F); bank(0);
        present = 1;
        repeat (4000) @(negedge clk);
    endtask

    int          n, k, t0, t1, m;
    logic [ 7:0] v;
    logic [31:0] w;
    logic [15:0] x;
    initial begin
        clk = 0; rst_n = 0; sel = 0; we = 0; re = 0; be = 0; wdat = 0; dma_rd = 0; present = 0;
        audio_disc = 0; bad_magic = 0; region = "AECS"; checks = 0; errors = 0; rec = 0; cyc = 0;
        ntick = 0; tlast = 0; tick_bad = 0;
        xa_outs = 0; xa_other = 0; xa_played = 0; xa_nz = 0; xa_bad = 0; xa_lost = 0; xa_codings = 0;
        xa_chk = 0; xa_mix = 0; xa_mute = 0;
        begin
            string fn;
            if (!$value$plusargs("XA_LOG=%s", fn)) fn = "xa_log.txt";
            xa_fd = $fopen(fn, "w");
        end

        //-------------------------------------------------------------------------------
        // No disc
        //-------------------------------------------------------------------------------
        repeat (5) @(negedge clk); rst_n = 1;
        bank(1); bus_wr(2, 8'h1F); bank(0);
        send(8'h01); expect_int("Nop, no disc", 3, '{8'h00});
        send(8'h13); expect_int("GetTN, no disc", 5, '{8'h01, 8'h80});
        send(8'h1A); expect_int("GetID, no disc", 3, '{8'h00});
        expect_int("GetID second, no disc", 5, '{8'h08, 8'h40, 0, 0, 0, 0, 0, 0});

        //-------------------------------------------------------------------------------
        // A licensed disc: commands without the drive moving
        //-------------------------------------------------------------------------------
        disc(0, "AECS", 0);                                 // "SCEA"
        status(v); check("status at rest", 32'(v), 8'h18);
        send(8'h01);
        status(v); check("busy after a command", 32'(v[7]), 1);
        t0 = cyc;
        take(n); check("Nop", n, 3); check("Nop status", 32'(rsp[0]), 8'h02); check("Nop length", nrsp, 1);
        check("Nop: response time", 32'(cyc - t0 > 250 && cyc - t0 < 400), 1);
        status(v); check("not busy with its interrupt", 32'(v[7]), 0);
        // a command while the interrupt stands waits for the acknowledge
        send(8'h13);
        repeat (2000) @(negedge clk);
        status(v); check("command held back", 32'(v[7]), 1);
        ackint();
        expect_int("GetTN", 3, '{8'h02, 8'h01, 8'h04});
        // 16 response reads: the rest 0, then around again; after the acknowledge 0
        send(8'h13); take(n);
        for (int i = 3; i < 16; i++) begin rd(1, v); check("response padding", 32'(v), 0); end
        rd(1, v); check("response again", 32'(v), 8'h02);
        rd(1, v); check("response again", 32'(v), 8'h01);
        ackint();
        rd(1, v); check("response after acknowledge", 32'(v), 0);
        // interrupt enable
        bank(1); bus_wr(2, 8'h00); bank(0);
        send(8'h01); repeat (600) @(negedge clk);
        check("disabled interrupt", 32'(irq), 0);
        bank(1); rd(3, v); check("its flag", 32'(v), 8'hE3); bus_wr(2, 8'h1F);
        check("enabled", 32'(irq), 1); ackint();

        send(8'h1A); expect_int("GetID", 3, '{8'h02});
        expect_int("GetID second", 2, '{8'h02, 8'h00, 8'h20, 8'h00, "S", "C", "E", "A"});
        par = '{8'h00}; send(8'h14); expect_int("GetTD 0", 3, '{8'h02, 8'h00, 8'h07});       // 570 frames
        par = '{8'h01}; send(8'h14); expect_int("GetTD 1", 3, '{8'h02, 8'h00, 8'h02});
        par = '{8'h02}; send(8'h14); expect_int("GetTD 2", 3, '{8'h02, 8'h00, 8'h06});       // 500
        par = '{8'h04}; send(8'h14); expect_int("GetTD 4", 3, '{8'h02, 8'h00, 8'h07});       // 550
        par = '{8'h05}; send(8'h14); expect_int("GetTD 5", 5, '{8'h03, 8'h10});
        par = '{8'h0A}; send(8'h14); expect_int("GetTD 0Ah", 5, '{8'h03, 8'h10});
        // GetQ: INT3, then after a seek to the lead-in INT2 with the point's subchannel Q
        // {ADR/control, TNO, point, 00 00 00, 00, PMIN PSEC PFRAME} and the peak's low byte
        par = '{8'h01, 8'h01}; send(8'h1D); expect_int("GetQ 1", 3, '{8'h02});
        t0 = cyc;
        expect_int("GetQ 1 second", 2, '{8'h41, 8'h00, 8'h01, 0, 0, 0, 0, 8'h00, 8'h02, 8'h00, 8'h00});
        check("GetQ: a seek to the lead-in first", 32'(cyc - t0 >= 3000), 1);
        par = '{8'h01, 8'h02}; send(8'h1D); expect_int("GetQ 2", 3, '{8'h02});
        expect_int("GetQ 2 second", 2, '{8'h01, 8'h00, 8'h02, 0, 0, 0, 0, 8'h00, 8'h06, 8'h50, 8'h00});
        par = '{8'h01, 8'h04}; send(8'h1D); expect_int("GetQ 4", 3, '{8'h02});
        expect_int("GetQ 4 second", 2, '{8'h01, 8'h00, 8'h04, 0, 0, 0, 0, 8'h00, 8'h07, 8'h25, 8'h00});
        par = '{8'h01, 8'hA0}; send(8'h1D); expect_int("GetQ A0h", 3, '{8'h02});
        expect_int("GetQ A0h second", 2, '{8'h41, 8'h00, 8'hA0, 0, 0, 0, 0, 8'h01, 8'h20, 8'h00, 8'h00});
        par = '{8'h01, 8'hA1}; send(8'h1D); expect_int("GetQ A1h", 3, '{8'h02});
        expect_int("GetQ A1h second", 2, '{8'h01, 8'h00, 8'hA1, 0, 0, 0, 0, 8'h04, 8'h00, 8'h00, 8'h00});
        par = '{8'h01, 8'hA2}; send(8'h1D); expect_int("GetQ A2h", 3, '{8'h02});
        expect_int("GetQ A2h second", 2, '{8'h01, 8'h00, 8'hA2, 0, 0, 0, 0, 8'h00, 8'h07, 8'h45, 8'h00});
        // no such point, or ADR 2: the timeout, then INT5
        par = '{8'h01, 8'h05}; send(8'h1D); expect_int("GetQ 5", 3, '{8'h02});
        t0 = cyc;
        expect_int("GetQ 5 second", 5, '{8'h06, 8'h04});
        check("GetQ 5: after the timeout", 32'(cyc - t0 >= 30000), 1);
        par = '{8'h01, 8'h00}; send(8'h1D); expect_int("GetQ 0", 3, '{8'h02});
        expect_int("GetQ 0 second", 5, '{8'h06, 8'h04});
        par = '{8'h01, 8'h0A}; send(8'h1D); expect_int("GetQ 0Ah", 3, '{8'h02});
        expect_int("GetQ 0Ah second", 5, '{8'h06, 8'h04});
        par = '{8'h02, 8'h01}; send(8'h1D); expect_int("GetQ ADR 2", 3, '{8'h02});
        expect_int("GetQ ADR 2 second", 5, '{8'h06, 8'h04});
        par = '{8'h01}; send(8'h1D); expect_int("GetQ, one parameter", 5, '{8'h03, 8'h20});
        par = '{8'h20}; send(8'h19); expect_int("Test 20h", 3, '{8'h95, 8'h05, 8'h16, 8'hC1});
        par = '{8'h22}; send(8'h19); expect_int("Test 22h", 3, '{"f", "o", "r", " ", "U", "/", "C"});
        par = '{8'h25}; send(8'h19); expect_int("Test 25h", 3, '{"C", "X", "D", "1", "1", "9", "9", "B", "Q"});
        par = '{8'h99}; send(8'h19); expect_int("Test 99h", 5, '{8'h03, 8'h10});
        // Errors
        send(8'h00); expect_int("command 00h", 5, '{8'h03, 8'h40});
        send(8'h50); expect_int("command 50h", 5, '{8'h03, 8'h40});
        send(8'hFF); expect_int("command FFh", 5, '{8'h03, 8'h40});
        par = '{8'h00}; send(8'h02); expect_int("Setloc, one parameter", 5, '{8'h03, 8'h20});
        par = '{8'h00}; send(8'h01); expect_int("Nop, one parameter", 5, '{8'h03, 8'h20});
        par = '{8'h00, 8'h60, 8'h00}; send(8'h02); expect_int("Setloc 60 s", 5, '{8'h03, 8'h10});
        par = '{8'h00, 8'h02, 8'h75}; send(8'h02); expect_int("Setloc 75 f", 5, '{8'h03, 8'h10});
        par = '{8'h0A, 8'h02, 8'h00}; send(8'h02); expect_int("Setloc 0Ah m", 5, '{8'h03, 8'h10});
        send(8'h07); expect_int("MotorOn, on", 5, '{8'h03, 8'h20});
        send(8'h04); expect_int("Forward, not playing", 5, '{8'h03, 8'h80});
        send(8'h10); expect_int("GetlocL, nothing read", 5, '{8'h03, 8'h80});
        par = '{8'h00}; send(8'h12); expect_int("SetSession 0", 5, '{8'h03, 8'h10});
        par = '{8'h01}; send(8'h12); expect_int("SetSession 1", 3, '{8'h02}); expect_int("its second", 2, '{8'h02});
        par = '{8'h02}; send(8'h12); expect_int("SetSession 2", 3, '{8'h02}); expect_int("its second", 5, '{8'h06, 8'h40});
        // Getparam: mode, filter
        setmode(8'hA8);
        par = '{8'h12, 8'h34}; send(8'h0D); expect_int("Setfilter", 3, '{8'h02});
        send(8'h0F); expect_int("Getparam", 3, '{8'h02, 8'hA8, 8'h00, 8'h12, 8'h34});
        send(8'h0A); expect_int("Init", 3, '{8'h02});
        send(8'h0A);                                        // dropped while the first is under way
        expect_int("Init second", 2, '{8'h02});
        quiet("the second Init", 8000);
        send(8'h0F); expect_int("Getparam after Init", 3, '{8'h02, 8'h20, 8'h00, 8'h12, 8'h34});

        //-------------------------------------------------------------------------------
        // Reading, double speed, 2048 bytes
        //-------------------------------------------------------------------------------
        setmode(8'h80);
        setloc(16);
        send(8'h06); expect_int("ReadN", 3, '{8'h02});
        send(8'h01); expect_int("Nop while seeking", 3, '{8'h42});
        send(8'h09); expect_int("Pause while seeking", 5, '{8'h43, 8'h80});
        send(8'h10); expect_int("GetlocL while seeking", 5, '{8'h43, 8'h80});
        for (int i = 0; i < 5; i++) begin
            take(n); check("INT1", n, 1); check("INT1 status", 32'(rsp[0]), 8'h22);
            t1 = cyc;
            if (i > 1) check("double-speed sector time", 32'((t1 - t0) > SECTOR / 2 - 500 && (t1 - t0) < SECTOR / 2 + 500), 1);
            t0 = t1;
            ackint();
            data(16 + i, 24, 2048, i % 3);
            if (i == 0) begin                               // past the end: the byte 8 from it
                for (int j = 0; j < 3; j++) begin
                    rd(2, v); check("padding", 32'(v), 32'(u_disc.sector(16, 24 + 2040)));
                end
                bus_wr(3, 8'h00);
            end
        end
        send(8'h10); expect_int("GetlocL", 3, '{8'h00, 8'h02, 8'h20, 8'h02, 8'h01, 8'd20, 8'h08, 8'h00});
        send(8'h11); expect_int("GetlocP", 3, '{8'h01, 8'h01, 8'h00, 8'h00, 8'h20, 8'h00, 8'h02, 8'h20});
        // ReadN again, nothing pending: it reads on; then a slow CPU: the sector of the
        // standing INT1 (22), then the newest (27), then on from there
        send(8'h06); expect_int("ReadN while reading", 3, '{8'h22});
        take(n); check("INT1 21", n, 1); ackint(); data(21, 24, 2048, 2);
        take(n); check("INT1 22", n, 1);
        repeat (5 * SECTOR / 2 + SECTOR / 4) @(negedge clk);
        ackint(); data(22, 24, 2048, 2);
        take(n); check("INT1 27", n, 1); ackint(); data(27, 24, 2048, 1);
        take(n); check("INT1 28", n, 1); ackint();
        // a sector taken stays whole while others arrive
        bank(0); bus_wr(3, 8'h80);
        for (int i = 0; i < 1024; i++) begin rd(2, v); if (v !== u_disc.sector(28, 24 + i)) check("first half", 32'(v), 0); end
        repeat (4) begin take(n); check("INT1 while reading 28", n, 1); ackint(); end
        m = 0;
        for (int i = 1024; i < 2048; i++) begin rd(2, v); if (v !== u_disc.sector(28, 24 + i)) m++; end
        check("second half of 28, four sectors on", m, 0);
        data(32, 24, 2048, 2);
        // Pause: the status still reading, then not; the same sector again with ReadS
        send(8'h09); expect_int("Pause", 3, '{8'h22}); expect_int("Pause second", 2, '{8'h02});
        quiet("after Pause", SECTOR);
        send(8'h10); take(n); check("GetlocL after Pause", n, 3); k = int'(rsp[5]); ackint();
        send(8'h1B); expect_int("ReadS", 3, '{8'h02});
        take(n); check("ReadS INT1", n, 1); ackint(); data(k, 24, 2048, 2);

        // Whole sectors, single speed; the size is the mode's at the INT1
        setmode(8'h20);
        send(8'h09); take(n); ackint(); take(n); check("Pause second", n, 2); ackint();
        setloc(100);
        send(8'h06); expect_int("ReadN 100", 3, '{8'h02});
        for (int i = 0; i < 3; i++) begin
            take(n); check("INT1 (100)", n, 1); t1 = cyc;
            if (i > 0) check("single-speed sector time", 32'((t1 - t0) > SECTOR - 500 && (t1 - t0) < SECTOR + 500), 1);
            t0 = t1; ackint();
            data(100 + i, 12, 2340, 2 - i);
            if (i == 0) begin rd(2, v); check("padding (2340)", 32'(v), 32'(u_disc.sector(100, 12 + 2336))); end
        end
        // Mode bit 4 keeps the size; bit 3 of the status is then set
        setmode(8'h10);
        take(n); check("INT1 with mode 10h", n, 1); check("its status", 32'(rsp[0]), 8'h2A); ackint();
        data(103, 12, 2340, 2);
        // Setloc alone does not disturb a read; ReadN then goes there
        setmode(8'h80);
        setloc(62);
        take(n); ackint(); data(104, 24, 2048, 2);
        // Real-time audio sectors (71) go past the CPU with the filter or XA on
        setmode(8'hC0);
        send(8'h06); expect_int("ReadN 62", 3, '{8'h22});
        for (int i = 62; i < 74; i++) if (i != 71) begin
            take(n); check("INT1 around XA", n, 1); ackint(); data(i, 24, 2048, 2);
        end
        setmode(8'h80);                                     // and not without
        for (int i = 74; i < 80; i++) begin
            take(n); check("INT1 with XA sectors", n, 1); ackint(); data(i, 24, 2048, 2);
        end
        // An acknowledge that lets the waiting sector's INT1 out on the very clock the next one
        // arrives, and around it: neither may be lost
        setmode(8'hA0);
        setloc(100);
        send(8'h06); take(n); ackint();
        for (int i = 0; i < 16; i++) begin
            take(n); ackint();
            take(n);                                        // this one stands while another waits
            while (!dut.r_dat_pend) @(negedge clk);
            k = int'(dut.r_cur);                            // the one waiting
            while (dut.r_sect_tmr != 32'(112 - i)) @(negedge clk);
            bank(1); bus_wr(3, 8'h07);                      // (INT_GAP_CLKS = 100)
            take(n); ackint();
            bus_wr(3, 8'h00); bus_wr(3, 8'h80); rd(2, v); rd(2, v); rd(2, v);
            t1 = int'(v[7:4]) * 10 + int'(v[3:0]);          // its frame number
            if (t1 == (k + 150) % 75) begin
                take(n); ackint();
                bus_wr(3, 8'h00); bus_wr(3, 8'h80); rd(2, v); rd(2, v); rd(2, v);
                t1 = int'(v[7:4]) * 10 + int'(v[3:0]);
            end
            check($sformatf("no sector lost, offset %0d", i), t1, (k + 151) % 75);
        end
        setmode(8'h80);
        // Stop
        send(8'h08); expect_int("Stop", 3, '{8'h02}); expect_int("Stop second", 2, '{8'h00});
        par = '{8'h01, 8'h01}; send(8'h1D); expect_int("GetQ, spun down", 5, '{8'h01, 8'h80});
        send(8'h01); expect_int("Nop, stopped", 3, '{8'h00});
        send(8'h09); expect_int("Pause, stopped", 3, '{8'h00}); expect_int("its second", 2, '{8'h00});
        send(8'h07); expect_int("MotorOn", 3, '{8'h00}); expect_int("MotorOn second", 2, '{8'h02});

        //-------------------------------------------------------------------------------
        // Seeks
        //-------------------------------------------------------------------------------
        setloc(150);
        send(8'h15); expect_int("SeekL", 3, '{8'h02}); expect_int("SeekL second", 2, '{8'h02});
        send(8'h10); expect_int("GetlocL after SeekL", 3, '{8'h00, 8'h04, 8'h00, 8'h02, 8'h01, 8'd150, 8'h08, 8'h00});
        setloc(340);                                        // in track 2's pregap, 10 before
        send(8'h16); expect_int("SeekP", 3, '{8'h02}); expect_int("SeekP second", 2, '{8'h02});
        send(8'h11); expect_int("GetlocP in a pregap", 3, '{8'h02, 8'h00, 8'h00, 8'h00, 8'h10, 8'h00, 8'h06, 8'h40});
        setloc(360);
        send(8'h06); expect_int("ReadN of audio", 5, '{8'h03, 8'h40});
        send(8'h15); expect_int("SeekL to audio", 3, '{8'h02}); expect_int("its second", 5, '{8'h04, 8'h04});
        setloc(1000);
        send(8'h16); expect_int("SeekP past the end", 3, '{8'h00}); expect_int("its second", 5, '{8'h06, 8'h04});

        //-------------------------------------------------------------------------------
        // Audio
        //-------------------------------------------------------------------------------
        setmode(8'h00);
        par = '{8'h03};
        rec = 1;
        send(8'h03); expect_int("Play 3", 3, '{8'h02});
        repeat (60000) @(negedge clk);
        send(8'h01); expect_int("Nop while playing", 3, '{8'h82});
        send(8'h10); expect_int("GetlocL while playing", 5, '{8'h83, 8'h80});
        repeat (4 * SECTOR) @(negedge clk);
        while (ql.size() > 0 && ql[0] == 16'd0 && qr[0] == 16'd0) begin void'(ql.pop_front()); void'(qr.pop_front()); end
        m = 0;
        for (int i = 0; i < 3 * 588; i++)
            if (ql[i] !== u_disc.asample(380 + i / 588, i % 588) || qr[i] !== ~u_disc.asample(380 + i / 588, i % 588)) m++;
        check("three sectors of samples", m, 0);
        check("a sample every 768 clocks", tick_bad, 0);
        // Volumes: nothing until applied; then left = L/2 + R, right = 0 clamped
        rec = 0; ql.delete(); qr.delete();
        bank(2); bus_wr(2, 8'h40); bus_wr(3, 8'hFF); bank(3); bus_wr(1, 8'hFF); bus_wr(2, 8'h80);
        do @(negedge clk); while (!av); check("volumes not applied", 32'(ar), 32'(16'(~al)));
        bus_wr(3, 8'h20); bank(0);
        repeat (2) begin do @(negedge clk); while (!av); end
        for (int i = 0; i < 400; i++) begin
            int s, r, wl, wr;
            s = int'(signed'(dut.r_sl)); r = int'(signed'(dut.r_sr));
            wl = (s * 64 + r * 128) >>> 7; wr = (r * 255 + s * 255) >>> 7;
            if (wl > 32767) wl = 32767; if (wl < -32768) wl = -32768;
            check("left with volumes", 32'(al), 32'({16'd0, wl[15:0]}));
            check("right with volumes", 32'(ar), 32'({16'd0, wr[15:0]}));
            do @(negedge clk); while (!av);
        end
        bank(3); bus_wr(1, 8'hFF); bank(2); bus_wr(2, 8'hFF); bus_wr(3, 8'h00); bank(3); bus_wr(2, 8'h00); bus_wr(3, 8'h20); bank(0);
        m = 0; n = 0;
        for (int i = 0; i < 588; i++) begin                 // 255/128 of each, clamped: the right
            int s, wl, wr;                                  // is ~left, so one each way
            do @(negedge clk); while (!av);
            s = int'(signed'(dut.r_sl)); wl = (s * 255) >>> 7; wr = (~s * 255) >>> 7;
            if (wl > 32767 || wr > 32767) m++;
            if (wl < -32768 || wr < -32768) n++;
            if (wl > 32767) wl = 32767; if (wl < -32768) wl = -32768;
            if (wr > 32767) wr = 32767; if (wr < -32768) wr = -32768;
            check("clamped left", 32'(al), 32'({16'd0, wl[15:0]}));
            check("clamped right", 32'(ar), 32'({16'd0, wr[15:0]}));
        end
        check("some samples clamped", 32'(m > 20 && n > 20), 1);
        send(8'h0B); expect_int("Mute", 3, '{8'h82});
        repeat (3) do @(negedge clk); while (!av);
        check("muted", {al, ar}, 0);
        send(8'h0C); expect_int("Demute", 3, '{8'h82});

        // Reports: absolute on even tens, in the track on odd
        setmode(8'h04);
        setloc(378);                                        // 00:07:03, track 2 until 380
        send(8'h03); take(n); check("Play", n, 3); ackint();
        take(n); check("report", n, 1); check("report length", nrsp, 8);    // 385 = 00:07:10
        check("report at :10", {rsp[0], rsp[1], rsp[2], rsp[3]}, 32'h82030100);
        check("report at :10 in the track", {8'd0, rsp[4], rsp[5], 8'd0}, 32'h00800500);
        m = 0;                                              // the peak of sector 384
        for (int i = 0; i < 588; i++) begin
            x = rsp[7][7] ? ~u_disc.asample(384, i) : u_disc.asample(384, i);
            if (x[15]) x = (x == 16'h8000) ? 16'h7FFF : -x;
            if (int'(x) > m) m = int'(x);
        end
        check("report peak", 32'({rsp[7][6:0], rsp[6]}), m);
        ackint();
        take(n); check("report at :20", {rsp[0], rsp[1], rsp[2], rsp[3]}, 32'h82040000);     // 395: track 4's pregap
        check("report at :20 on the disc", {8'd0, rsp[4], rsp[5], 8'd0}, 32'h00072000);
        ackint();
        // Autopause at the first frame of track 4's pregap (390)... the track's end
        setmode(8'h02);
        setloc(387);
        send(8'h03); take(n); check("Play", n, 3); ackint();
        take(n); check("autopause", n, 4); check("autopause status", 32'(rsp[0]), 8'h02); ackint();
        send(8'h11); expect_int("where it paused", 3, '{8'h03, 8'h01, 8'h00, 8'h00, 8'h09, 8'h00, 8'h07, 8'h14});
        // GetQ's eleventh byte is the low byte of the peak the report gives
        check("a peak to show", 32'(dut.r_peak[7:0] != 8'h00), 1);
        par = '{8'h01, 8'h03}; send(8'h1D); expect_int("GetQ after play", 3, '{8'h02});
        expect_int("GetQ after play second", 2, '{8'h01, 8'h00, 8'h03, 0, 0, 0, 0, 8'h00, 8'h07, 8'h05,
                                                    dut.r_peak[7:0]});
        // The end of the disc: the motor stops
        setmode(8'h00);
        setloc(418);
        send(8'h03); take(n); ackint();
        take(n); check("end of disc", n, 4); check("its status", 32'(rsp[0]), 8'h00); ackint();
        // Forward and backward move by more than a sector at a time
        par = '{8'h02}; send(8'h03); take(n); ackint();
        repeat (2 * SECTOR) @(negedge clk);
        send(8'h04); take(n); check("Forward", n, 3); ackint();
        repeat (3 * SECTOR) @(negedge clk);
        check("Forward skips", 32'(dut.r_cur > 360), 1); k = int'(dut.r_cur);
        send(8'h05); take(n); check("Backward", n, 3); ackint();
        repeat (7 * SECTOR) @(negedge clk);             // (two were on their way)
        check("Backward goes back", 32'(int'(dut.r_cur) < k), 1);
        send(8'h03); take(n); ackint();                     // Play goes on from there
        repeat (SECTOR) @(negedge clk);
        check("Play ends it", 32'(dut.r_ff), 0);
        // Data played is silence
        par = '{8'h01}; send(8'h03); take(n); ackint();
        repeat (SECTOR / 2) @(negedge clk);
        m = 0;
        repeat (100) begin do @(negedge clk); while (!av); if (al != 0 || ar != 0) m++; end
        check("a data track is silent", m, 0);
        // Reading up to the end
        setmode(8'h81);
        setloc(418);
        send(8'h06); take(n); check("ReadN of audio with mode bit 0", n, 3); ackint();
        take(n); check("INT1 418", n, 1); ackint(); data(418, 16, 2048, 2);
        take(n); check("INT1 419", n, 1); ackint();
        take(n); check("DataEnd", n, 4); ackint();

        //-------------------------------------------------------------------------------
        // XA-ADPCM: file 1, channel 0 at double speed, sectors 71, 87 ... 183, the eight
        // codings in turn (ps1_xa_ref.py checks every output from the log)
        //-------------------------------------------------------------------------------
        bank(2); bus_wr(2, 8'h80); bus_wr(3, 8'h00); bank(3); bus_wr(1, 8'h80); bus_wr(2, 8'h00);
        bus_wr(3, 8'h20); bank(0);
        setmode(8'hC8);
        par = '{8'h01, 8'h00}; send(8'h0D); expect_int("Setfilter 1, 0", 3, '{8'h00});
        status(v); check("ADPBUSY at rest", 32'(v[2]), 0);
        setloc(64);
        xa_chk = 1;
        send(8'h1B); expect_int("ReadS for XA-ADPCM", 3, '{8'h00});
        k = 0;
        for (int i = 64; i <= 190; i++) if (!(i % 8 == 7)) begin
            take(n);
            if (n == 1 && int'(dut.r_hdr[39:32]) == 1 && int'(dut.r_hdr[47:40]) == (i & 8'hFF)) k++;
            ackint();
            if (i == 74) begin status(v); check("ADPBUSY playing", 32'(v[2]), 1); end
            if (i == 140) begin                             // ADPCTL's mute, then not
                xa_chk = 0;
                bank(3); bus_wr(3, 8'h01); bank(0);
                repeat (2) begin do @(negedge clk); while (!av); end
                xa_mute = 1; xa_chk = 1; m = xa_played;
                while (xa_played < m + 40) @(negedge clk);
                xa_chk = 0;
                bank(3); bus_wr(3, 8'h00); bank(0);
                repeat (2) begin do @(negedge clk); while (!av); end
                xa_mute = 0; xa_chk = 1;
            end
        end
        check("INT1 for the data sectors only", k, 127 - 15);
        status(v); check("ADPBUSY at 190", 32'(v[2]), 1);
        send(8'h09); expect_int("Pause XA", 3, '{8'h22}); expect_int("Pause XA second", 2, '{8'h02});
        xa_chk = 0;
        status(v); check("ADPBUSY paused", 32'(v[2]), 0);
        check("XA outputs played as computed", xa_bad, 0);
        check("XA outputs played", 32'(xa_played > 20000), 1);
        check("XA outputs not silent", 32'(xa_nz > xa_played / 2), 1);
        check("every XA coding played", 32'(xa_codings), 32'hFF);
        check("only the filter's channel played", xa_other, 0);
        $display("XA: %0d outputs computed, %0d played, %0d dropped", xa_outs, xa_played, xa_lost);

        //-------------------------------------------------------------------------------
        // The door, while reading
        //-------------------------------------------------------------------------------
        setmode(8'h80); setloc(10);
        send(8'h06); take(n); ackint();
        take(n); check("INT1 before the door", n, 1); ackint();
        present = 0;
        expect_int("door opened", 5, '{8'h11, 8'h08});
        quiet("with the door open", SECTOR);
        send(8'h01); expect_int("Nop, open", 3, '{8'h10});
        send(8'h01); expect_int("Nop, still open", 3, '{8'h10});
        send(8'h06); expect_int("ReadN, open", 5, '{8'h11, 8'h80});
        repeat (10000) @(negedge clk);                      // (the model ends its sector)
        present = 1; repeat (4000) @(negedge clk);
        send(8'h01); expect_int("Nop, closed again", 3, '{8'h12});
        send(8'h01); expect_int("Nop, then", 3, '{8'h02});
        send(8'h06); take(n); check("ReadN with the new disc", n, 3); ackint();
        take(n); check("its INT1", n, 1); ackint(); data(0, 24, 2048, 2);

        //-------------------------------------------------------------------------------
        // Other discs
        //-------------------------------------------------------------------------------
        disc(0, 32'd0, 0);
        send(8'h1A); take(n); ackint();
        expect_int("GetID, unlicensed", 5, '{8'h0A, 8'h80, 8'h20, 0, 0, 0, 0, 0});
        disc(1, 32'd0, 0);
        send(8'h1A); take(n); ackint();
        expect_int("GetID, audio", 5, '{8'h0A, 8'h90, 0, 0, 0, 0, 0, 0});
        par = '{8'h01, 8'hA0}; send(8'h1D); expect_int("GetQ A0h, audio", 3, '{8'h0A});
        expect_int("GetQ A0h second, audio", 2, '{8'h01, 8'h00, 8'hA0, 0, 0, 0, 0, 8'h01, 8'h00, 8'h00, 8'h00});
        par = '{8'h01, 8'h01}; send(8'h1D); expect_int("GetQ 1, audio", 3, '{8'h0A});
        expect_int("GetQ 1 second, audio", 2, '{8'h01, 8'h00, 8'h01, 0, 0, 0, 0, 8'h00, 8'h02, 8'h00, 8'h00});
        disc(0, "AECS", 1);
        send(8'h13); expect_int("an image of another console", 5, '{8'h01, 8'h80});

        $fclose(xa_fd);
        $display("%s: ps1_cdrom_tb: %0d checks, %0d errors", errors == 0 ? "PASS" : "FAIL", checks, errors);
        if (errors != 0) $fatal(1, "ps1_cdrom_tb failed");
        $finish;
    end

    initial begin
        #(10 * 64'd200_000_000);
        $fatal(1, "FAIL: ps1_cdrom_tb: timeout");
    end
endmodule : ps1_cdrom_tb
`default_nettype wire
