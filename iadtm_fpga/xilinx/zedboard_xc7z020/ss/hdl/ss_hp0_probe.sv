//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_hp0_probe.sv
//  Module:      ss_hp0_probe
//  Description:
//      Saturn Gate 3 step 4 (iadtm_ip/units/consoles/ss/doc/SS_GATE3.md): measures an
//      AXI3 slave's latency the way ss_ddr uses it, one transaction at a time, for the
//      ZedBoard's S_AXI_HP0 (hdl/ss_hp0_zedboard.sv) and for the bench
//      (hvl/ss_hp0_probe_tb.sv).
//
//      A run, started by i_start (or once after reset), does N of each, at BASE + k x
//      STRIDE (k = 0 .. N-1, wrapping in 4 MB):
//        1. a single-beat write of a pattern of k (all 8 strobes);
//        2. a single-beat read, checked against the pattern;
//        3. a two-beat burst read of the 16-byte line (as ss_ddr reads a line fill),
//           its first beat checked.
//      Every latency counts clocks between two edges at which the handshakes are seen:
//        rd1   a single read's AR handshake to its R beat
//        rd2   a burst's AR handshake to its first beat
//        gap   a burst's first beat to its second
//        wr    a write's later handshake (AW or W) to its B response
//        arw   a read's ARVALID rising to its AR handshake (the port's accept time)
//        aww   a write's AWVALID rising to its AW handshake
//      For each: min, max and the sum (over N; for arw over the 2N reads).
//      o_res is the result that i_sel picks, as {min[15:0], max[15:0], sum[31:0]}:
//        0 rd1, 1 rd2, 2 gap, 3 wr, 4 arw, 5 aww,
//        6 {16'(N), 8'(runs), 6'd0, o_err, o_done, 32'(clocks of the last run)},
//        7 {32'(data mismatches), 32'(AXI responses other than OKAY)}.
//      o_err: a mismatch, a bad response or a timeout (no handshake in 2^16 clocks; the
//      DDR is not up). o_done: a run has finished since the last start.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_hp0_probe
#(  parameter logic [31:0] BASE   = 32'h0200_0000,
    parameter logic [31:0] STRIDE = 32'h0000_1040,   // 4 KB + 64: rows and banks vary
    parameter int          N      = 256
)
(   input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire           i_start,              // a rising edge starts a run
    input  wire  [2:0]    i_sel,                // result shown on o_res
    output logic [63:0]   o_res,
    output logic          o_done,
    output logic          o_err,
    // AXI3 master, 64 bits
    output logic [31:0]   o_araddr,
    output logic [5:0]    o_arid,
    output logic [3:0]    o_arlen,
    output logic [1:0]    o_arsize,
    output logic [1:0]    o_arburst,
    output logic          o_arvalid,
    input  wire           i_arready,
    input  wire  [63:0]   i_rdata,
    input  wire  [5:0]    i_rid,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic [5:0]    o_awid,
    output logic [3:0]    o_awlen,
    output logic [1:0]    o_awsize,
    output logic [1:0]    o_awburst,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic [5:0]    o_wid,
    output logic [7:0]    o_wstrb,
    output logic          o_wlast,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [5:0]    i_bid,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);
    localparam int KW = $clog2(N);

    typedef enum logic [2:0] { P_IDLE, P_WR, P_RD1, P_RD2, P_NEXT } phase_t;
    typedef enum logic [2:0] { T_ISSUE, T_AW, T_B, T_AR, T_R } step_t;

    phase_t      r_ph;
    step_t       r_st;
    logic [KW:0] r_k;
    logic        r_beat;
    logic        r_aw_ok, r_w_ok;
    logic [15:0] r_cnt;                         // clocks since the timing started
    logic [15:0] r_wait;                        // clocks since the VALID rose
    logic [31:0] r_clocks;                      // clocks of the run
    logic [7:0]  r_runs;
    logic [31:0] r_mism, r_bad;
    logic        r_start_q;

    // min, max, sum for rd1, rd2, gap, wr, arw, aww
    logic [15:0] r_min [6];
    logic [15:0] r_max [6];
    logic [31:0] r_sum [6];

    // The pattern for k: distinct in every byte, never 0.
    function automatic logic [63:0] f_pat(input logic [KW:0] k);
        logic [31:0] a;
        a = 32'h9E37_79B9 * (32'(k) + 32'd1);
        return {a ^ 32'h5A5A_A5A5, ~a};
    endfunction

    wire [31:0] w_addr = BASE + ((32'(r_k[KW-1:0]) * STRIDE) & 32'h003F_FFF0);

    task automatic note(input logic [2:0] i, input logic [15:0] v);
        if (v < r_min[i]) r_min[i] <= v;
        if (v > r_max[i]) r_max[i] <= v;
        r_sum[i] <= r_sum[i] + 32'(v);
    endtask

    assign o_arid = '0; assign o_arsize = 2'b11; assign o_arburst = 2'b01;
    assign o_awid = '0; assign o_awlen = '0; assign o_awsize = 2'b11; assign o_awburst = 2'b01;
    assign o_wid = '0; assign o_wstrb = 8'hFF; assign o_wlast = 1'b1;
    assign o_rready = (r_st == T_R);
    assign o_bready = (r_st == T_B);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_ph <= P_NEXT; r_st <= T_ISSUE; r_k <= '0; r_beat <= 1'b0;
            r_aw_ok <= 1'b0; r_w_ok <= 1'b0; r_cnt <= '0; r_wait <= '0;
            r_clocks <= '0; r_runs <= '0; r_mism <= '0; r_bad <= '0; r_start_q <= 1'b0;
            o_done <= 1'b0; o_err <= 1'b0;
            o_arvalid <= 1'b0; o_araddr <= '0; o_arlen <= '0;
            o_awvalid <= 1'b0; o_awaddr <= '0; o_wvalid <= 1'b0; o_wdata <= '0;
            for (int i = 0; i < 6; i++) begin r_min[i] <= '1; r_max[i] <= '0; r_sum[i] <= '0; end
        end else begin
            r_start_q <= i_start;
            r_cnt  <= r_cnt + 16'd1;
            r_wait <= r_wait + 16'd1;
            if (r_ph != P_IDLE && r_ph != P_NEXT) r_clocks <= r_clocks + 32'd1;

            unique case (r_ph)
                P_IDLE: if (i_start && !r_start_q) r_ph <= P_NEXT;
                P_NEXT: begin                   // a new run
                    o_done <= 1'b0; o_err <= 1'b0; r_mism <= '0; r_bad <= '0;
                    r_clocks <= '0; r_k <= '0; r_st <= T_ISSUE;
                    for (int i = 0; i < 6; i++) begin r_min[i] <= '1; r_max[i] <= '0; r_sum[i] <= '0; end
                    r_ph <= P_WR;
                end
                default: begin
                    unique case (r_st)
                        T_ISSUE: begin
                            r_wait <= '0;
                            r_beat <= 1'b0;
                            if (r_k == (KW+1)'(N)) begin    // the phase's N are done
                                r_k <= '0;
                                unique case (r_ph)
                                    P_WR:  r_ph <= P_RD1;
                                    P_RD1: r_ph <= P_RD2;
                                    default: begin
                                        r_ph   <= P_IDLE;
                                        o_done <= 1'b1;
                                        r_runs <= r_runs + 8'd1;
                                    end
                                endcase
                            end else if (r_ph == P_WR) begin
                                o_awaddr  <= {w_addr[31:3], 3'b000};
                                o_awvalid <= 1'b1;
                                o_wdata   <= f_pat(r_k);
                                o_wvalid  <= 1'b1;
                                r_aw_ok   <= 1'b0;
                                r_w_ok    <= 1'b0;
                                r_st      <= T_AW;
                            end else begin
                                o_araddr  <= {w_addr[31:4], 4'b0000};
                                o_arlen   <= (r_ph == P_RD2) ? 4'd1 : 4'd0;
                                o_arvalid <= 1'b1;
                                r_st      <= T_AR;
                            end
                        end
                        T_AW: begin
                            if (o_awvalid && i_awready) begin
                                o_awvalid <= 1'b0; r_aw_ok <= 1'b1; note(5, r_wait);
                            end
                            if (o_wvalid && i_wready) begin o_wvalid <= 1'b0; r_w_ok <= 1'b1; end
                            if ((r_aw_ok || (o_awvalid && i_awready)) &&
                                (r_w_ok  || (o_wvalid  && i_wready))) begin
                                r_cnt <= '0;
                                r_st  <= T_B;
                            end
                        end
                        T_B: if (i_bvalid) begin
                            note(3, r_cnt);
                            if (i_bresp != 2'b00) begin r_bad <= r_bad + 32'd1; o_err <= 1'b1; end
                            r_st <= T_ISSUE;
                            r_k  <= r_k + 1'b1;
                        end
                        T_AR: if (i_arready) begin
                            o_arvalid <= 1'b0;
                            note(4, r_wait);
                            r_cnt <= '0;
                            r_st  <= T_R;
                        end
                        T_R: if (i_rvalid) begin
                            if (!r_beat) begin
                                note((r_ph == P_RD2) ? 3'd1 : 3'd0, r_cnt);
                                if (i_rdata != f_pat(r_k)) begin
                                    r_mism <= r_mism + 32'd1; o_err <= 1'b1;
                                end
                            end else
                                note(2, r_cnt);
                            if (i_rresp != 2'b00) begin r_bad <= r_bad + 32'd1; o_err <= 1'b1; end
                            r_cnt  <= '0;
                            r_beat <= 1'b1;
                            if (i_rlast) begin
                                r_st <= T_ISSUE;
                                r_k  <= r_k + 1'b1;
                            end
                        end
                        default: r_st <= T_ISSUE;
                    endcase
                    // timeout: the port never answers
                    if (r_st != T_ISSUE && r_wait == 16'hFFFF) begin
                        o_err <= 1'b1; r_bad <= r_bad + 32'd1;
                        o_awvalid <= 1'b0; o_wvalid <= 1'b0; o_arvalid <= 1'b0;
                        r_ph <= P_IDLE; o_done <= 1'b1;
                    end
                end
            endcase
        end
    end

    always_comb begin
        if (i_sel < 3'd6)
            o_res = {r_min[i_sel], r_max[i_sel], r_sum[i_sel]};
        else if (i_sel == 3'd6)
            o_res = {16'(N), r_runs, 6'd0, o_err, o_done, r_clocks};
        else
            o_res = {r_mism, r_bad};
    end

    wire unused = &{1'b0, i_rid, i_bid, w_addr[3:0]};
endmodule
`default_nettype wire
