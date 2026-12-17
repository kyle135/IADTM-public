// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// DMA/HDMA engine alone: register read/write, every transfer mode, A-bus step modes,
// both directions, multi-channel order, the 65536-byte count, the 8-clock byte slot,
// HDMA direct/indirect table walks, and HDMA arriving while a general DMA is running.
module snes_dma_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic we = 1'b0, re = 1'b0, hblank = 1'b0, vblank = 1'b0;
    logic [15:0] adr = 16'h0000;
    logic [7:0] wdat = 8'h00;
    logic [8:0] v = 9'd0;
    wire [7:0] rdat, wdata_o, b_adr;
    wire [23:0] a_adr;
    wire hit, busy, a_rd, a_wr, b_rd, b_wr;

    logic [7:0] amem [0:65535];
    logic [7:0] a_dat;
    logic [7:0] b_dat;

    always #5 clk = ~clk;

    assign a_dat = amem[a_adr[15:0]];
    assign b_dat = 8'hB0 ^ b_adr;

    snes_dma dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_we(we), .i_re(re), .i_adr(adr), .i_dat(wdat),
        .i_v(v), .i_hblank(hblank), .i_vblank(vblank), .i_a_dat(a_dat), .i_b_dat(b_dat), .i_wait(1'b0),
        .o_dat(rdat), .o_hit(hit), .o_busy(busy), .o_a_adr(a_adr), .o_a_rd(a_rd),
        .o_a_wr(a_wr), .o_b_adr(b_adr), .o_b_rd(b_rd), .o_b_wr(b_wr), .o_wdat(wdata_o)
    );

    int pass_count = 0;
    int fail_count = 0;

    // B-bus write log and A-bus write count
    logic [7:0] log_adr [0:70000];
    logic [7:0] log_dat [0:70000];
    int         log_line [0:70000];
    int         nlog;
    int         cur_line;
    int         a_wr_count;
    logic [7:0] last_a_bank;

    always @(posedge clk) begin
        if (b_wr) begin
            log_adr[nlog]  <= b_adr;
            log_dat[nlog]  <= wdata_o;
            log_line[nlog] <= cur_line;
            nlog <= nlog + 1;
        end
        if (a_wr) begin
            amem[a_adr[15:0]] <= wdata_o;
            a_wr_count <= a_wr_count + 1;
        end
        if (a_rd || a_wr) last_a_bank <= a_adr[23:16];
    end

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0d (0x%0h) expected %0d (0x%0h)", name, got, got, expected, expected);
        end
    endtask

    task automatic wr(input logic [15:0] a, input logic [7:0] d);
        @(negedge clk);
        adr = a; wdat = d; we = 1'b1;
        @(negedge clk);
        we = 1'b0;
    endtask

    task automatic rd(input logic [15:0] a, output logic [7:0] d);
        @(negedge clk);
        adr = a; re = 1'b1;
        #1 d = rdat;
        @(negedge clk);
        re = 1'b0;
    endtask

    // Returns the number of clocks the engine stayed busy.
    task automatic wait_idle(output int clocks);
        int guard;
        clocks = 0;
        guard = 0;
        @(negedge clk);
        while (busy && guard < 1200000) begin
            clocks++;
            guard++;
            @(negedge clk);
        end
    endtask

    task automatic setup(input int ch, input logic [7:0] dmap, input logic [7:0] bbad,
                         input logic [15:0] a1t, input logic [7:0] a1b, input logic [15:0] das);
        logic [15:0] base;
        base = 16'h4300 + 16'(ch << 4);
        wr(base + 16'h0, dmap);
        wr(base + 16'h1, bbad);
        wr(base + 16'h2, a1t[7:0]);
        wr(base + 16'h3, a1t[15:8]);
        wr(base + 16'h4, a1b);
        wr(base + 16'h5, das[7:0]);
        wr(base + 16'h6, das[15:8]);
    endtask

    task automatic run_gp(input logic [7:0] mask, output int clocks);
        nlog = 0;
        wr(16'h420B, mask);
        wait_idle(clocks);
    endtask

    task automatic fill(input logic [15:0] base, input int n, input logic [7:0] first);
        for (int i = 0; i < n; i++) amem[base + 16'(i)] = first + 8'(i);
    endtask

    task automatic expect_log(input string name, input int idx, input logic [7:0] a, input logic [7:0] d);
        check({name, " badr"}, int'(log_adr[idx]), int'(a));
        check({name, " data"}, int'(log_dat[idx]), int'(d));
    endtask

    // One video line: v counter, then an H-blank pulse long enough for HDMA to finish.
    task automatic video_line(input int line);
        cur_line = line;
        v = 9'(line);
        vblank = (line >= 225);
        hblank = 1'b0;
        repeat (40) @(negedge clk);
        hblank = 1'b1;
        repeat (200) @(negedge clk);
        hblank = 1'b0;
    endtask

    task automatic frame_start;
        v = 9'd261;
        repeat (4) @(negedge clk);
    endtask

    int clocks;
    logic [7:0] rb;

    initial begin
        nlog = 0; a_wr_count = 0; cur_line = 0; last_a_bank = 8'h00;
        for (int i = 0; i < 65536; i++) amem[i] = 8'h00;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (4) @(negedge clk);

        // Power-on register values
        rd(16'h4300, rb); check("reset DMAP", int'(rb), 8'hFF);
        rd(16'h437A, rb); check("reset NLTR ch7", int'(rb), 8'hFF);

        // Register write/read, every register, and the shared $43xB/$43xF byte
        for (int r = 0; r < 11; r++) wr(16'h4350 + 16'(r), 8'h10 + 8'(r));
        for (int r = 0; r < 11; r++) begin
            rd(16'h4350 + 16'(r), rb);
            check($sformatf("readback $435%0h", r), int'(rb), 8'h10 + r);
        end
        wr(16'h435B, 8'h5A); rd(16'h435F, rb); check("43xF mirrors 43xB", int'(rb), 8'h5A);
        rd(16'h4350 + 16'h0C, rb); check("43xC reads 0", int'(rb), 0);
        wr(16'h4350, 8'h00);
        rd(16'h4340, rb); check("ch4 unaffected by ch5 write", int'(rb), 8'hFF);

        // Mode 0, 4 bytes, A -> B, increment
        fill(16'h1000, 8, 8'hA0);
        setup(0, 8'h00, 8'h18, 16'h1000, 8'h7E, 16'd4);
        run_gp(8'h01, clocks);
        check("mode0 write count", nlog, 4);
        for (int i = 0; i < 4; i++) expect_log($sformatf("mode0[%0d]", i), i, 8'h18, 8'hA0 + 8'(i));
        rd(16'h4302, rb); check("mode0 A1T lo", int'(rb), 8'h04);
        rd(16'h4305, rb); check("mode0 DAS lo", int'(rb), 0);
        rd(16'h4306, rb); check("mode0 DAS hi", int'(rb), 0);
        check("mode0 bank", int'(last_a_bank), 8'h7E);
        check("mode0 busy clocks", (clocks >= 32 && clocks <= 40) ? 1 : 0, 1);

        // Modes 1-7, 8 bytes each: expected B-bus offset pattern
        begin
            automatic int pat [0:7][0:3] = '{
                '{0, 0, 0, 0}, '{0, 1, 0, 1}, '{0, 0, 0, 0}, '{0, 0, 1, 1},
                '{0, 1, 2, 3}, '{0, 1, 0, 1}, '{0, 0, 0, 0}, '{0, 0, 1, 1}};
            automatic int ulen [0:7] = '{1, 2, 2, 4, 4, 4, 2, 4};
            fill(16'h1100, 8, 8'h30);
            for (int m = 0; m < 8; m++) begin
                setup(0, 8'(m), 8'h18, 16'h1100, 8'h00, 16'd8);
                run_gp(8'h01, clocks);
                check($sformatf("mode%0d count", m), nlog, 8);
                for (int i = 0; i < 8; i++) begin
                    check($sformatf("mode%0d[%0d] badr", m, i), int'(log_adr[i]),
                          8'h18 + pat[m][i % ulen[m]]);
                    check($sformatf("mode%0d[%0d] data", m, i), int'(log_dat[i]), 8'h30 + i);
                end
            end
        end

        // A-bus decrement and fixed
        fill(16'h2000, 4, 8'h40);
        setup(0, 8'h10, 8'h18, 16'h2002, 8'h00, 16'd3);
        run_gp(8'h01, clocks);
        expect_log("dec[0]", 0, 8'h18, 8'h42);
        expect_log("dec[1]", 1, 8'h18, 8'h41);
        expect_log("dec[2]", 2, 8'h18, 8'h40);
        setup(0, 8'h08, 8'h18, 16'h2001, 8'h00, 16'd3);
        run_gp(8'h01, clocks);
        for (int i = 0; i < 3; i++) expect_log($sformatf("fixed[%0d]", i), i, 8'h18, 8'h41);
        rd(16'h4302, rb); check("fixed A1T unchanged", int'(rb), 8'h01);

        // B -> A (B-bus reads return $B0 ^ address), modes 0 and 1
        setup(0, 8'h80, 8'h39, 16'h3000, 8'h00, 16'd3);
        a_wr_count = 0;
        run_gp(8'h01, clocks);
        check("b2a count", a_wr_count, 3);
        for (int i = 0; i < 3; i++) check($sformatf("b2a[%0d]", i), int'(amem[16'h3000 + i]), 8'hB0 ^ 8'h39);
        setup(0, 8'h81, 8'h40, 16'h3100, 8'h00, 16'd4);
        run_gp(8'h01, clocks);
        check("b2a mode1[0]", int'(amem[16'h3100]), 8'hB0 ^ 8'h40);
        check("b2a mode1[1]", int'(amem[16'h3101]), 8'hB0 ^ 8'h41);
        check("b2a mode1[2]", int'(amem[16'h3102]), 8'hB0 ^ 8'h40);
        check("b2a mode1[3]", int'(amem[16'h3103]), 8'hB0 ^ 8'h41);

        // Channels run lowest first
        fill(16'h1200, 2, 8'h70);
        fill(16'h1300, 2, 8'h80);
        setup(5, 8'h00, 8'h55, 16'h1300, 8'h00, 16'd2);
        setup(2, 8'h00, 8'h22, 16'h1200, 8'h00, 16'd2);
        run_gp(8'h24, clocks);
        check("multi count", nlog, 4);
        expect_log("multi[0]", 0, 8'h22, 8'h70);
        expect_log("multi[1]", 1, 8'h22, 8'h71);
        expect_log("multi[2]", 2, 8'h55, 8'h80);
        expect_log("multi[3]", 3, 8'h55, 8'h81);

        // Count 0 transfers 65536 bytes and wraps A1T inside the bank
        setup(1, 8'h08, 8'h18, 16'h8000, 8'h12, 16'd0);
        run_gp(8'h02, clocks);
        check("65536 count", nlog, 65536);
        check("65536 clocks", (clocks >= 65536 * 8 && clocks <= 65536 * 8 + 16) ? 1 : 0, 1);
        rd(16'h4316, rb); check("65536 DAS hi", int'(rb), 0);

        // HDMA direct (ch3) + indirect (ch1) in one frame
        amem[16'h4000] = 8'h03; amem[16'h4001] = 8'h11;
        amem[16'h4002] = 8'h82; amem[16'h4003] = 8'h21; amem[16'h4004] = 8'h22;
        amem[16'h4005] = 8'h00;
        amem[16'h4100] = 8'h02; amem[16'h4101] = 8'h00; amem[16'h4102] = 8'h50;
        amem[16'h4103] = 8'h01; amem[16'h4104] = 8'h04; amem[16'h4105] = 8'h50;
        amem[16'h4106] = 8'h00;
        amem[16'h5000] = 8'hA1; amem[16'h5001] = 8'hA2;
        amem[16'h5004] = 8'hC1; amem[16'h5005] = 8'hC2;
        setup(3, 8'h00, 8'h0E, 16'h4000, 8'h00, 16'd0);
        setup(1, 8'h41, 8'h20, 16'h4100, 8'h00, 16'd0);
        wr(16'h4317, 8'h00);
        nlog = 0;
        wr(16'h420C, 8'h0A);
        frame_start();
        for (int l = 0; l < 7; l++) video_line(l);
        check("hdma count", nlog, 7);
        expect_log("hdma[0]", 0, 8'h20, 8'hA1);
        expect_log("hdma[1]", 1, 8'h21, 8'hA2);
        expect_log("hdma[2]", 2, 8'h0E, 8'h11);
        expect_log("hdma[3]", 3, 8'h20, 8'hC1);
        expect_log("hdma[4]", 4, 8'h21, 8'hC2);
        expect_log("hdma[5]", 5, 8'h0E, 8'h21);
        expect_log("hdma[6]", 6, 8'h0E, 8'h22);
        check("hdma line0 first", log_line[0], 0);
        check("hdma line2 ind", log_line[3], 2);
        check("hdma line3 repeat", log_line[5], 3);
        check("hdma line4 repeat", log_line[6], 4);
        rd(16'h4315, rb); check("hdma indirect DAS lo", int'(rb), 8'h06);
        rd(16'h4316, rb); check("hdma indirect DAS hi", int'(rb), 8'h50);

        // A second frame re-initialises from A1T
        nlog = 0;
        frame_start();
        for (int l = 0; l < 7; l++) video_line(l);
        check("hdma frame 2 count", nlog, 7);
        expect_log("hdma2[0]", 0, 8'h20, 8'hA1);

        // No HDMA during V-blank
        nlog = 0;
        frame_start();
        video_line(0);
        nlog = 0;
        video_line(240);
        check("no hdma in vblank", nlog, 0);

        // HDMA preempts a running general DMA; GP bytes all arrive in order
        wr(16'h420C, 8'h08);
        fill(16'h6000, 200, 8'h00);
        setup(0, 8'h00, 8'h18, 16'h6000, 8'h00, 16'd200);
        nlog = 0;
        wr(16'h420B, 8'h01);
        frame_start();
        video_line(0);
        wait_idle(clocks);
        begin
            automatic int gp = 0;
            automatic int hd = 0;
            automatic int ordered = 1;
            for (int i = 0; i < nlog; i++) begin
                if (log_adr[i] == 8'h18) begin
                    if (log_dat[i] != 8'(gp)) ordered = 0;
                    gp++;
                end
                else if (log_adr[i] == 8'h0E) hd++;
            end
            check("preempt GP count", gp, 200);
            check("preempt GP order", ordered, 1);
            check("preempt HDMA count", hd, 1);
        end

        $display("snes_dma_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "dma_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
