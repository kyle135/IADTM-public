//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sdram_hy57v641620_controller_tb.sv
// Module:      sdram_hy57v641620_controller_tb
// Description: Directed and random self-checking testbench for the SDR SDRAM controller.
//
//              Two controller configurations run side by side, each against its own
//              strict SDRAM model (sdram_hy57_model below):
//                A: CLK_HZ 1 MHz (init and refresh counters shrunk), CAS 2, every
//                   timing one clock.
//                B: CLK_HZ 10 MHz, CAS 3, RD_CAP_CYC 1 with one clock of read flight
//                   time in the model, tRCD 4, tRP 3, tRC 7, tRAS 6 clocks.
//              The model decodes ACTIVE, READ, WRITE, PRECHARGE, AUTO REFRESH and
//              LOAD MODE off {cs,ras,cas,we}; checks the mode word (burst length 1,
//              the configured CAS latency, reserved bits 0); writes every burst beat
//              the mode asks for (so a longer burst corrupts the next column); drives
//              read data for exactly the one clock CAS latency gives; and checks tRP,
//              tRC, tRCD, tRAS, tWR + tRP and tMRD between commands, and that the
//              controller is not driving DQ while it reads.
//              Tests per configuration: init, word write/read on two banks, byte mask,
//              a neighbouring column left alone, ready/idle, and 400 random
//              operations against a reference memory (refreshes interleave).
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

