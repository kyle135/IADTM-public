// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Joypad auto-read checks with the timing block as the start source and four
// modelled serial controllers (two per port, D0/D1).
module snes_joypad_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic we = 1'b0;
    logic re = 1'b0;
    logic [15:0] adr = 16'h0000;
    logic [7:0] wdat = 8'h00;
    wire  [7:0] tdat, jdat;
    wire  thit, jhit, busy, latch, clk1, clk2, start, vblank;
    wire  [8:0] h, v;
    wire  [7:0] nmitimen;
    logic [15:0] pat [4];
    logic [15:0] sh  [4];

    always #5 clk = ~clk;

    snes_timing t (
        .i_clk(clk), .i_rst_n(rst_n), .i_dot_tick(1'b1), .i_overscan(1'b0), .i_interlace(1'b0), .o_field(),
        .i_joy_busy(busy), .i_we(we), .i_re(re), .i_adr(adr), .i_dat(wdat),
        .o_dat(tdat), .o_hit(thit), .o_nmi_n(), .o_irq_n(), .o_h(h), .o_v(v),
        .o_vblank(vblank), .o_joy_start(start), .o_hblank(), .o_nmitimen(nmitimen)
    );

    wire [1:0] port1 = {sh[2][15], sh[0][15]};
    wire [1:0] port2 = {sh[3][15], sh[1][15]};

    snes_joypad #(.STEP_DOTS(60)) j (
        .i_clk(clk), .i_rst_n(rst_n), .i_dot_tick(1'b1), .i_start(start), .i_we(we),
        .i_re(re), .i_adr(adr), .i_dat(wdat), .i_port1(port1), .i_port2(port2),
        .o_dat(jdat), .o_hit(jhit), .o_busy(busy), .o_latch(latch), .o_clk1(clk1),
        .o_clk2(clk2)
    );

    // Controllers: load on latch, shift (filling with 1) on the port clock.
    always @(posedge clk) begin
        if (latch) begin
            for (int i = 0; i < 4; i++) sh[i] <= pat[i];
        end
        else begin
            if (clk1) begin sh[0] <= {sh[0][14:0], 1'b1}; sh[2] <= {sh[2][14:0], 1'b1}; end
            if (clk2) begin sh[1] <= {sh[1][14:0], 1'b1}; sh[3] <= {sh[3][14:0], 1'b1}; end
        end
    end

    int pass_count = 0;
    int fail_count = 0;
    int clk1_count = 0;
    int busy_cycles = 0;

    always @(posedge clk) begin
        if (clk1 && busy) clk1_count++;
        if (busy) busy_cycles++;
    end

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0h expected %0h", name, got, expected);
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
        #1 d = jhit ? jdat : tdat;
        @(negedge clk);
        re = 1'b0;
    endtask

    task automatic run_to(input int line, input int dot);
        int guard = 0;
        while (!(int'(v) == line && int'(h) == dot) && guard < 400000) begin
            @(negedge clk);
            guard++;
        end
        if (guard >= 400000) begin
            fail_count++;
            $display("FAIL run_to %0d,%0d timed out", line, dot);
        end
    endtask

    logic [7:0] d, lo, hi;

    initial begin
        pat[0] = 16'h8001; pat[1] = 16'h1234; pat[2] = 16'hA55A; pat[3] = 16'hFFFE;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // Auto-read disabled: nothing happens at V-blank.
        run_to(230, 0);
        check("disabled idle", int'(busy), 0);
        rd(16'h4218, lo);
        check("joy1 untouched", int'(lo), 0);

        // Enabled: starts at line 225 dot 33, busy about three lines, then publishes.
        wr(16'h4200, 8'h01);
        run_to(224, 300);
        check("pre busy", int'(busy), 0);
        run_to(225, 40);
        check("busy", int'(busy), 1);
        rd(16'h4212, d);
        check("hvbjoy busy", int'(d[0]), 1);
        run_to(228, 100);
        check("done", int'(busy), 0);
        check("clk1 pulses", clk1_count, 16);
        check("busy duration", busy_cycles, 17 * 60);
        rd(16'h4218, lo); rd(16'h4219, hi);
        check("joy1", {hi, lo}, 16'h8001);
        rd(16'h421A, lo); rd(16'h421B, hi);
        check("joy2", {hi, lo}, 16'h1234);
        rd(16'h421C, lo); rd(16'h421D, hi);
        check("joy3", {hi, lo}, 16'hA55A);
        rd(16'h421E, lo); rd(16'h421F, hi);
        check("joy4", {hi, lo}, 16'hFFFE);

        // Next frame picks up new data.
        pat[0] = 16'h0F0F; pat[1] = 16'h0000; pat[2] = 16'hFFFF; pat[3] = 16'h0001;
        run_to(228, 100);
        run_to(0, 0);
        run_to(228, 100);
        rd(16'h4218, lo); rd(16'h4219, hi);
        check("joy1 frame2", {hi, lo}, 16'h0F0F);
        rd(16'h421E, lo); rd(16'h421F, hi);
        check("joy4 frame2", {hi, lo}, 16'h0001);

        // Manual port access: latch via $4016, clk pulse on reads, $4017 bits 4:2 high.
        wr(16'h4016, 8'h01);
        check("manual latch", int'(latch), 1);
        wr(16'h4016, 8'h00);
        check("latch off", int'(latch), 0);
        rd(16'h4017, d);
        check("4017 high bits", int'(d[4:2]), 7);
        rd(16'h4016, d);
        check("4016 hit bit", int'(d[7:1]), 0);

        $display("snes_joypad_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "joypad_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
