// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Bench for s32x_bus and s32x_sdram together, against the Saturn's model of the PS DDR
//  (ss_axi_ddr_model). Two drivers stand for the SH-2s: they change their outputs only on
//  i_ce clocks and ask as hit_sh2 does (single cycles, and line fills that start after the
//  wanted longword). Named checks:
//    time      with a fast DDR and one SH-2, every cycle takes the manual's clocks: a read
//              12 (line or longword), a write 4 (longword) or 2 (word, byte)
//    data      random cycles of both, crowded into a few lines, against a memory that
//              takes the writes in the order the bus ends them; three DDR latencies, the
//              last the board's
//    reset     an SH-2 reset in the middle of a cycle: the other goes on, no data is lost
//    final     the DDR's contents at the end
//    turns     when both always ask, they get the same number of cycles within 1 in 50
//    error     an error response to a write and to a read: o_err; a DDR that never
//              answers: o_err, and the cycle ends
//  It prints the mean and longest times at the board's latency.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_sdram_tb;

    localparam logic [31:0] BASE  = 32'h0180_0000;
    localparam int          WORDS = 65536;      // Longwords

    logic clk = 1'b0, rst_n = 1'b0, ce = 1'b0;
    always #9.312 clk = ~clk;
    int   div = 0;
    always @(posedge clk) begin : ENABLE
        div <= (div == 6) ? 0 : div + 1;
        ce  <= (div == 0) || (div == 2) || (div == 4);
    end : ENABLE

    //-----------------------------------------------------------------------------------
    // DUTs and the DDR
    //-----------------------------------------------------------------------------------
    logic [ 1:0] m_req = 0, m_we = 0, m_burst = 0, m_ready;
    logic [26:0] m_adr [2];
    logic [ 3:0] m_be [2];
    logic [31:0] m_wdat [2], m_rdat;
    logic        req, owner, we, burst, ready, err;
    logic [26:0] adr;
    logic [ 3:0] be;
    logic [31:0] wdat, rdat;
    logic [31:0] araddr, awaddr;
    logic [ 3:0] arlen;
    logic        arvalid, arready, rvalid, rready, rlast, awvalid, awready, wvalid, wready, bvalid, bready;
    logic [63:0] ar_dat, aw_dat;
    logic [ 7:0] wstrb;
    logic [ 1:0] rresp, bresp;
    logic        bad_b = 0, bad_r = 0;         // The next responses are errors
    logic        dead = 1'b0;                   // The DDR does not answer

    s32x_bus u_bus (
        .i_clk ( clk ), .i_ce ( ce ), .i_rst_n ( rst_n ),
        .i_m_req ( m_req ), .i_m_adr ( m_adr ), .i_m_we ( m_we ), .i_m_be ( m_be ), .i_m_wdat ( m_wdat ),
        .i_m_burst ( m_burst ), .o_m_ready ( m_ready ), .o_m_rdat ( m_rdat ),
        .o_req ( req ), .o_owner ( owner ), .o_adr ( adr ), .o_we ( we ), .o_be ( be ), .o_wdat ( wdat ),
        .o_burst ( burst ), .i_ready ( ready ), .i_rdat ( rdat ) );

    s32x_sdram #( .BASE ( BASE ), .TIMEOUT ( 2000 ) ) u_sdram (
        .i_clk ( clk ), .i_ce ( ce ), .i_rst_n ( rst_n ),
        .i_req ( req ), .i_adr ( adr[17:2] ), .i_we ( we ), .i_be ( be ), .i_wdat ( wdat ), .i_burst ( burst ),
        .o_ready ( ready ), .o_rdat ( rdat ), .o_err ( err ),
        .o_araddr ( araddr ), .o_arvalid ( arvalid ), .i_arready ( arready && !dead ), .o_arlen ( arlen ),
        .i_rdata ( ar_dat ), .i_rresp ( rresp | {bad_r, 1'b0} ), .i_rlast ( rlast ), .i_rvalid ( rvalid && !dead ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awvalid ( awvalid ), .i_awready ( awready && !dead ),
        .o_wdata ( aw_dat ), .o_wstrb ( wstrb ), .o_wvalid ( wvalid ), .i_wready ( wready && !dead ),
        .i_bresp ( bresp | {bad_b, 1'b0} ), .i_bvalid ( bvalid && !dead ), .o_bready ( bready ) );

    /* verilator lint_off PINCONNECTEMPTY */
    ss_axi_ddr_model #( .BASE ( BASE ), .BYTES ( 4 * WORDS ) ) u_ddr (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_araddr ( araddr ), .i_arid ( 6'd0 ), .i_arlen ( arlen ), .i_arsize ( 2'b11 ), .i_arburst ( 2'b01 ),
        .i_arvalid ( arvalid && !dead ), .o_arready ( arready ),
        .o_rdata ( ar_dat ), .o_rid ( ), .o_rresp ( rresp ), .o_rlast ( rlast ), .o_rvalid ( rvalid ), .i_rready ( rready && !dead ),
        .i_awaddr ( awaddr ), .i_awid ( 6'd0 ), .i_awlen ( 4'd0 ), .i_awsize ( 2'b11 ), .i_awburst ( 2'b01 ),
        .i_awvalid ( awvalid && !dead ), .o_awready ( awready ),
        .i_wdata ( aw_dat ), .i_wid ( 6'd0 ), .i_wstrb ( wstrb ), .i_wlast ( 1'b1 ), .i_wvalid ( wvalid && !dead ), .o_wready ( wready ),
        .o_bid ( ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready && !dead ) );
    /* verilator lint_on PINCONNECTEMPTY */

    //-----------------------------------------------------------------------------------
    // The reference memory and bookkeeping
    //-----------------------------------------------------------------------------------
    logic [31:0] m_ref [WORDS];
    bit          m_unk [WORDS];                 // A write to it was cut off
    int          failures = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 30) $display("[s32x_sdram_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Drivers: one cycle or line fill; clocks = SH-2 clocks it took
    //-----------------------------------------------------------------------------------
    localparam int RL = 0, RS = 1, WL = 2, WW = 3, WB = 4;
    localparam string KIND [5] = '{"line fill", "longword read", "longword write", "word write", "byte write"};
    int n_cyc [5], t_sum [5], t_max [5];

    task automatic tick;                        // To just after the next enabled clock
        do @(posedge clk); while (!ce);
        #1;
    endtask

    task automatic cycle(input int m, input int kind, input int a, input logic [31:0] d, input int cut, output int clocks);
        int          lane, got, w;
        logic [ 3:0] e;
        lane = a % 4;
        e = (kind == WW) ? (lane >= 2 ? 4'b0011 : 4'b1100) : (kind == WB) ? (4'b1000 >> lane) : 4'b1111;
        clocks = 0;
        got = 0;
        w = (a / 4) % WORDS;
        m_we[m] = (kind >= WL); m_be[m] = e; m_wdat[m] = d; m_burst[m] = (kind == RL);
        if (kind == RL) w = (w & ~3) | ((w + 1) & 3);
        m_adr[m] = 27'h6000000 | 27'(w * 4) | (kind >= WW ? 27'(lane) : 27'd0);
        m_req[m] = 1'b1;
        forever begin
            do @(posedge clk); while (!ce);
            clocks++;
            if (m_ready[m]) begin
                if (m_we[m]) begin
                    for (int b = 0; b < 4; b++) if (e[b]) m_ref[w][8*b +: 8] = d[8*b +: 8];
                    if (e == 4'hF) m_unk[w] = 0;
                end
                else if (!m_unk[w])
                    check(m_rdat === m_ref[w], "data", $sformatf("SH-2 %0d %s at %05h: %h, want %h",
                                                                  m, KIND[kind], w * 4, m_rdat, m_ref[w]));
                got++;
                if (kind != RL || got == 4) begin
                    #1 m_req[m] = 1'b0; m_burst[m] = 1'b0; m_we[m] = 1'b0;
                    break;
                end
                w = (w & ~3) | ((w + 1) & 3);
                #1 m_adr[m] = 27'h6000000 | 27'(w * 4);
            end
            else if (cut > 0 && clocks >= cut) begin    // The SH-2 is reset here
                if (m_we[m]) m_unk[w] = 1;
                #1 m_req[m] = 1'b0; m_burst[m] = 1'b0; m_we[m] = 1'b0;
                clocks = -1;
                break;
            end
        end
        if (clocks > 0) begin
            n_cyc[kind]++;
            t_sum[kind] += clocks;
            if (clocks > t_max[kind]) t_max[kind] = clocks;
        end
    endtask

    int lines [8];                              // The crowded lines
    task automatic random_run(input int m, input int n, input bit cuts, input int gap);
        int k, a, t;
        for (int i = 0; i < n; i++) begin
            k = $urandom_range(0, 4);
            a = ($urandom_range(0, 9) < 8) ? lines[$urandom_range(0, 7)] + $urandom_range(0, 15) : $urandom_range(0, 4 * WORDS - 1);
            if (k < WW) a &= ~3;
            if (k == WW) a &= ~1;
            cycle(m, k, a, $urandom(), (cuts && $urandom_range(0, 7) == 0) ? $urandom_range(1, 10) : 0, t);
            if (t < 0) repeat (3) tick();       // The reset
            if (t < 0 && k >= WL) begin         // Write the longword again, so it is known
                cycle(m, WL, a & ~3, $urandom(), 0, t);
            end
            repeat ($urandom_range(0, gap)) tick();
        end
    endtask

    task automatic settle_stats;
        for (int k = 0; k < 5; k++) begin n_cyc[k] = 0; t_sum[k] = 0; t_max[k] = 0; end
    endtask

    task automatic compare(input string when_);
        repeat (2000) @(posedge clk);
        for (int w = 0; w < WORDS; w++)
            if (!m_unk[w])
                check({u_ddr.mem[4*w], u_ddr.mem[4*w+1], u_ddr.mem[4*w+2], u_ddr.mem[4*w+3]} === m_ref[w], "final",
                      $sformatf("%s: %05h is %h%h%h%h, want %h", when_, 4 * w, u_ddr.mem[4*w], u_ddr.mem[4*w+1],
                                u_ddr.mem[4*w+2], u_ddr.mem[4*w+3], m_ref[w]));
    endtask

    //-----------------------------------------------------------------------------------
    // The tests
    //-----------------------------------------------------------------------------------
    initial begin : MAIN
        int t, n0, n1;
        for (int m = 0; m < 2; m++) begin m_adr[m] = 0; m_be[m] = 0; m_wdat[m] = 0; end
        for (int w = 0; w < WORDS; w++) begin m_ref[w] = 32'd0; m_unk[w] = 0; end
        for (int l = 0; l < 8; l++) lines[l] = (l < 4) ? 16 * l : $urandom_range(0, WORDS / 4 - 1) * 16;
        repeat (20) @(posedge clk);
        rst_n = 1;
        tick();

        // time: a DDR faster than the SDRAM
        u_ddr.rlat = 2; u_ddr.rgap = 1; u_ddr.wlat = 2; u_ddr.jitter = 0;
        for (int i = 0; i < 400; i++) begin
            automatic int k = $urandom_range(0, 4);
            automatic int want = (k <= RS) ? 12 : (k == WL) ? 4 : 2;
            cycle(0, k, $urandom_range(0, 1023) * 4, $urandom(), 0, t);
            check(t == want, "time", $sformatf("%s took %0d clocks, want %0d", KIND[k], t, want));
            repeat ($urandom_range(6, 12)) tick();
        end
        $display("[s32x_sdram_tb] check time: done");

        // data, at three latencies; the last is the board's as the Saturn measured it
        for (int r = 0; r < 3; r++) begin
            settle_stats();
            case (r)
                0: begin u_ddr.rlat = 1;  u_ddr.rgap = 1; u_ddr.wlat = 2; u_ddr.jitter = 3; end
                1: begin u_ddr.rlat = 20; u_ddr.rgap = 2; u_ddr.wlat = 40; u_ddr.jitter = 25; end
                default: begin u_ddr.rlat = 14; u_ddr.rgap = 1; u_ddr.wlat = 8; u_ddr.jitter = 0; end
            endcase
            fork
                random_run(0, 4000, 0, r);
                random_run(1, 4000, 0, 3);
            join
            compare($sformatf("latency %0d", r));
            $display("[s32x_sdram_tb] check data: latency set %0d done", r);
        end

        settle_stats();
        for (int l = 0; l < 8; l++) lines[l] = 16 * $urandom_range(0, WORDS / 4 - 1);
        random_run(0, 4000, 0, 2);
        for (int k = 0; k < 5; k++)
            $display("[s32x_sdram_tb]   board latency, one SH-2: %-14s mean %0d.%02d, longest %0d SH-2 clocks (%0d cycles)",
                     KIND[k], t_sum[k] / n_cyc[k], (t_sum[k] * 100 / n_cyc[k]) % 100, t_max[k], n_cyc[k]);

        // reset: cycles cut short
        u_ddr.rlat = 13; u_ddr.jitter = 20; u_ddr.wlat = 30;
        fork
            random_run(0, 3000, 1, 2);
            random_run(1, 3000, 1, 2);
        join
        compare("after cuts");
        $display("[s32x_sdram_tb] check reset: done");

        // turns: both ask all the time
        u_ddr.rlat = 2; u_ddr.jitter = 0; u_ddr.wlat = 2;
        n0 = 0; n1 = 0;
        fork : TURNS
            begin automatic int c; repeat (1000) begin cycle(0, RS, $urandom_range(0, 1023) * 4, 0, 0, c); n0++; end end
            begin automatic int c; repeat (1000) begin cycle(1, RS, $urandom_range(0, 1023) * 4, 0, 0, c); n1++; end end
        join_any
        check(n0 > 980 && n1 > 980, "turns", $sformatf("%0d cycles and %0d", n0, n1));
        wait fork;
        $display("[s32x_sdram_tb] check turns: done");

        // error
        check(!err, "error", "o_err without a fault");
        bad_b = 1;
        cycle(0, WL, 0, 32'h0, 0, t);
        repeat (40) @(posedge clk);
        check(err, "error", "o_err missing after a bad write response");
        bad_b = 0; rst_n = 0; repeat (4) @(posedge clk); #1 rst_n = 1; repeat (4) @(posedge clk);
        check(!err, "error", "o_err after a reset");
        bad_r = 1;
        cycle(0, RS, 4, 0, 0, t);
        check(err, "error", "o_err missing after a bad read response");
        bad_r = 0; rst_n = 0; repeat (4) @(posedge clk); #1 rst_n = 1; repeat (4) @(posedge clk);
        dead = 1;
        m_ref[0] = 32'd0;                     // A read that times out gives 0
        cycle(0, RS, 0, 0, 0, t);
        check(err, "error", "o_err missing");
        check(u_ddr.n_bad == 0 && u_ddr.n_proto == 0, "error", "the DDR model saw a wrong request");
        if (failures != 0) $fatal(1, "[s32x_sdram_tb] FAIL: %0d check(s) failed", failures);
        $display("[s32x_sdram_tb] PASS: time, data, reset, final, turns, error");
        $finish;
    end : MAIN

    initial begin #2s; $fatal(1, "[s32x_sdram_tb] FAIL: no end"); end

endmodule : s32x_sdram_tb
`default_nettype wire
