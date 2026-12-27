//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_hp_bridge_tb.sv
//  Module:      qk7_hp_bridge_tb
//  Description:
//      Self-checking bench for the memory port's bridge (hdl/qk7_hp_bridge.sv and what is
//      in it) on the timed model of the controller. One 256 MB memory, three AXI3 ports,
//      the JTAG loader's port. +ACLK_PS=n is the console clock's period (17500: 57 MHz),
//      +UI_LAT and +UI_REFUSE as in qk7_ui_model, +US=n the length of the random part.
//        random    qk7_axi_traffic on all ports and random words on the JTAG port, all at
//                  once, each in its own memory; every byte read is checked
//        order     what one port has been told is written, another port and JTAG read,
//                  300 times, the read sent as soon as the answer is there
//        slow      HP0 asks for all it can and takes nothing, data or answers: HP1 must
//                  go on as if alone, and HP0 then gets all of it, right
//        bad       bursts the port does not do: SLVERR on every beat, as many as asked,
//                  nothing written, o_err up; a narrow single beat is fine
//        flat out  the ports read, then write, 16-beat bursts without a pause: every beat
//                  right; it prints MB/s
//      Ends with PASS or FAIL.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module qk7_hp_bridge_tb;
    logic   aclk = 1'b0, clk = 1'b0, rst_n = 1'b0;
    real    half = 8.75;
    int     us = 300;
    initial begin
        automatic int ps;
        if ($value$plusargs("ACLK_PS=%d", ps)) half = real'(ps) / 2000.0;
        void'($value$plusargs("US=%d", us));
        #1.3 forever #(half) aclk = ~aclk;
    end
    always #5 clk = ~clk;
    logic [3:0] r_arst = '0;
    always @(posedge aclk) r_arst <= {r_arst[2:0], rst_n};
    wire    arst_n = r_arst[3];

    int     errors = 0;
    task automatic check(input string what, input bit ok);
        if (!ok) begin errors++; if (errors <= 20) $display("[FAIL] %s at %0t", what, $time); end
    endtask

    // The ports: from the traffic, or from the tasks below (dir)
    logic   dir = 1'b0, run = 1'b0;
    wire  [31:0]   t_araddr [3], p_araddr [3];
    logic [31:0]   d_araddr [3];
    wire  [5:0]    t_arid [3], p_arid [3];
    logic [5:0]    d_arid [3];
    wire  [3:0]    t_arlen [3], p_arlen [3];
    logic [3:0]    d_arlen [3];
    wire  [1:0]    t_arsize [3], p_arsize [3];
    logic [1:0]    d_arsize [3];
    wire  [1:0]    t_arburst [3], p_arburst [3];
    logic [1:0]    d_arburst [3];
    wire           t_arvalid [3], p_arvalid [3];
    logic          d_arvalid [3];
    wire           p_arready [3];
    wire  [63:0]   p_rdata [3];
    wire  [5:0]    p_rid [3];
    wire  [1:0]    p_rresp [3];
    wire           p_rlast [3];
    wire           p_rvalid [3];
    wire           t_rready [3], p_rready [3];
    logic          d_rready [3];
    wire  [31:0]   t_awaddr [3], p_awaddr [3];
    logic [31:0]   d_awaddr [3];
    wire  [5:0]    t_awid [3], p_awid [3];
    logic [5:0]    d_awid [3];
    wire  [3:0]    t_awlen [3], p_awlen [3];
    logic [3:0]    d_awlen [3];
    wire  [1:0]    t_awsize [3], p_awsize [3];
    logic [1:0]    d_awsize [3];
    wire  [1:0]    t_awburst [3], p_awburst [3];
    logic [1:0]    d_awburst [3];
    wire           t_awvalid [3], p_awvalid [3];
    logic          d_awvalid [3];
    wire           p_awready [3];
    wire  [63:0]   t_wdata [3], p_wdata [3];
    logic [63:0]   d_wdata [3];
    wire  [5:0]    t_wid [3], p_wid [3];
    logic [5:0]    d_wid [3];
    wire  [7:0]    t_wstrb [3], p_wstrb [3];
    logic [7:0]    d_wstrb [3];
    wire           t_wlast [3], p_wlast [3];
    logic          d_wlast [3];
    wire           t_wvalid [3], p_wvalid [3];
    logic          d_wvalid [3];
    wire           p_wready [3];
    wire  [5:0]    p_bid [3];
    wire  [1:0]    p_bresp [3];
    wire           p_bvalid [3];
    wire           t_bready [3], p_bready [3];
    logic          d_bready [3];
    wire        t_idle [3];
    genvar g;
    for (g = 0; g < 3; g++) begin : GEN_T
        assign p_araddr[g] = dir ? d_araddr[g] : t_araddr[g];
        assign p_arid[g] = dir ? d_arid[g] : t_arid[g];
        assign p_arlen[g] = dir ? d_arlen[g] : t_arlen[g];
        assign p_arsize[g] = dir ? d_arsize[g] : t_arsize[g];
        assign p_arburst[g] = dir ? d_arburst[g] : t_arburst[g];
        assign p_arvalid[g] = dir ? d_arvalid[g] : t_arvalid[g];
        assign p_rready[g] = dir ? d_rready[g] : t_rready[g];
        assign p_awaddr[g] = dir ? d_awaddr[g] : t_awaddr[g];
        assign p_awid[g] = dir ? d_awid[g] : t_awid[g];
        assign p_awlen[g] = dir ? d_awlen[g] : t_awlen[g];
        assign p_awsize[g] = dir ? d_awsize[g] : t_awsize[g];
        assign p_awburst[g] = dir ? d_awburst[g] : t_awburst[g];
        assign p_awvalid[g] = dir ? d_awvalid[g] : t_awvalid[g];
        assign p_wdata[g] = dir ? d_wdata[g] : t_wdata[g];
        assign p_wid[g] = dir ? d_wid[g] : t_wid[g];
        assign p_wstrb[g] = dir ? d_wstrb[g] : t_wstrb[g];
        assign p_wlast[g] = dir ? d_wlast[g] : t_wlast[g];
        assign p_wvalid[g] = dir ? d_wvalid[g] : t_wvalid[g];
        assign p_bready[g] = dir ? d_bready[g] : t_bready[g];
        qk7_axi_traffic #(.BASE(32'h0100_0000 + 32'(g) * 32'h0080_0000)) u_t
        (   .i_clk(aclk), .i_rst_n(arst_n & ~dir), .i_run(run), .o_idle(t_idle[g]),
            .o_araddr(t_araddr[g]), .o_arid(t_arid[g]), .o_arlen(t_arlen[g]),
            .o_arsize(t_arsize[g]), .o_arburst(t_arburst[g]), .o_arvalid(t_arvalid[g]),
            .i_arready(p_arready[g] & ~dir), .i_rdata(p_rdata[g]), .i_rid(p_rid[g]),
            .i_rresp(p_rresp[g]), .i_rlast(p_rlast[g]), .i_rvalid(p_rvalid[g] & ~dir),
            .o_rready(t_rready[g]), .o_awaddr(t_awaddr[g]), .o_awid(t_awid[g]),
            .o_awlen(t_awlen[g]), .o_awsize(t_awsize[g]), .o_awburst(t_awburst[g]),
            .o_awvalid(t_awvalid[g]), .i_awready(p_awready[g] & ~dir), .o_wdata(t_wdata[g]),
            .o_wid(t_wid[g]), .o_wstrb(t_wstrb[g]), .o_wlast(t_wlast[g]),
            .o_wvalid(t_wvalid[g]), .i_wready(p_wready[g] & ~dir), .i_bid(p_bid[g]),
            .i_bresp(p_bresp[g]), .i_bvalid(p_bvalid[g] & ~dir), .o_bready(t_bready[g]));
    end

    logic         jt_valid = 1'b0, jt_we = 1'b0;
    logic [23:0]  jt_adr = '0;
    logic [127:0] jt_wdat = '0;
    wire          jt_ready, jt_rvalid, port_err;
    wire  [127:0] jt_rdat;
    wire  [27:0]  app_addr;
    wire  [2:0]   app_cmd;
    wire          app_en, app_rdy, wdf_wren, wdf_end, wdf_rdy, rd_valid;
    wire  [127:0] wdf_data, rd_data;
    wire  [15:0]  wdf_mask;
    qk7_hp_bridge #(.HP2(1'b1)) u_dut
    (   .i_aclk(aclk), .i_arst_n(arst_n), .i_clk(clk), .i_rst_n(rst_n), .o_err(port_err),
        .i_hp0_araddr(p_araddr[0]), .i_hp0_arid(p_arid[0]), .i_hp0_arlen(p_arlen[0]),
        .i_hp0_arsize(p_arsize[0]), .i_hp0_arburst(p_arburst[0]), .i_hp0_arvalid(p_arvalid[0]),
        .o_hp0_arready(p_arready[0]), .o_hp0_rdata(p_rdata[0]), .o_hp0_rid(p_rid[0]),
        .o_hp0_rresp(p_rresp[0]), .o_hp0_rlast(p_rlast[0]), .o_hp0_rvalid(p_rvalid[0]),
        .i_hp0_rready(p_rready[0]), .i_hp0_awaddr(p_awaddr[0]), .i_hp0_awid(p_awid[0]),
        .i_hp0_awlen(p_awlen[0]), .i_hp0_awsize(p_awsize[0]), .i_hp0_awburst(p_awburst[0]),
        .i_hp0_awvalid(p_awvalid[0]), .o_hp0_awready(p_awready[0]), .i_hp0_wdata(p_wdata[0]),
        .i_hp0_wid(p_wid[0]), .i_hp0_wstrb(p_wstrb[0]), .i_hp0_wlast(p_wlast[0]),
        .i_hp0_wvalid(p_wvalid[0]), .o_hp0_wready(p_wready[0]), .o_hp0_bid(p_bid[0]),
        .o_hp0_bresp(p_bresp[0]), .o_hp0_bvalid(p_bvalid[0]), .i_hp0_bready(p_bready[0]),
        .i_hp1_araddr(p_araddr[1]), .i_hp1_arid(p_arid[1]), .i_hp1_arlen(p_arlen[1]),
        .i_hp1_arsize(p_arsize[1]), .i_hp1_arburst(p_arburst[1]), .i_hp1_arvalid(p_arvalid[1]),
        .o_hp1_arready(p_arready[1]), .o_hp1_rdata(p_rdata[1]), .o_hp1_rid(p_rid[1]),
        .o_hp1_rresp(p_rresp[1]), .o_hp1_rlast(p_rlast[1]), .o_hp1_rvalid(p_rvalid[1]),
        .i_hp1_rready(p_rready[1]), .i_hp1_awaddr(p_awaddr[1]), .i_hp1_awid(p_awid[1]),
        .i_hp1_awlen(p_awlen[1]), .i_hp1_awsize(p_awsize[1]), .i_hp1_awburst(p_awburst[1]),
        .i_hp1_awvalid(p_awvalid[1]), .o_hp1_awready(p_awready[1]), .i_hp1_wdata(p_wdata[1]),
        .i_hp1_wid(p_wid[1]), .i_hp1_wstrb(p_wstrb[1]), .i_hp1_wlast(p_wlast[1]),
        .i_hp1_wvalid(p_wvalid[1]), .o_hp1_wready(p_wready[1]), .o_hp1_bid(p_bid[1]),
        .o_hp1_bresp(p_bresp[1]), .o_hp1_bvalid(p_bvalid[1]), .i_hp1_bready(p_bready[1]),
        .i_hp2_araddr(p_araddr[2]), .i_hp2_arid(p_arid[2]), .i_hp2_arlen(p_arlen[2]),
        .i_hp2_arsize(p_arsize[2]), .i_hp2_arburst(p_arburst[2]), .i_hp2_arvalid(p_arvalid[2]),
        .o_hp2_arready(p_arready[2]), .o_hp2_rdata(p_rdata[2]), .o_hp2_rid(p_rid[2]),
        .o_hp2_rresp(p_rresp[2]), .o_hp2_rlast(p_rlast[2]), .o_hp2_rvalid(p_rvalid[2]),
        .i_hp2_rready(p_rready[2]), .i_hp2_awaddr(p_awaddr[2]), .i_hp2_awid(p_awid[2]),
        .i_hp2_awlen(p_awlen[2]), .i_hp2_awsize(p_awsize[2]), .i_hp2_awburst(p_awburst[2]),
        .i_hp2_awvalid(p_awvalid[2]), .o_hp2_awready(p_awready[2]), .i_hp2_wdata(p_wdata[2]),
        .i_hp2_wid(p_wid[2]), .i_hp2_wstrb(p_wstrb[2]), .i_hp2_wlast(p_wlast[2]),
        .i_hp2_wvalid(p_wvalid[2]), .o_hp2_wready(p_wready[2]), .o_hp2_bid(p_bid[2]),
        .o_hp2_bresp(p_bresp[2]), .o_hp2_bvalid(p_bvalid[2]), .i_hp2_bready(p_bready[2]),
        .i_jt_valid(jt_valid), .i_jt_we(jt_we), .i_jt_adr(jt_adr), .i_jt_wdat(jt_wdat),
        .o_jt_ready(jt_ready), .o_jt_rvalid(jt_rvalid), .o_jt_rdat(jt_rdat),
        .o_app_addr(app_addr), .o_app_cmd(app_cmd), .o_app_en(app_en), .i_app_rdy(app_rdy),
        .o_app_wdf_data(wdf_data), .o_app_wdf_mask(wdf_mask), .o_app_wdf_wren(wdf_wren),
        .o_app_wdf_end(wdf_end), .i_app_wdf_rdy(wdf_rdy), .i_app_rd_data(rd_data),
        .i_app_rd_data_valid(rd_valid));

    wire          m_wr, m_rd;
    wire  [27:0]  m_adr;
    wire  [127:0] m_wdat;
    wire  [15:0]  m_mask;
    logic [127:0] r_rdat;
    qk7_ui_model u_ui
    (   .i_clk(clk), .i_rst_n(rst_n), .i_app_addr(app_addr), .i_app_cmd(app_cmd),
        .i_app_en(app_en), .o_app_rdy(app_rdy), .i_app_wdf_data(wdf_data),
        .i_app_wdf_mask(wdf_mask), .i_app_wdf_wren(wdf_wren), .i_app_wdf_end(wdf_end),
        .o_app_wdf_rdy(wdf_rdy), .o_app_rd_data(rd_data), .o_app_rd_data_valid(rd_valid),
        .o_mem_wr(m_wr), .o_mem_rd(m_rd), .o_mem_adr(m_adr), .o_mem_wdat(m_wdat),
        .o_mem_mask(m_mask), .i_mem_rdat(r_rdat));
    logic [127:0] mem [logic [23:0]];
    always @(posedge clk) begin
        automatic logic [127:0] old;
        old = mem.exists(m_adr[27:4]) != 0 ? mem[m_adr[27:4]] : '0;
        if (m_rd) r_rdat <= old;
        if (m_wr) begin
            for (int i = 0; i < 16; i++) if (!m_mask[i]) old[8*i +: 8] = m_wdat[8*i +: 8];
            mem[m_adr[27:4]] = old;
        end
    end

    //-----------------------------------------------------------------------------------
    // Tasks for one port. Signals change at the falling edge, so each is seen by one rise
    //-----------------------------------------------------------------------------------
    task automatic quiet_ports();
        for (int p = 0; p < 3; p++) begin
            d_arvalid[p] = 0; d_awvalid[p] = 0; d_wvalid[p] = 0; d_rready[p] = 1; d_bready[p] = 1;
            d_araddr[p] = 0; d_arid[p] = 0; d_arlen[p] = 0; d_arsize[p] = 3; d_arburst[p] = 1;
            d_awaddr[p] = 0; d_awid[p] = 0; d_awlen[p] = 0; d_awsize[p] = 3; d_awburst[p] = 1;
            d_wdata[p] = 0; d_wid[p] = 0; d_wstrb[p] = '1; d_wlast[p] = 0;
        end
    endtask
    task automatic ar(input int p, input logic [31:0] a, input int len);
        @(negedge aclk);
        d_araddr[p] = a; d_arlen[p] = 4'(len); d_arvalid[p] = 1'b1;
        do @(posedge aclk); while (!p_arready[p]);
        @(negedge aclk) d_arvalid[p] = 1'b0;
    endtask
    task automatic aw(input int p, input logic [31:0] a, input int len);
        @(negedge aclk);
        d_awaddr[p] = a; d_awlen[p] = 4'(len); d_awvalid[p] = 1'b1;
        do @(posedge aclk); while (!p_awready[p]);
        @(negedge aclk) d_awvalid[p] = 1'b0;
    endtask
    task automatic w(input int p, input logic [31:0] a, input int len, input logic [31:0] salt);
        @(negedge aclk);
        for (int n = 0; n <= len; n++) begin
            d_wdata[p] = pat(a + 32'(8 * n), salt); d_wlast[p] = (n == len); d_wvalid[p] = 1'b1;
            do @(posedge aclk); while (!p_wready[p]);
            @(negedge aclk);
        end
        d_wvalid[p] = 1'b0;
    endtask
    task automatic b(input int p, input logic [1:0] resp);
        do @(posedge aclk); while (!(p_bvalid[p] && d_bready[p]));
        check("BRESP", p_bresp[p] == resp);
    endtask
    function automatic logic [63:0] pat(input logic [31:0] a, input logic [31:0] salt);
        return {(a >> 3) * 32'h9E37_79B1 ^ salt, (a >> 3) * 32'h85EB_CA77 + salt};
    endfunction
    task automatic r(input int p, input logic [31:0] a, input int len, input logic [31:0] salt,
                     input logic [1:0] resp);
        for (int n = 0; n <= len; n++) begin
            do @(posedge aclk); while (!(p_rvalid[p] && d_rready[p]));
            check($sformatf("HP%0d read %h beat %0d: %h", p, a, n, p_rdata[p]),
                  resp != 0 || p_rdata[p] == pat(a + 32'(8 * n), salt));
            check("RRESP", p_rresp[p] == resp);
            check("RLAST", p_rlast[p] == (n == len));
        end
    endtask

    // JTAG words
    task automatic jt(input bit we, input logic [23:0] a, inout logic [127:0] d);
        @(negedge clk);
        jt_valid = 1'b1; jt_we = we; jt_adr = a; jt_wdat = d;
        do @(posedge clk); while (!jt_ready);
        @(negedge clk) jt_valid = 1'b0;
        if (!we) begin
            while (!jt_rvalid) @(posedge clk);
            d = jt_rdat;
        end
    endtask

    int   n_jt = 0;
    task automatic jt_random();
        automatic logic [127:0] refm [256];
        automatic bit           known [256];
        automatic logic [127:0] d;
        automatic int           k;
        for (int i = 0; i < 256; i++) known[i] = 1'b0;
        while (run) begin
            k = int'($urandom_range(255));
            if (!known[k] || $urandom_range(1) == 0) begin
                d = {$urandom(), $urandom(), $urandom(), $urandom()};
                refm[k] = d; known[k] = 1'b1;
                jt(1'b1, 24'hFF_FF00 + 24'(k), d);
            end
            else begin
                jt(1'b0, 24'hFF_FF00 + 24'(k), d);
                check($sformatf("JTAG word %0d: %h, not %h", k, d, refm[k]), d == refm[k]);
            end
            n_jt++;
            repeat ($urandom_range(20)) @(posedge clk);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The run
    //-----------------------------------------------------------------------------------
    task automatic t_order();
        automatic logic [31:0] a;
        automatic logic [127:0] d;
        for (int k = 0; k < 300; k++) begin
            automatic int p = k % 3;
            automatic int q = (p + 1 + (k / 3) % 2) % 3;
            a = 32'h0200_0000 + 32'(16 * $urandom_range(15));
            fork
                aw(p, a, 1);
                w(p, a, 1, 32'(k));
                b(p, 2'b00);
            join
            if (k % 4 == 0) begin
                jt(1'b0, a[27:4], d);
                check("JTAG sees a port's write", d == {pat(a + 8, 32'(k)), pat(a, 32'(k))});
            end
            else fork
                ar(q, a, 1);
                r(q, a, 1, 32'(k), 2'b00);
            join
        end
    endtask

    task automatic t_slow();
        automatic real t0, alone, beside;
        // HP1 alone, then beside a stuck HP0
        for (int n = 0; n < 16; n++) fork
            aw(1, 32'h0300_0000 + 32'(128 * n), 15);
            w(1, 32'h0300_0000 + 32'(128 * n), 15, 7);
            b(1, 2'b00);
        join
        for (int pass = 0; pass < 2; pass++) begin
            t0 = $realtime;
            for (int n = 0; n < 16; n++) fork
                ar(1, 32'h0300_0000 + 32'(128 * n), 15);
                r(1, 32'h0300_0000 + 32'(128 * n), 15, 7, 2'b00);
            join
            if (pass == 1) beside = $realtime - t0;
            else begin
                alone = $realtime - t0;
                @(negedge aclk);
                d_rready[0] = 1'b0; d_bready[0] = 1'b0;
                fork
                    for (int n = 0; n < 24; n++) aw(0, 32'h0310_0000 + 32'(8 * n), 0);
                    for (int n = 0; n < 24; n++) w(0, 32'h0310_0000 + 32'(8 * n), 0, 9);
                    for (int n = 0; n < 24; n++) ar(0, 32'h0300_0000 + 32'(128 * (n % 16)), 15);
                join_none
                #4us;                           // HP0 has filled what it can
                check("HP0 is stuck", d_arvalid[0] && !p_arready[0]);
            end
        end
        check($sformatf("HP1 goes on beside a stuck HP0: %0.0f ns, alone %0.0f", beside, alone),
              beside < 1.35 * alone + 400.0);
        @(negedge aclk);
        d_rready[0] = 1'b1; d_bready[0] = 1'b1;
        fork
            for (int n = 0; n < 24; n++) r(0, 32'h0300_0000 + 32'(128 * (n % 16)), 15, 7, 2'b00);
            for (int n = 0; n < 24; n++) b(0, 2'b00);
        join
        fork
            ar(0, 32'h0310_0008, 15);
            r(0, 32'h0310_0008, 15, 9, 2'b00);
        join
    endtask

    task automatic flat(input int q, input bit wr);
        automatic logic [31:0] base = 32'h0400_0000 + 32'(q) * 32'h0040_0000;
        fork
            for (int n = 0; n < 200; n++)
                if (wr) aw(q, base + 32'(128 * n), 15);
                else    ar(q, base + 32'(128 * n), 15);
            for (int n = 0; n < 200; n++)
                if (wr) w(q, base + 32'(128 * n), 15, 32'(q));
                else    r(q, base + 32'(128 * n), 15, 32'(q), 2'b00);
            for (int n = 0; n < 200 && wr; n++) b(q, 2'b00);
        join
    endtask
    task automatic t_flat(input bit wr);
        automatic real t0 = $realtime;
        fork
            flat(0, wr);
            flat(1, wr);
            flat(2, wr);
        join
        $display("  three ports %s flat out: %0.0f MB/s, of %0.0f that the console's clock has",
                 wr ? "writing" : "reading", 3.0 * 200 * 128 * 1000.0 / ($realtime - t0), 24.0 * 1000.0 / (2.0 * half));
    endtask

    task automatic t_bad();
        check("o_err is down", !port_err);
        // A narrow single beat is an ordinary one
        d_arsize[0] = 2'b01;
        fork ar(0, 32'h0300_0000, 0); r(0, 32'h0300_0000, 0, 7, 2'b00); join
        check("o_err is still down", !port_err);
        d_arsize[0] = 2'b10;                    // 4-byte beats
        fork ar(0, 32'h0300_0008, 4); r(0, 32'h0300_0008, 4, 7, 2'b10); join
        d_arsize[0] = 2'b11;
        repeat (4) @(posedge clk);
        check("o_err is up", port_err);
        d_awburst[1] = 2'b10;                   // WRAP
        fork
            aw(1, 32'h0300_0000, 3); w(1, 32'h0300_0000, 3, 1234); b(1, 2'b10);
        join
        d_awburst[1] = 2'b01;
        fork ar(1, 32'h0300_0000, 15); r(1, 32'h0300_0000, 15, 7, 2'b00); join
    endtask

    initial begin
        quiet_ports();
        #200 rst_n = 1'b1;
        #200 run = 1'b1;
        fork
            jt_random();
            begin #(us * 1us); run = 1'b0; end
        join
        for (int n = 0; n < 200 && !(t_idle[0] && t_idle[1] && t_idle[2]); n++) #1us;
        check("the traffic comes to an end", t_idle[0] && t_idle[1] && t_idle[2]);
        $display("  random: HP0 %0d reads %0d writes, HP1 %0d reads %0d writes, HP2 %0d reads %0d writes, JTAG %0d words, %0.0f MB/s in all",
                 GEN_T[0].u_t.n_rd, GEN_T[0].u_t.n_wr, GEN_T[1].u_t.n_rd, GEN_T[1].u_t.n_wr,
                 GEN_T[2].u_t.n_rd, GEN_T[2].u_t.n_wr, n_jt,
                 8.0 * real'(GEN_T[0].u_t.n_beats + GEN_T[1].u_t.n_beats + GEN_T[2].u_t.n_beats) / us);
        check("the traffic ran", GEN_T[0].u_t.n_rd > 100 && GEN_T[1].u_t.n_wr > 100
              && GEN_T[2].u_t.n_rd > 100 && n_jt > 50);
        check("no error from the traffic", !port_err);
        @(negedge aclk) dir = 1'b1;
        repeat (10) @(posedge aclk);
        t_order();
        t_slow();
        t_flat(1'b1);
        t_flat(1'b0);
        t_bad();
        errors += GEN_T[0].u_t.errors + GEN_T[1].u_t.errors + GEN_T[2].u_t.errors + u_ui.errors;
        $display("%s: qk7_hp_bridge_tb: %0.2f MHz, UI_LAT %0d, refusing %0d%%: %0d faults",
                 errors == 0 ? "PASS" : "FAIL", 500.0 / half, u_ui.lat, u_ui.refuse, errors);
        $finish;
    end
    initial begin
        #((us + 3000) * 1us);
        $display("FAIL: qk7_hp_bridge_tb: timed out");
        $finish;
    end
endmodule : qk7_hp_bridge_tb
`default_nettype wire
