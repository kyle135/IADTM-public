//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ahb_n_to_1_arbiter_tb.sv
//  Module:      ahb_n_to_1_arbiter_tb
//  Description:
//      1. Equivalence: ahb_n_to_1_arbiter with NUM_MASTERS = 4 and ahb_4_to_1_arbiter see
//         the same random inputs (requests, controls, write data, slave HREADY/HRDATA)
//         every cycle, including random resets; every output must match every cycle.
//      2. Five masters (the mips32_1x4 data bus with the debug master): random, AHB-legal
//         single-transfer masters (each holds its address phase until accepted, then
//         idles through its data phase) against a slave with random wait states. Every
//         master must be served, every data phase must go to the master whose address
//         phase was accepted, and read data must reach that master.
//      +CYCLES=n sets the cycles for each part (default 200000).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ahb_n_to_1_arbiter_tb;
    localparam int AW = 32, DW = 32;

    logic clk = 1'b0;
    always #5 clk = ~clk;

    int cycles = 200000;
    int fail_cnt = 0;

    //-----------------------------------------------------------------------------------
    // Part 1: equivalence at four masters
    //-----------------------------------------------------------------------------------
    logic                rst4_n = 1'b0;
    logic [3:0][AW-1:0]  m_addr;
    logic [3:0]          m_write;
    logic [3:0][2:0]     m_size;
    logic [3:0][1:0]     m_trans;
    logic [3:0][3:0]     m_prot;
    logic [3:0][DW-1:0]  m_wdata;
    logic [DW-1:0]       s_rdata;
    logic                s_ready;

    // ahb_4_to_1_arbiter outputs
    wire                 r_sel;
    wire [AW-1:0]        r_addr;
    wire                 r_write;
    wire [2:0]           r_size;
    wire [1:0]           r_trans, r_master;
    wire [3:0]           r_prot;
    wire [DW-1:0]        r_wdata;
    wire [DW-1:0]        r_rdata0, r_rdata1, r_rdata2, r_rdata3;
    wire                 r_ready0, r_ready1, r_ready2, r_ready3;

    // ahb_n_to_1_arbiter outputs
    wire                 n_sel;
    wire [AW-1:0]        n_addr;
    wire                 n_write;
    wire [2:0]           n_size;
    wire [1:0]           n_trans, n_master;
    wire [3:0]           n_prot;
    wire [DW-1:0]        n_wdata;
    wire [3:0][DW-1:0]   n_rdata;
    wire [3:0]           n_ready;

    ahb_4_to_1_arbiter u_ref (
        .clk(clk), .rst_n(rst4_n),
        .s_HSEL(r_sel), .s_HADDR(r_addr), .s_HWRITE(r_write), .s_HSIZE(r_size),
        .s_HTRANS(r_trans), .s_HPROT(r_prot), .s_HWDATA(r_wdata),
        .s_HRDATA(s_rdata), .s_HREADY(s_ready), .s_master(r_master),
        .m0_HADDR(m_addr[0]), .m0_HWRITE(m_write[0]), .m0_HSIZE(m_size[0]), .m0_HTRANS(m_trans[0]),
        .m0_HPROT(m_prot[0]), .m0_HWDATA(m_wdata[0]), .m0_HRDATA(r_rdata0), .m0_HREADY(r_ready0),
        .m1_HADDR(m_addr[1]), .m1_HWRITE(m_write[1]), .m1_HSIZE(m_size[1]), .m1_HTRANS(m_trans[1]),
        .m1_HPROT(m_prot[1]), .m1_HWDATA(m_wdata[1]), .m1_HRDATA(r_rdata1), .m1_HREADY(r_ready1),
        .m2_HADDR(m_addr[2]), .m2_HWRITE(m_write[2]), .m2_HSIZE(m_size[2]), .m2_HTRANS(m_trans[2]),
        .m2_HPROT(m_prot[2]), .m2_HWDATA(m_wdata[2]), .m2_HRDATA(r_rdata2), .m2_HREADY(r_ready2),
        .m3_HADDR(m_addr[3]), .m3_HWRITE(m_write[3]), .m3_HSIZE(m_size[3]), .m3_HTRANS(m_trans[3]),
        .m3_HPROT(m_prot[3]), .m3_HWDATA(m_wdata[3]), .m3_HRDATA(r_rdata3), .m3_HREADY(r_ready3));

    ahb_n_to_1_arbiter #(.NUM_MASTERS(4)) u_n4 (
        .clk(clk), .rst_n(rst4_n),
        .s_HSEL(n_sel), .s_HADDR(n_addr), .s_HWRITE(n_write), .s_HSIZE(n_size),
        .s_HTRANS(n_trans), .s_HPROT(n_prot), .s_HWDATA(n_wdata),
        .s_HRDATA(s_rdata), .s_HREADY(s_ready), .s_master(n_master),
        .m_HADDR(m_addr), .m_HWRITE(m_write), .m_HSIZE(m_size), .m_HTRANS(m_trans),
        .m_HPROT(m_prot), .m_HWDATA(m_wdata), .m_HRDATA(n_rdata), .m_HREADY(n_ready));

    task automatic compare(input int cyc);
        logic [3:0]          rr = {r_ready3, r_ready2, r_ready1, r_ready0};
        logic [3:0][DW-1:0]  rd = {r_rdata3, r_rdata2, r_rdata1, r_rdata0};
        if ({r_sel, r_addr, r_write, r_size, r_trans, r_prot, r_wdata, r_master, rr, rd} !==
            {n_sel, n_addr, n_write, n_size, n_trans, n_prot, n_wdata, n_master, n_ready, n_rdata}) begin
            fail_cnt++;
            if (fail_cnt <= 10)
                $display("FAIL: equivalence cycle %0d: sel %b/%b master %0d/%0d ready %b/%b addr %h/%h wdata %h/%h",
                         cyc, r_sel, n_sel, r_master, n_master, rr, n_ready, r_addr, n_addr, r_wdata, n_wdata);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Part 2: five legal masters on a slave with wait states
    //-----------------------------------------------------------------------------------
    localparam int N5 = 5;
    logic                 rst5_n = 1'b0;
    logic [N5-1:0][AW-1:0] q_addr;
    logic [N5-1:0]         q_write;
    logic [N5-1:0][1:0]    q_trans;
    logic [N5-1:0][DW-1:0] q_wdata;
    wire  [N5-1:0][DW-1:0] q_rdata;
    wire  [N5-1:0]         q_ready;
    wire                   q_sel, q_swrite;
    wire  [AW-1:0]         q_saddr;
    wire  [1:0]            q_strans;
    wire  [DW-1:0]         q_swdata;
    wire  [2:0]            q_master;
    logic                  q_sready = 1'b1;

    // Slave: a data phase follows each accepted address phase; read data = ~address
    logic                  sl_dp = 1'b0, sl_dp_wr = 1'b0;
    logic [AW-1:0]         sl_dp_addr;
    wire  [DW-1:0]         q_srdata = (sl_dp && !sl_dp_wr) ? ~sl_dp_addr : 32'hX;

    ahb_n_to_1_arbiter #(.NUM_MASTERS(N5)) u_n5 (
        .clk(clk), .rst_n(rst5_n),
        .s_HSEL(q_sel), .s_HADDR(q_saddr), .s_HWRITE(q_swrite), .s_HSIZE(),
        .s_HTRANS(q_strans), .s_HPROT(), .s_HWDATA(q_swdata),
        .s_HRDATA(q_srdata), .s_HREADY(q_sready), .s_master(q_master),
        .m_HADDR(q_addr), .m_HWRITE(q_write), .m_HSIZE({N5{3'd2}}), .m_HTRANS(q_trans),
        .m_HPROT({N5{4'd3}}), .m_HWDATA(q_wdata), .m_HRDATA(q_rdata), .m_HREADY(q_ready));

    // Master state: 0 idle, 1 address phase, 2 data phase
    int m_state [N5];
    int served  [N5];
    int seq     [N5];

    // Each master tags its address with its number and a sequence count, so the slave
    // can tell whose transfer it sees.
    always @(posedge clk) begin
        if (!rst5_n) begin
            sl_dp <= 1'b0;
        end
        else if (q_sready) begin
            if (sl_dp && sl_dp_wr && q_swdata !== {sl_dp_addr[31:28], 28'(~sl_dp_addr[27:0])}) begin
                fail_cnt++;
                if (fail_cnt <= 10)
                    $display("FAIL: write data %h for address %h (master %0d)", q_swdata, sl_dp_addr, sl_dp_addr[31:28]);
            end
            sl_dp      <= q_sel && q_strans[1];
            sl_dp_wr   <= q_swrite;
            sl_dp_addr <= q_saddr;
            if (q_sel && q_strans[1] && q_saddr[31:28] != 4'(q_master)) begin
                fail_cnt++;
                if (fail_cnt <= 10)
                    $display("FAIL: s_master %0d but address %h belongs to master %0d", q_master, q_saddr, q_saddr[31:28]);
            end
        end
    end

    always @(posedge clk) begin
        for (int m = 0; m < N5; m++) begin
            if (!rst5_n) begin
                m_state[m] = 0;
                q_trans[m] <= 2'b00;
            end
            else begin
                case (m_state[m])
                    1: if (q_ready[m]) begin                     // address accepted
                           m_state[m] = 2;
                           q_trans[m] <= 2'b00;
                       end
                    2: if (q_ready[m]) begin                     // data phase done
                           if (!q_write[m] && q_rdata[m] !== ~q_addr[m]) begin
                               fail_cnt++;
                               if (fail_cnt <= 10)
                                   $display("FAIL: master %0d read %h from %h", m, q_rdata[m], q_addr[m]);
                           end
                           served[m]++;
                           m_state[m] = 0;
                       end
                    default: ;
                endcase
                if (m_state[m] == 0 && $urandom_range(3) == 0) begin
                    seq[m]++;
                    q_addr[m]  <= {4'(m), 28'(seq[m] * 4)};
                    q_write[m] <= 1'($urandom);
                    q_wdata[m] <= {4'(m), 28'(~(seq[m] * 4))};
                    q_trans[m] <= 2'b10;
                    m_state[m] = 1;
                end
            end
        end
    end

    // Slave wait states: HREADY low one cycle in four
    always @(negedge clk) begin
        q_sready <= ($urandom_range(3) != 0);
    end

    //-----------------------------------------------------------------------------------
    // Test
    //-----------------------------------------------------------------------------------
    initial begin
        void'($value$plusargs("CYCLES=%d", cycles));

        // Part 1
        for (int c = 0; c < cycles; c++) begin
            @(negedge clk);
            if (c > 0) compare(c);
            rst4_n  = (c > 4) && ($urandom_range(5000) != 0);
            for (int m = 0; m < 4; m++) begin
                m_addr[m]  = $urandom;
                m_write[m] = 1'($urandom);
                m_size[m]  = 3'($urandom);
                m_trans[m] = ($urandom_range(2) == 0) ? 2'b00 : 2'($urandom);
                m_prot[m]  = 4'($urandom);
                m_wdata[m] = $urandom;
            end
            s_rdata = $urandom;
            s_ready = ($urandom_range(3) != 0);
            #1 compare(c);
        end
        $display("INFO: part 1: %0d cycles of four-master equivalence, %0d mismatches", cycles, fail_cnt);

        // Part 2
        repeat (3) @(posedge clk);
        rst5_n = 1'b1;
        repeat (cycles) @(posedge clk);
        for (int m = 0; m < N5; m++) begin
            $display("INFO: part 2: master %0d served %0d transfers", m, served[m]);
            if (served[m] < cycles / 50) begin
                fail_cnt++;
                $display("FAIL: master %0d starved (%0d transfers)", m, served[m]);
            end
        end

        if (fail_cnt == 0) $display("PASS: ahb_n_to_1_arbiter_tb");
        else               $fatal(1, "FAIL: ahb_n_to_1_arbiter_tb (%0d failures)", fail_cnt);
        $finish;
    end
endmodule

`default_nettype wire
