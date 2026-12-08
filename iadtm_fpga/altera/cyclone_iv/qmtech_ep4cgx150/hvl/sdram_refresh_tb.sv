//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sdram_refresh_tb.sv
//  Module:      sdram_refresh_tb
//  Target:      QMTECH Cyclone IV GX EP4CGX150 board SDRAM controllers
//
//  Description:
//      Refresh-interval check for the board's SDR SDRAM controllers under worst-case
//      traffic. ENGINE selects the controller:
//        0 = sdram_256m16_controller      (SDRAM #1, core board, 25 MHz)
//        1 = sdram_512m16_controller      (SDRAM #2, Tang PMOD, 50 MHz via apb_sdram)
//        2 = sdram_hy57v641620_controller (board copy of the engine, 4096 refreshes)
//
//      A random command is offered on every cycle the controller is ready, so a refresh
//      request usually waits for an access to finish. BURST_LEN (engines 0 and 1) makes
//      every access a burst of that length, with a random number of words in it. Every AUTO REFRESH after init is
//      timestamped. A row is refreshed once every REF_ROWS refreshes, so the check is that
//      refresh k and refresh k + REF_ROWS are never more than WINDOW_NS apart (64 ms for
//      every supported part). The bench also reports the average and longest interval.
//
//  Date:        2026-10-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sdram_refresh_tb;
    //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int  ENGINE    = 0;           // 0 = 256m16, 1 = 512m16, 2 = hy57v641620
    parameter int  CLK_HZ    = 25_000_000;  // controller clock [Hz]
    parameter int  REF_ROWS  = 8192;        // refreshes per full row cycle of the part
    parameter real WINDOW_NS = 64.0e6;      // the part's refresh period (64 ms)
    parameter int  EXTRA     = 64;          // refreshes recorded past the first window
    parameter int  BURST_LEN = 1;           // controller burst length (engines 0 and 1)

    localparam real PERIOD_NS = 1.0e9 / CLK_HZ;
    localparam int  NREF      = REF_ROWS + EXTRA;
    localparam int  ADDR_W    = (ENGINE == 1) ? 25 : 24;
    localparam int  LEN_W     = (BURST_LEN > 1) ? $clog2(BURST_LEN) : 1;

    //--------------------------------------//-------------------------------------------
    // Clock, reset, controller interface   //
    //--------------------------------------//-------------------------------------------
    reg               clk   = 1'b0;
    reg               rst_n = 1'b0;
    reg               cmd_valid = 1'b0;
    reg               cmd_write = 1'b0;
    reg  [ADDR_W-1:0] cmd_addr  = '0;
    reg  [15:0]       cmd_wdata = '0;
    reg  [ 1:0]       cmd_wstrb = 2'b11;
    reg  [LEN_W-1:0]  cmd_len   = '0;
    wire              cmd_ready;
    wire              rsp_valid;
    wire [15:0]       rsp_rdata;
    wire              init_done;
    wire              busy;
    wire              sd_clk, sd_cke, sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n, sd_ldqm, sd_udqm;
    wire [ 1:0]       sd_bs;
    wire [12:0]       sd_a;
    wire [15:0]       sd_dq;

    always #(PERIOD_NS / 2.0) clk = ~clk;

    generate
        if (ENGINE == 0) begin : g_dut
            sdram_256m16_controller #(.CLK_HZ(CLK_HZ), .BURST_LEN(BURST_LEN)) u_dut (
                .i_clk(clk), .i_rst_n(rst_n),
                .i_cmd_valid(cmd_valid), .i_cmd_write(cmd_write), .i_cmd_addr(cmd_addr),
                .i_cmd_wdata(cmd_wdata), .i_cmd_wstrb(cmd_wstrb), .i_cmd_len(cmd_len),
                .o_cmd_ready(cmd_ready), .o_wr_beat(), .o_rd_valid(), .o_rd_beat(), .o_rd_data(),
                .o_rsp_valid(rsp_valid), .o_rsp_rdata(rsp_rdata), .o_init_done(init_done), .o_busy(busy),
                .o_sd_clk(sd_clk), .o_sd_cke(sd_cke), .o_sd_cs_n(sd_cs_n), .o_sd_ras_n(sd_ras_n),
                .o_sd_cas_n(sd_cas_n), .o_sd_we_n(sd_we_n), .o_sd_ldqm(sd_ldqm), .o_sd_udqm(sd_udqm),
                .o_sd_bs(sd_bs), .o_sd_a(sd_a), .t_sd_dq(sd_dq));
        end else if (ENGINE == 1) begin : g_dut
            sdram_512m16_controller #(.CLK_HZ(CLK_HZ), .BURST_LEN(BURST_LEN)) u_dut (
                .i_clk(clk), .i_rst_n(rst_n),
                .i_cmd_valid(cmd_valid), .i_cmd_write(cmd_write), .i_cmd_addr(cmd_addr),
                .i_cmd_wdata(cmd_wdata), .i_cmd_wstrb(cmd_wstrb), .i_cmd_len(cmd_len),
                .o_cmd_ready(cmd_ready), .o_wr_beat(), .o_rd_valid(), .o_rd_beat(), .o_rd_data(),
                .o_rsp_valid(rsp_valid), .o_rsp_rdata(rsp_rdata), .o_init_done(init_done), .o_busy(busy),
                .o_sd_clk(sd_clk), .o_sd_cke(sd_cke), .o_sd_cs_n(sd_cs_n), .o_sd_ras_n(sd_ras_n),
                .o_sd_cas_n(sd_cas_n), .o_sd_we_n(sd_we_n), .o_sd_ldqm(sd_ldqm), .o_sd_udqm(sd_udqm),
                .o_sd_bs(sd_bs), .o_sd_a(sd_a), .t_sd_dq(sd_dq));
        end else begin : g_dut
            qmtech_sdram_hy57v641620_controller #(.CLK_HZ(CLK_HZ)) u_dut (
                .i_clk(clk), .i_rst_n(rst_n),
                .i_cmd_valid(cmd_valid), .i_cmd_write(cmd_write), .i_cmd_addr(cmd_addr),
                .i_cmd_wdata(cmd_wdata), .i_cmd_wstrb(cmd_wstrb), .o_cmd_ready(cmd_ready),
                .o_rsp_valid(rsp_valid), .o_rsp_rdata(rsp_rdata), .o_init_done(init_done), .o_busy(busy),
                .o_sd_clk(sd_clk), .o_sd_cke(sd_cke), .o_sd_cs_n(sd_cs_n), .o_sd_ras_n(sd_ras_n),
                .o_sd_cas_n(sd_cas_n), .o_sd_we_n(sd_we_n), .o_sd_ldqm(sd_ldqm), .o_sd_udqm(sd_udqm),
                .o_sd_bs(sd_bs), .o_sd_a(sd_a[11:0]), .io_sd_dq(sd_dq));
            assign sd_a[12] = 1'b0;
        end
    endgenerate

    //--------------------------------------//-------------------------------------------
    // Worst-case traffic: a new random command whenever the controller can take one
    //--------------------------------------//-------------------------------------------
    integer seed = 32'h5EED + ENGINE;

    always @(posedge clk) begin
        if (!rst_n) begin
            cmd_valid <= 1'b0;
        end else if (!cmd_valid || cmd_ready) begin
            cmd_valid <= init_done;
            cmd_write <= $random(seed);
            cmd_addr  <= $random(seed);
            cmd_wdata <= $random(seed);
            cmd_wstrb <= 2'b11;
            cmd_len   <= LEN_W'($random(seed));
        end
    end

    //--------------------------------------//-------------------------------------------
    // AUTO REFRESH monitor: {CS#, RAS#, CAS#, WE#} = 0001, sampled mid-cycle
    //--------------------------------------//-------------------------------------------
    realtime t_ref [0:NREF-1];
    integer  nref     = 0;
    integer  naccess  = 0;

    always @(negedge clk) begin
        if (init_done && {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} == 4'b0001) begin
            if (nref < NREF) t_ref[nref] = $realtime;
            nref = nref + 1;
        end
        if (rsp_valid) naccess = naccess + 1;
    end

    //--------------------------------------//-------------------------------------------
    // Run, then check every REF_ROWS-refresh span
    //--------------------------------------//-------------------------------------------
    initial begin : MAIN
        integer  k;
        integer  fails;
        realtime span;
        realtime worst_span;
        realtime gap;
        realtime worst_gap;

        fails      = 0;
        worst_span = 0.0;
        worst_gap  = 0.0;
        repeat (10) @(posedge clk);
        rst_n = 1'b1;

        wait (nref >= NREF);
        for (k = 0; k + REF_ROWS < NREF; k = k + 1) begin
            span = t_ref[k + REF_ROWS] - t_ref[k];
            if (span > worst_span) worst_span = span;
            if (span > WINDOW_NS) fails = fails + 1;
        end
        for (k = 1; k < NREF; k = k + 1) begin
            gap = t_ref[k] - t_ref[k - 1];
            if (gap > worst_gap) worst_gap = gap;
        end

        $display("[sdram_refresh_tb] ENGINE=%0d CLK=%0d Hz BURST_LEN=%0d: %0d refreshes, %0d accesses",
                 ENGINE, CLK_HZ, BURST_LEN, NREF, naccess);
        $display("[sdram_refresh_tb]   average interval %0.1f ns (limit %0.1f ns), longest %0.1f ns",
                 (t_ref[NREF - 1] - t_ref[0]) / (NREF - 1), WINDOW_NS / REF_ROWS, worst_gap);
        $display("[sdram_refresh_tb]   longest span of %0d refreshes %0.1f us (limit %0.1f us), %0d spans over",
                 REF_ROWS, worst_span / 1000.0, WINDOW_NS / 1000.0, fails);
        if (fails == 0 && naccess > 0) begin
            $display("[sdram_refresh_tb] PASS");
            $finish;
        end
        $fatal(1, "[sdram_refresh_tb] FAIL");
    end

endmodule : sdram_refresh_tb
`default_nettype wire