//---------------------------------------------------------------------------------------
// Strict functional SDRAM model (one row per bank tracked, 4096 words stored).
//---------------------------------------------------------------------------------------
module sdram_hy57_model #(
    parameter int CL    = 2,   // expected CAS latency
    parameter int DELAY = 0,   // extra read flight time, clocks
    parameter int C_RCD = 1,
    parameter int C_RP  = 1,
    parameter int C_RC  = 1,
    parameter int C_RAS = 1,
    parameter int T_WR  = 2
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         cke, cs_n, ras_n, cas_n, we_n, ldqm, udqm,
    input  wire  [1:0]  bs,
    input  wire  [11:0] a,
    inout  wire  [15:0] dq,
    input  wire         ctrl_dq_oe,
    output int          errors,
    output int          refreshes
);
    localparam [3:0] CMD_LMR = 4'b0000, CMD_REF = 4'b0001, CMD_PRE = 4'b0010,
                     CMD_ACT = 4'b0011, CMD_WR  = 4'b0100, CMD_RD  = 4'b0101;
    localparam longint NEVER = -1_000_000;

    wire [3:0] cmd = {cs_n, ras_n, cas_n, we_n};

    reg  [15:0] mem [0:4095];
    reg  [11:0] row [0:3];
    reg  [15:0] m_dq;
    reg         m_dq_oe;
    reg  [11:0] mode;
    int         burst;                       // burst length from the mode word
    reg  [11:0] wr_idx;                      // next burst beat's word
    int         wr_left;                     // write beats still to take
    reg  [11:0] rd_idx  [0:7];               // read pipeline: word and countdown
    int         rd_cnt  [0:7];
    longint     t, t_pre, t_ref, t_lmr, t_act, t_rd, t_wr;

    assign dq = m_dq_oe ? m_dq : 16'hzzzz;

    function automatic [11:0] idx_of(input [11:0] r, input [1:0] b, input [7:0] c);
        idx_of = {r[1:0], b, c};
    endfunction

    task automatic need(input string what, input longint since, input int min);
        if (t - since < min) begin
            errors++;
            $display("[MODEL CL%0d] t=%0d %s: %0d clocks, need %0d", CL, t, what, t - since, min);
        end
    endtask

    task automatic bad(input string what);
        errors++;
        $display("[MODEL CL%0d] t=%0d %s", CL, t, what);
    endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_dq_oe <= 1'b0; errors = 0; refreshes = 0; burst = 0; wr_left = 0;
            t = 0; t_pre = NEVER; t_ref = NEVER; t_lmr = NEVER; t_act = NEVER;
            t_rd = NEVER; t_wr = NEVER;
            for (int i = 0; i < 8; i++) rd_cnt[i] = 0;
        end else begin
            t++;
            m_dq_oe <= 1'b0;

            // Remaining write burst beats take whatever is on DQ.
            if (wr_left > 0) begin
                if (!ldqm) mem[wr_idx][7:0]  <= dq[7:0];
                if (!udqm) mem[wr_idx][15:8] <= dq[15:8];
                wr_idx  = {wr_idx[11:8], wr_idx[7:0] + 8'd1};
                wr_left--;
            end

            // Read pipeline: drive a word for the one clock before its capture edge.
            for (int i = 0; i < 8; i++) begin
                if (rd_cnt[i] > 0) begin
                    if (rd_cnt[i] == 1) begin
                        m_dq    <= mem[rd_idx[i]];
                        m_dq_oe <= 1'b1;
                        if (ctrl_dq_oe) bad("DQ driven by the controller during a read");
                    end
                    rd_cnt[i]--;
                end
            end

            if (cke && !cs_n) begin
                case (cmd)
                    CMD_PRE: t_pre = t;
                    CMD_REF: begin
                        need("PRECHARGE -> REFRESH (tRP)", t_pre, C_RP);
                        need("REFRESH -> REFRESH (tRC)", t_ref, C_RC);
                        need("ACTIVE -> REFRESH (tRC)", t_act, C_RC);
                        need("READ -> REFRESH (1 + tRP)", t_rd, 1 + C_RP);
                        need("WRITE -> REFRESH (tWR + tRP)", t_wr, T_WR + C_RP);
                        t_ref = t; refreshes++;
                    end
                    CMD_LMR: begin
                        need("REFRESH -> LOAD MODE (tRC)", t_ref, C_RC);
                        mode = a;
                        case (a[2:0])
                            3'b000: burst = 1; 3'b001: burst = 2;
                            3'b010: burst = 4; 3'b011: burst = 8;
                            default: burst = 1;
                        endcase
                        if (a[2:0] != 3'b000) bad($sformatf("mode word %03h: burst length not 1", a));
                        if (a[6:4] != 3'(CL)) bad($sformatf("mode word %03h: CAS latency not %0d", a, CL));
                        if (a[11:7] != 5'd0 || a[3]) bad($sformatf("mode word %03h: reserved or option bits set", a));
                        t_lmr = t;
                    end
                    CMD_ACT: begin
                        need("LOAD MODE -> ACTIVE (tMRD)", t_lmr, 2);
                        need("REFRESH -> ACTIVE (tRC)", t_ref, C_RC);
                        need("ACTIVE -> ACTIVE (tRC)", t_act, C_RC);
                        need("READ -> ACTIVE (1 + tRP)", t_rd, 1 + C_RP);
                        need("WRITE -> ACTIVE (tWR + tRP)", t_wr, T_WR + C_RP);
                        row[bs] = a;
                        t_act = t;
                    end
                    CMD_WR: begin
                        need("ACTIVE -> WRITE (tRCD)", t_act, C_RCD);
                        need("ACTIVE -> auto-precharge after WRITE (tRAS)", t_act, C_RAS - T_WR);
                        if (!ctrl_dq_oe) bad("WRITE without data on DQ");
                        wr_idx = idx_of(row[bs], bs, a[7:0]);
                        if (!ldqm) mem[wr_idx][7:0]  <= dq[7:0];
                        if (!udqm) mem[wr_idx][15:8] <= dq[15:8];
                        wr_idx  = {wr_idx[11:8], wr_idx[7:0] + 8'd1};
                        wr_left = burst - 1;
                        t_wr = t;
                    end
                    CMD_RD: begin
                        need("ACTIVE -> READ (tRCD)", t_act, C_RCD);
                        need("ACTIVE -> auto-precharge after READ (tRAS)", t_act, C_RAS - 1);
                        for (int i = 0; i < 8; i++) begin
                            if (rd_cnt[i] == 0) begin
                                rd_idx[i] = idx_of(row[bs], bs, a[7:0]);
                                rd_cnt[i] = CL - 1 + DELAY;
                                break;
                            end
                        end
                        t_rd = t;
                    end
                    default: ;
                endcase
            end
        end
    end
endmodule : sdram_hy57_model

//---------------------------------------------------------------------------------------
// One controller configuration, its model and its tests.
//---------------------------------------------------------------------------------------
module sdram_hy57_cfg_tb #(
    parameter string NAME        = "A",
    parameter int    CLK_HZ      = 1_000_000,
    parameter int    CAS_LATENCY = 2,
    parameter int    RD_CAP_CYC  = 0,
    parameter int    T_RCD_NS    = 20,
    parameter int    T_RP_NS     = 20,
    parameter int    T_RC_NS     = 70,
    parameter int    T_RAS_NS    = 49,
    parameter int    T_WR_CYC    = 2
) (
    output logic done,
    output int   fails
);
    function automatic int ns2cyc(input int ns);
        int c;
        c = int'((longint'(ns) * longint'(CLK_HZ) + 64'd999_999_999) / 64'd1_000_000_000);
        ns2cyc = (c < 1) ? 1 : c;
    endfunction

    logic         clk = 1'b0;
    logic         rst_n;
    logic         cmd_valid, cmd_write;
    logic [23:0]  cmd_addr;
    logic [15:0]  cmd_wdata;
    logic [1:0]   cmd_wstrb;
    wire          cmd_ready;
    wire          rsp_valid;
    wire  [15:0]  rsp_rdata;
    wire          init_done, busy;
    wire          sd_clk, sd_cke, sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n;
    wire          sd_ldqm, sd_udqm;
    wire  [1:0]   sd_bs;
    wire  [11:0]  sd_a;
    wire  [15:0]  sd_dq;
    int           model_errors, refreshes;
    int           pass_count = 0, fail_count = 0;

    always #5 clk = ~clk;

    sdram_hy57v641620_controller #(
        .CLK_HZ(CLK_HZ), .CAS_LATENCY(CAS_LATENCY), .RD_CAP_CYC(RD_CAP_CYC),
        .T_RCD_NS(T_RCD_NS), .T_RP_NS(T_RP_NS), .T_RC_NS(T_RC_NS), .T_RAS_NS(T_RAS_NS),
        .T_WR_CYC(T_WR_CYC)
    ) dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_cmd_valid(cmd_valid), .i_cmd_write(cmd_write), .i_cmd_addr(cmd_addr),
        .i_cmd_wdata(cmd_wdata), .i_cmd_wstrb(cmd_wstrb), .o_cmd_ready(cmd_ready),
        .o_rsp_valid(rsp_valid), .o_rsp_rdata(rsp_rdata),
        .o_init_done(init_done), .o_busy(busy),
        .o_sd_clk(sd_clk), .o_sd_cke(sd_cke), .o_sd_cs_n(sd_cs_n),
        .o_sd_ras_n(sd_ras_n), .o_sd_cas_n(sd_cas_n), .o_sd_we_n(sd_we_n),
        .o_sd_ldqm(sd_ldqm), .o_sd_udqm(sd_udqm), .o_sd_bs(sd_bs), .o_sd_a(sd_a),
        .io_sd_dq(sd_dq)
    );

    sdram_hy57_model #(
        .CL(CAS_LATENCY), .DELAY(RD_CAP_CYC),
        .C_RCD(ns2cyc(T_RCD_NS)), .C_RP(ns2cyc(T_RP_NS)), .C_RC(ns2cyc(T_RC_NS)),
        .C_RAS(ns2cyc(T_RAS_NS)), .T_WR(T_WR_CYC)
    ) u_model (
        .clk(clk), .rst_n(rst_n),
        .cke(sd_cke), .cs_n(sd_cs_n), .ras_n(sd_ras_n), .cas_n(sd_cas_n), .we_n(sd_we_n),
        .ldqm(sd_ldqm), .udqm(sd_udqm), .bs(sd_bs), .a(sd_a), .dq(sd_dq),
        .ctrl_dq_oe(dut.r_dq_oe), .errors(model_errors), .refreshes(refreshes)
    );

    task automatic check(input string name, input logic cond);
        if (cond) begin pass_count++; $display("[PASS %s] %s", NAME, name); end
        else      begin fail_count++; $display("[FAIL %s] %s", NAME, name); end
    endtask

    task automatic do_write(input [23:0] a, input [15:0] d, input [1:0] strb);
        cmd_addr = a; cmd_wdata = d; cmd_wstrb = strb; cmd_write = 1'b1;
        cmd_valid = 1'b1;
        wait (rsp_valid == 1'b1);
        @(negedge clk); cmd_valid = 1'b0;
        @(negedge clk);
    endtask

    task automatic do_read(input [23:0] a, output [15:0] d);
        cmd_addr = a; cmd_write = 1'b0; cmd_wstrb = 2'b11;
        cmd_valid = 1'b1;
        wait (rsp_valid == 1'b1);
        d = rsp_rdata;
        @(negedge clk); cmd_valid = 1'b0;
        @(negedge clk);
    endtask

    logic [15:0] rd;
    logic [15:0] ref_mem [0:4095];
    bit          ref_ok  [0:4095];
    int          bad_reads;

    // Word address whose model index is i: {row[1:0], bank, col} = addr[11:10], [9:8], [7:0].
    function automatic [23:0] addr_of(input [11:0] i, input [9:0] row_hi);
        addr_of = {2'b00, row_hi, i};
    endfunction

    initial begin
        done = 1'b0; fails = 0;
        rst_n = 1'b0; cmd_valid = 1'b0; cmd_write = 1'b0;
        cmd_addr = '0; cmd_wdata = '0; cmd_wstrb = 2'b11;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        // T0 - init completes
        wait (init_done == 1'b1);
        check("T0 init_done asserted", init_done === 1'b1);
        @(negedge clk);

        // T1 - word write/read-back, bank 0
        do_write(24'h000010, 16'h1234, 2'b11);
        do_read (24'h000010, rd);
        check("T1 read-back A == 0x1234", rd === 16'h1234);

        // T2 - word write/read-back, bank 1 (exercises ACTIVE bank latch)
        do_write(24'h000125, 16'h5678, 2'b11);
        do_read (24'h000125, rd);
        check("T2 read-back B == 0x5678", rd === 16'h5678);
        do_read (24'h000010, rd);
        check("T2 A still == 0x1234 (no aliasing)", rd === 16'h1234);

        // T3 - byte-masked write (low byte only) over A
        do_write(24'h000010, 16'hFFFF, 2'b01);
        do_read (24'h000010, rd);
        check("T3 masked write: A == 0x12FF", rd === 16'h12FF);

        // T4 - writing a column leaves the next one alone (a burst of 2 would not)
        do_write(24'h000020, 16'hAAAA, 2'b11);
        do_write(24'h000021, 16'h5555, 2'b11);
        do_write(24'h000020, 16'hC3C3, 2'b11);
        do_read (24'h000021, rd);
        check("T4 next column unchanged == 0x5555", rd === 16'h5555);
        do_read (24'h000020, rd);
        check("T4 column == 0xC3C3", rd === 16'hC3C3);

        // T5 - controller returns to a ready/idle state
        wait (cmd_ready == 1'b1);
        check("T5 cmd_ready high when idle", cmd_ready === 1'b1);
        check("T5 busy low when ready",      busy === 1'b0);

        // T6 - 400 random reads and writes against a reference memory. The row's
        // upper bits vary but the model keeps only row[1:0], so they alias by design.
        for (int i = 0; i < 4096; i++) ref_ok[i] = 1'b0;
        bad_reads = 0;
        for (int n = 0; n < 400; n++) begin
            logic [11:0] i;
            logic [15:0] d;
            logic [1:0]  s;
            i = 12'($urandom_range(0, 4095));
            if (!ref_ok[i] || $urandom_range(0, 1)) begin
                d = 16'($urandom);
                s = ref_ok[i] ? 2'($urandom_range(1, 3)) : 2'b11;
                do_write(addr_of(i, 10'($urandom)), d, s);
                if (s[0]) ref_mem[i][7:0]  = d[7:0];
                if (s[1]) ref_mem[i][15:8] = d[15:8];
                ref_ok[i] = 1'b1;
            end else begin
                do_read(addr_of(i, 10'($urandom)), rd);
                if (rd !== ref_mem[i]) begin
                    bad_reads++;
                    if (bad_reads <= 4)
                        $display("[%s] T6 word %03h read %04h, expected %04h", NAME, i, rd, ref_mem[i]);
                end
            end
        end
        check("T6 random traffic: every read matches", bad_reads == 0);
        check("T6 refreshes interleaved", refreshes > 2);

        check("model: no protocol or timing violations", model_errors == 0);

        $display("=== %s SUMMARY: %0d PASS, %0d FAIL ===", NAME, pass_count, fail_count);
        fails = fail_count;
        done  = 1'b1;
    end
endmodule : sdram_hy57_cfg_tb

//---------------------------------------------------------------------------------------
// Top: both configurations.
//---------------------------------------------------------------------------------------
module sdram_hy57v641620_controller_tb;
    logic done_a, done_b;
    int   fails_a, fails_b;

    sdram_hy57_cfg_tb #(.NAME("A"), .CLK_HZ(1_000_000), .CAS_LATENCY(2), .RD_CAP_CYC(0))
        u_a (.done(done_a), .fails(fails_a));

    sdram_hy57_cfg_tb #(.NAME("B"), .CLK_HZ(10_000_000), .CAS_LATENCY(3), .RD_CAP_CYC(1),
                        .T_RCD_NS(400), .T_RP_NS(300), .T_RC_NS(700), .T_RAS_NS(600),
                        .T_WR_CYC(2))
        u_b (.done(done_b), .fails(fails_b));

    initial begin
        wait (done_a === 1'b1 && done_b === 1'b1);
        if (fails_a + fails_b == 0) $display("[sdram_hy57v641620_controller_tb] SIMULATION PASS");
        else                        $display("[sdram_hy57v641620_controller_tb] SIMULATION FAIL");
        if (fails_a + fails_b != 0) $fatal(1, "sdram tb: %0d checks failed", fails_a + fails_b);
        $finish;
    end

    initial begin
        #200000000;
        $fatal(1, "sdram tb: timeout (no completion)");
    end
endmodule : sdram_hy57v641620_controller_tb
`default_nettype wire
