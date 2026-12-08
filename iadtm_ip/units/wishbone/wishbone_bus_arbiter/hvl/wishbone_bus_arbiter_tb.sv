//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        wishbone_bus_arbiter_tb.sv
//  Module:      wishbone_bus_arbiter_tb
//  Description:
//      Self-checking bench for `wishbone_bus_arbiter`.
//
//      wba_env: N random pipelined Wishbone masters (wba_master) share one pipelined
//      slave model (wba_slave: random stall, 0-3 clock latency with a combinational ack,
//      err / rty windows, word memory). wba_checker predicts the grant every clock from
//      the CYC_O inputs (the owner keeps the bus while its CYC_O is high; otherwise the
//      next requester after the last grant, or the lowest one for fixed priority) and
//      checks the request mux, the response routing, STALL to the masters that do not
//      own the bus, and a clock of CYC_I low between owners. Each master checks its own
//      responses and read data. Scenarios: each master alone, all masters saturating,
//      random rounds (gaps, wait states inside a cycle, LOCK, faults, stall, latency),
//      and a locked master with long wait states against saturating masters.
//
//      wba_rmw_env: three wishbone_generic_master instances (USE_LOCK, USE_TGA, USE_TGC)
//      increment one shared counter through the arbiter with read-modify-write
//      sequences. Under req_lock_i every increment lands; without it, updates are lost,
//      which shows that the held cycle is what makes the sequence atomic. TGA (AxPROT)
//      and TGC of every accepted request must name the master that owns the bus.
//
//      In both environments wba_b4_mon attaches the shared WishBone_if B4 protocol
//      checker to the slave port and to every master port.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

//---------------------------------------------------------------------------------------
// Address map shared by the models: ADR[19:16] = master, ADR[15:12] = 4'hE answers with
// err_i, 4'hF with rty_i, anything else with ack_i; ADR[5:2] = word.
//---------------------------------------------------------------------------------------
package wba_tb_pkg;
    function automatic int addr_kind(input logic [31:0] a);
        addr_kind = (a[15:12] == 4'hE) ? 1 : (a[15:12] == 4'hF) ? 2 : 0;
    endfunction
    function automatic int addr_idx(input logic [31:0] a);
        addr_idx = int'({a[19:16], a[5:2]});
    endfunction
    function automatic logic [31:0] init_word(input int idx);
        init_word = 32'hA000_0000 | 32'(idx);
    endfunction
endpackage : wba_tb_pkg

//---------------------------------------------------------------------------------------
// Pipelined Wishbone B4 slave. Responses come in order. err / rty end the cycle: the
// requests behind them are dropped, as they are when CYC_I falls.
//---------------------------------------------------------------------------------------
module wba_slave
    import wba_tb_pkg::*;
#(  parameter int A = 32,
    parameter int D = 32,
    parameter int B = 4
)  (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         cyc_i,
    input  wire         stb_i,
    input  wire         we_i,
    input  wire [A-1:0] addr_i,
    input  wire [D-1:0] dat_i,
    input  wire [B-1:0] sel_i,
    output wire [D-1:0] dat_o,
    output wire         ack_o,
    output wire         err_o,
    output wire         rty_o,
    output wire         stall_o,
    input  var integer  stall_pct,              // chance (%) of STALL_O in a clock
    input  var integer  lat_min,                // response latency, clocks; 0 answers in the
    input  var integer  lat_max                 // accept clock when nothing else is pending
);

    reg  [D-1:0] mem [0:255];
    reg          stall_r = 1'b0;
    int          lat_n   = 1;
    reg          ack_r   = 1'b0, err_r = 1'b0, rty_r = 1'b0;
    reg  [D-1:0] dat_r   = '0;
    reg          q_we   [0:63];
    reg  [A-1:0] q_addr [0:63];
    reg  [D-1:0] q_dat  [0:63];
    reg  [B-1:0] q_sel  [0:63];
    int          q_due  [0:63];
    int          q_h, q_t, q_n;
    int          q_cnt = 0;
    int          cyc_n = 0;
    int          n_acc = 0, n_comb = 0;

    initial for (int i = 0; i < 256; i++) mem[i] = init_word(i);

    assign stall_o = stb_i & stall_r;

    wire comb_ok = (lat_n == 0) && cyc_i && stb_i && !stall_o && (q_cnt == 0) &&
                   (addr_kind(addr_i) == 0) && !ack_r && !err_r && !rty_r;

    assign ack_o = ack_r | comb_ok;
    assign err_o = err_r;
    assign rty_o = rty_r;
    assign dat_o = comb_ok ? (we_i ? '0 : mem[addr_idx(addr_i)]) : dat_r;

    task automatic exec(input [A-1:0] a, input we, input [D-1:0] d, input [B-1:0] s);
        if (we)
            for (int b = 0; b < B; b++)
                if (s[b]) mem[addr_idx(a)][8*b +: 8] = d[8*b +: 8];
    endtask

    always @(posedge clk_i) begin : SLAVE
        if (rst_i) begin
            ack_r <= 1'b0;
            err_r <= 1'b0;
            rty_r <= 1'b0;
            q_h = 0;  q_t = 0;  q_n = 0;
        end else begin
            ack_r <= 1'b0;
            err_r <= 1'b0;
            rty_r <= 1'b0;
            if (!cyc_i || err_r || rty_r) begin
                q_h = 0;  q_t = 0;  q_n = 0;
            end else begin
                if (stb_i && !stall_o) begin
                    n_acc = n_acc + 1;
                    if (comb_ok) begin
                        exec(addr_i, we_i, dat_i, sel_i);
                        n_comb = n_comb + 1;
                    end else begin
                        q_we[q_t]   = we_i;
                        q_addr[q_t] = addr_i;
                        q_dat[q_t]  = dat_i;
                        q_sel[q_t]  = sel_i;
                        q_due[q_t]  = cyc_n + ((lat_n > 1) ? lat_n - 1 : 0);
                        q_t = (q_t + 1) % 64;
                        q_n = q_n + 1;
                    end
                end
                if (q_n > 0 && q_due[q_h] <= cyc_n) begin
                    case (addr_kind(q_addr[q_h]))
                        1: begin
                            err_r <= 1'b1;
                            q_h = 0;  q_t = 0;  q_n = 0;
                        end
                        2: begin
                            rty_r <= 1'b1;
                            q_h = 0;  q_t = 0;  q_n = 0;
                        end
                        default: begin
                            exec(q_addr[q_h], q_we[q_h], q_dat[q_h], q_sel[q_h]);
                            ack_r <= 1'b1;
                            dat_r <= q_we[q_h] ? '0 : mem[addr_idx(q_addr[q_h])];
                            q_h = (q_h + 1) % 64;
                            q_n = q_n - 1;
                        end
                    endcase
                end
            end
            q_cnt   <= q_n;
            stall_r <= ($urandom_range(0, 99) < stall_pct);
            lat_n   <= $urandom_range(lat_min, lat_max);
            cyc_n   = cyc_n + 1;
        end
    end : SLAVE

endmodule : wba_slave

//---------------------------------------------------------------------------------------
// Random pipelined Wishbone master. Each run is n_cyc bus cycles: an idle gap with CYC_O
// low (at least one clock), then 1..max_req requests in its own address window with
// 0..wgap_max wait states between them, then CYC_O drops once every request has been
// answered. LOCK_O is held for a whole cycle with probability lock_pct; a fault request
// (err / rty window) is only ever the last request of a cycle. Every response is checked
// against the request it answers, and read data against the master's own model.
//---------------------------------------------------------------------------------------
module wba_master
    import wba_tb_pkg::*;
#(  parameter int ID    = 0,
    parameter int A     = 32,
    parameter int D     = 32,
    parameter int B     = 4,
    parameter int TGA_W = 3,
    parameter int TGC_W = 3
)  (
    input  wire              clk_i,
    input  wire              rst_i,
    input  wire              go,
    input  var integer       n_cyc,
    input  var integer       max_req,
    input  var integer       gap_max,
    input  var integer       wgap_max,
    input  var integer       lock_pct,
    input  var integer       fault_pct,
    output reg               done,
    output integer           n_err,             // wrong, unexpected or extra responses (all runs)
    output integer           n_issued,          // requests accepted in the last run
    output integer           n_resp,            // responses received in the last run
    output integer           n_flt,             // err / rty responses in the last run
    output reg               cyc_o,
    output reg               stb_o,
    output reg               we_o,
    output reg               lock_o,
    output reg  [A-1:0]      addr_o,
    output reg  [D-1:0]      dat_o,
    output reg  [B-1:0]      sel_o,
    output reg  [TGA_W-1:0]  tga_o,
    output reg  [TGC_W-1:0]  tgc_o,
    input  wire [D-1:0]      dat_i,
    input  wire              ack_i,
    input  wire              err_i,
    input  wire              rty_i,
    input  wire              stall_i
);

    clocking cb @(posedge clk_i);
        default input #1step;
        input stall_i;
    endclocking

    //-----------------------------------------------------------------------------------
    // Response checker: requests are queued when accepted and answered in order
    //-----------------------------------------------------------------------------------
    reg          e_we [0:63];
    reg  [3:0]   e_w  [0:63];
    int          e_k  [0:63];
    reg  [D-1:0] e_d  [0:63];
    reg  [B-1:0] e_s  [0:63];
    int          e_h, e_t, e_n;
    reg  [D-1:0] mdl  [0:15];

    always @(posedge clk_i) begin : MON
        int k, nr;
        if (rst_i) begin
            e_h = 0;  e_t = 0;  e_n = 0;
        end else begin
            if (cyc_o && stb_o && !stall_i) begin
                e_we[e_t] = we_o;
                e_w[e_t]  = addr_o[5:2];
                e_k[e_t]  = addr_kind(addr_o);
                e_d[e_t]  = dat_o;
                e_s[e_t]  = sel_o;
                e_t = (e_t + 1) % 64;
                e_n = e_n + 1;
            end
            nr = int'(ack_i) + int'(err_i) + int'(rty_i);
            if (nr > 1) n_err = n_err + 1;
            if (nr != 0) begin
                if (!cyc_o || e_n == 0) begin
                    n_err = n_err + 1;
                end else begin
                    k = e_k[e_h];
                    if ((ack_i && k != 0) || (err_i && k != 1) || (rty_i && k != 2)) n_err = n_err + 1;
                    if (ack_i && k == 0) begin
                        if (e_we[e_h]) begin
                            for (int b = 0; b < B; b++)
                                if (e_s[e_h][b]) mdl[e_w[e_h]][8*b +: 8] = e_d[e_h][8*b +: 8];
                        end else if (dat_i !== mdl[e_w[e_h]]) begin
                            n_err = n_err + 1;
                        end
                    end
                    if (k != 0) n_flt = n_flt + 1;
                    e_h = (e_h + 1) % 64;
                    e_n = e_n - 1;
                    n_resp = n_resp + 1;
                end
            end
        end
    end : MON

    //-----------------------------------------------------------------------------------
    // Driver. Each signal gets at most one <= per time step (verilator#8346).
    //-----------------------------------------------------------------------------------
    initial begin : DRIVE
        int gap, k, kind, wg;
        reg we;
        reg [3:0] w;
        done   = 1'b1;
        n_err  = 0;  n_issued = 0;  n_resp = 0;  n_flt = 0;
        cyc_o  = 1'b0;  stb_o = 1'b0;  we_o = 1'b0;  lock_o = 1'b0;
        addr_o = '0;  dat_o = '0;  sel_o = '0;  tga_o = '0;  tgc_o = '0;
        for (int i = 0; i < 16; i++) mdl[i] = init_word(ID * 16 + i);
        forever begin
            @(posedge go);
            done     = 1'b0;
            n_issued = 0;  n_resp = 0;  n_flt = 0;
            for (int c = 0; c < n_cyc; c++) begin
                gap = $urandom_range(1, (gap_max < 1) ? 1 : gap_max);
                repeat (gap) @(cb);
                k = $urandom_range(1, (max_req < 1) ? 1 : max_req);
                cyc_o  <= 1'b1;
                lock_o <= ($urandom_range(0, 99) < lock_pct);
                tgc_o  <= TGC_W'(ID + c);
                for (int j = 0; j < k; j++) begin
                    we   = 1'($urandom_range(0, 1));
                    w    = 4'($urandom_range(0, 15));
                    kind = (j == k - 1 && $urandom_range(0, 99) < fault_pct) ? $urandom_range(1, 2) : 0;
                    stb_o  <= 1'b1;
                    we_o   <= we;
                    addr_o <= {12'h000, 4'(ID), (kind == 1) ? 4'hE : (kind == 2) ? 4'hF : 4'h0,
                               6'h00, w, 2'b00};
                    dat_o  <= $urandom();
                    sel_o  <= we ? B'($urandom_range(1, (1 << B) - 1)) : {B{1'b1}};
                    tga_o  <= TGA_W'(ID * 3 + j);
                    do @(cb); while (cb.stall_i);
                    n_issued = n_issued + 1;
                    wg = (wgap_max > 0) ? $urandom_range(0, wgap_max) : 0;
                    if (wg > 0 || j == k - 1) stb_o <= 1'b0;
                    if (wg > 0) repeat (wg) @(cb);
                end
                while (n_resp < n_issued) @(cb);
                cyc_o  <= 1'b0;
                lock_o <= 1'b0;
                @(cb);
            end
            done = 1'b1;
        end
    end : DRIVE

endmodule : wba_master

//---------------------------------------------------------------------------------------
// Arbiter checker: grant reference model, request mux, response routing, owner gaps
//---------------------------------------------------------------------------------------
module wba_checker
#(  parameter int N           = 4,
    parameter int A           = 32,
    parameter int D           = 32,
    parameter int B           = 4,
    parameter int TGA_W       = 3,
    parameter int TGC_W       = 3,
    parameter int ROUND_ROBIN = 1
)  (
    input  wire                 clk_i,
    input  wire                 rst_i,
    input  wire [N-1:0]         m_cyc_i,
    input  wire [N-1:0]         m_stb_i,
    input  wire [N-1:0]         m_we_i,
    input  wire [N-1:0]         m_lock_i,
    input  wire [N*A-1:0]       m_addr_i,
    input  wire [N*D-1:0]       m_dat_i,
    input  wire [N*B-1:0]       m_sel_i,
    input  wire [N*TGA_W-1:0]   m_tga_i,
    input  wire [N*TGC_W-1:0]   m_tgc_i,
    input  wire [D-1:0]         m_dat_o,
    input  wire [N-1:0]         m_ack_o,
    input  wire [N-1:0]         m_err_o,
    input  wire [N-1:0]         m_rty_o,
    input  wire [N-1:0]         m_stall_o,
    input  wire [N-1:0]         gnt_o,
    input  wire                 s_cyc_o,
    input  wire                 s_stb_o,
    input  wire                 s_we_o,
    input  wire                 s_lock_o,
    input  wire [A-1:0]         s_addr_o,
    input  wire [D-1:0]         s_dat_o,
    input  wire [B-1:0]         s_sel_o,
    input  wire [TGA_W-1:0]     s_tga_o,
    input  wire [TGC_W-1:0]     s_tgc_o,
    input  wire [D-1:0]         s_dat_i,
    input  wire                 s_ack_i,
    input  wire                 s_err_i,
    input  wire                 s_rty_i,
    input  wire                 s_stall_i
);

    int gnt_viol = 0;                           // grant differs from the reference model
    int mux_viol = 0;                           // slave request is not the owner's
    int rsp_viol = 0;                           // response or STALL routed wrongly
    int gap_viol = 0;                           // new owner without a clock of CYC_I low
    int n_arb = 0, n_contend = 0, n_lock_acc = 0, n_switch = 0;
    int grants   [0:N-1];
    int waits    [0:N-1];                       // arbitrations lost since the last grant
    int max_wait [0:N-1];

    reg [N-1:0] g_prev = '0, c_prev = '0, last_m = '0;
    reg         s_cyc_prev = 1'b0;
    bit         valid = 1'b0;

    initial for (int i = 0; i < N; i++) begin grants[i] = 0; waits[i] = 0; max_wait[i] = 0; end

    task automatic clear_stats();
        n_arb = 0;  n_contend = 0;  n_lock_acc = 0;  n_switch = 0;
        for (int i = 0; i < N; i++) begin grants[i] = 0; waits[i] = 0; max_wait[i] = 0; end
    endtask

    // The next requester after the last grant (round-robin) or from master 0 (fixed)
    function automatic [N-1:0] ref_pick(input [N-1:0] req, input [N-1:0] last);
        int li, start, c;
        ref_pick = '0;
        li = -1;
        for (int i = 0; i < N; i++) if (last[i]) li = i;
        start = (ROUND_ROBIN != 0 && li >= 0) ? (li + 1) % N : 0;
        for (int j = 0; j < N; j++) begin
            c = (start + j) % N;
            if (ref_pick == '0 && req[c]) ref_pick[c] = 1'b1;
        end
    endfunction

    always @(posedge clk_i) begin : CHECK
        reg [N-1:0]     exp_g;
        reg             e_cyc, e_stb, e_we, e_lock;
        reg [A-1:0]     e_addr;
        reg [D-1:0]     e_dat;
        reg [B-1:0]     e_sel;
        reg [TGA_W-1:0] e_tga;
        reg [TGC_W-1:0] e_tgc;
        if (rst_i) begin
            valid  = 1'b0;
            last_m = '0;
        end else begin
            // Grant decided at the previous edge
            if (valid) begin
                if ((g_prev & c_prev) != '0) begin
                    exp_g = g_prev;
                end else begin
                    exp_g = ref_pick(c_prev, last_m);
                    if (c_prev != '0) begin
                        last_m = exp_g;
                        n_arb  = n_arb + 1;
                        if (!$onehot(c_prev)) n_contend = n_contend + 1;
                        for (int i = 0; i < N; i++) begin
                            if (exp_g[i]) begin
                                grants[i] = grants[i] + 1;
                                waits[i]  = 0;
                            end else if (c_prev[i]) begin
                                waits[i] = waits[i] + 1;
                                if (waits[i] > max_wait[i]) max_wait[i] = waits[i];
                            end
                        end
                    end
                end
                if (gnt_o !== exp_g) gnt_viol = gnt_viol + 1;
                if (gnt_o != '0 && g_prev != '0 && gnt_o != g_prev) begin
                    n_switch = n_switch + 1;
                    if (s_cyc_prev) gap_viol = gap_viol + 1;
                end
            end
            if (!$onehot0(gnt_o)) gnt_viol = gnt_viol + 1;

            // Owner's request on the slave port
            e_addr = '0;  e_dat = '0;  e_sel = '0;  e_tga = '0;  e_tgc = '0;
            for (int i = 0; i < N; i++) begin
                if (gnt_o[i]) begin
                    e_addr = m_addr_i[i*A +: A];
                    e_dat  = m_dat_i[i*D +: D];
                    e_sel  = m_sel_i[i*B +: B];
                    e_tga  = m_tga_i[i*TGA_W +: TGA_W];
                    e_tgc  = m_tgc_i[i*TGC_W +: TGC_W];
                end
            end
            e_cyc  = |(gnt_o & m_cyc_i);
            e_stb  = e_cyc & |(gnt_o & m_stb_i);
            e_we   = |(gnt_o & m_we_i);
            e_lock = e_cyc & |(gnt_o & m_lock_i);
            if ({s_cyc_o, s_stb_o, s_we_o, s_lock_o} !== {e_cyc, e_stb, e_we, e_lock} ||
                s_addr_o !== e_addr || s_dat_o !== e_dat || s_sel_o !== e_sel ||
                s_tga_o !== e_tga || s_tgc_o !== e_tgc)
                mux_viol = mux_viol + 1;

            // Responses to the owner only; STALL for everyone else
            if (m_ack_o !== (gnt_o & {N{s_ack_i}}) || m_err_o !== (gnt_o & {N{s_err_i}}) ||
                m_rty_o !== (gnt_o & {N{s_rty_i}}) || m_stall_o !== (~gnt_o | {N{s_stall_i}}) ||
                m_dat_o !== s_dat_i)
                rsp_viol = rsp_viol + 1;

            if (s_cyc_o && s_stb_o && s_lock_o && !s_stall_i) n_lock_acc = n_lock_acc + 1;
            valid = 1'b1;
        end
        g_prev     = gnt_o;
        c_prev     = m_cyc_i;
        s_cyc_prev = s_cyc_o;
    end : CHECK

endmodule : wba_checker

//---------------------------------------------------------------------------------------
// The shared WishBone_if B4 protocol checker on one port, with a port per bus signal
//---------------------------------------------------------------------------------------
module wba_b4_mon
#(  parameter int A     = 32,
    parameter int D     = 32,
    parameter int B     = 4,
    parameter int TGA_W = 3,
    parameter int TGC_W = 3
)  (
    input  wire             clk_i,
    input  wire             rst_i,
    input  wire             cyc,
    input  wire             stb,
    input  wire             we,
    input  wire             lock,
    input  wire [A-1:0]     addr,
    input  wire [D-1:0]     wdat,
    input  wire [B-1:0]     sel,
    input  wire [TGA_W-1:0] tga,
    input  wire [TGC_W-1:0] tgc,
    input  wire [D-1:0]     rdat,
    input  wire             ack,
    input  wire             err,
    input  wire             rty,
    input  wire             stall,
    output wire [31:0]      n_viol,             // protocol violations
    output wire [31:0]      n_req               // requests the slave took
);

    WishBone_if #(.D(D), .A(A), .B(B), .TGA_W(TGA_W), .TGC_W(TGC_W))
        u_wb (.clk_i(clk_i), .rst_i(rst_i));

    assign u_wb.addr_o  = addr;
    assign u_wb.dat_o   = wdat;
    assign u_wb.dat_i   = rdat;
    assign u_wb.we_o    = we;
    assign u_wb.sel_o   = sel;
    assign u_wb.stb_o   = stb;
    assign u_wb.cyc_o   = cyc;
    assign u_wb.lock_o  = lock;
    assign u_wb.tga_o   = tga;
    assign u_wb.tgc_o   = tgc;
    assign u_wb.tgd_o   = 1'b0;
    assign u_wb.tgd_i   = 1'b0;
    assign u_wb.ack_i   = ack;
    assign u_wb.err_i   = err;
    assign u_wb.rty_i   = rty;
    assign u_wb.stall_i = stall;
    assign n_viol       = u_wb.n_viol;
    assign n_req        = u_wb.n_req;

endmodule : wba_b4_mon

//---------------------------------------------------------------------------------------
// N random masters through the arbiter to one slave
//---------------------------------------------------------------------------------------
module wba_env
#(  parameter int ID          = 0,
    parameter int N           = 4,
    parameter int ROUND_ROBIN = 1
)  (
    input  wire    clk_i,
    input  wire    go,
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    localparam int A = 32, D = 32, B = 4, TGA_W = 3, TGC_W = 3;

    reg                  rst_i = 1'b1;
    wire [N-1:0]         m_cyc, m_stb, m_we, m_lock, m_ack, m_err, m_rty, m_stall, gnt;
    wire [N*A-1:0]       m_addr;
    wire [N*D-1:0]       m_dat;
    wire [N*B-1:0]       m_sel;
    wire [N*TGA_W-1:0]   m_tga;
    wire [N*TGC_W-1:0]   m_tgc;
    wire [D-1:0]         m_rdat;
    wire                 s_cyc, s_stb, s_we, s_lock, s_ack, s_err, s_rty, s_stall;
    wire [A-1:0]         s_addr;
    wire [D-1:0]         s_dat, s_rdat;
    wire [B-1:0]         s_sel;
    wire [TGA_W-1:0]     s_tga;
    wire [TGC_W-1:0]     s_tgc;

    // Master controls and status
    reg                  m_go     [0:N-1];
    integer              c_ncyc   [0:N-1];
    integer              c_maxreq [0:N-1];
    integer              c_gap    [0:N-1];
    integer              c_wgap   [0:N-1];
    integer              c_lock   [0:N-1];
    integer              c_fault  [0:N-1];
    wire                 m_done   [0:N-1];
    integer              m_nerr   [0:N-1];
    integer              m_niss   [0:N-1];
    integer              m_nrsp   [0:N-1];
    integer              m_nflt   [0:N-1];
    integer              s_stall_pct = 0, s_lat_min = 1, s_lat_max = 1;

    wishbone_bus_arbiter #(.N(N), .A(A), .D(D), .B(B), .TGA_W(TGA_W), .TGC_W(TGC_W),
                           .ROUND_ROBIN(ROUND_ROBIN))
    u_dut (
        .clk_i(clk_i), .rst_i(rst_i),
        .m_cyc_i(m_cyc), .m_stb_i(m_stb), .m_we_i(m_we), .m_lock_i(m_lock),
        .m_addr_i(m_addr), .m_dat_i(m_dat), .m_sel_i(m_sel), .m_tga_i(m_tga), .m_tgc_i(m_tgc),
        .m_dat_o(m_rdat), .m_ack_o(m_ack), .m_err_o(m_err), .m_rty_o(m_rty),
        .m_stall_o(m_stall), .gnt_o(gnt),
        .s_cyc_o(s_cyc), .s_stb_o(s_stb), .s_we_o(s_we), .s_lock_o(s_lock),
        .s_addr_o(s_addr), .s_dat_o(s_dat), .s_sel_o(s_sel), .s_tga_o(s_tga), .s_tgc_o(s_tgc),
        .s_dat_i(s_rdat), .s_ack_i(s_ack), .s_err_i(s_err), .s_rty_i(s_rty), .s_stall_i(s_stall)
    );

    wba_slave #(.A(A), .D(D), .B(B)) u_slv (
        .clk_i(clk_i), .rst_i(rst_i),
        .cyc_i(s_cyc), .stb_i(s_stb), .we_i(s_we), .addr_i(s_addr), .dat_i(s_dat), .sel_i(s_sel),
        .dat_o(s_rdat), .ack_o(s_ack), .err_o(s_err), .rty_o(s_rty), .stall_o(s_stall),
        .stall_pct(s_stall_pct), .lat_min(s_lat_min), .lat_max(s_lat_max)
    );

    wba_checker #(.N(N), .A(A), .D(D), .B(B), .TGA_W(TGA_W), .TGC_W(TGC_W),
                  .ROUND_ROBIN(ROUND_ROBIN))
    u_chk (
        .clk_i(clk_i), .rst_i(rst_i),
        .m_cyc_i(m_cyc), .m_stb_i(m_stb), .m_we_i(m_we), .m_lock_i(m_lock),
        .m_addr_i(m_addr), .m_dat_i(m_dat), .m_sel_i(m_sel), .m_tga_i(m_tga), .m_tgc_i(m_tgc),
        .m_dat_o(m_rdat), .m_ack_o(m_ack), .m_err_o(m_err), .m_rty_o(m_rty),
        .m_stall_o(m_stall), .gnt_o(gnt),
        .s_cyc_o(s_cyc), .s_stb_o(s_stb), .s_we_o(s_we), .s_lock_o(s_lock),
        .s_addr_o(s_addr), .s_dat_o(s_dat), .s_sel_o(s_sel), .s_tga_o(s_tga), .s_tgc_o(s_tgc),
        .s_dat_i(s_rdat), .s_ack_i(s_ack), .s_err_i(s_err), .s_rty_i(s_rty), .s_stall_i(s_stall)
    );

    // B4 protocol checkers on the slave port and on every master port
    wire [31:0] s_b4_viol, s_b4_req;
    wire [31:0] m_b4_viol [0:N-1];
    wire [31:0] m_b4_req  [0:N-1];

    wba_b4_mon #(.A(A), .D(D), .B(B), .TGA_W(TGA_W), .TGC_W(TGC_W)) u_b4_s (
        .clk_i(clk_i), .rst_i(rst_i),
        .cyc(s_cyc), .stb(s_stb), .we(s_we), .lock(s_lock), .addr(s_addr), .wdat(s_dat),
        .sel(s_sel), .tga(s_tga), .tgc(s_tgc), .rdat(s_rdat), .ack(s_ack), .err(s_err),
        .rty(s_rty), .stall(s_stall), .n_viol(s_b4_viol), .n_req(s_b4_req)
    );

    for (genvar i = 0; i < N; i++) begin : g_m
        wba_master #(.ID(i), .A(A), .D(D), .B(B), .TGA_W(TGA_W), .TGC_W(TGC_W)) u_m (
            .clk_i(clk_i), .rst_i(rst_i), .go(m_go[i]),
            .n_cyc(c_ncyc[i]), .max_req(c_maxreq[i]), .gap_max(c_gap[i]), .wgap_max(c_wgap[i]),
            .lock_pct(c_lock[i]), .fault_pct(c_fault[i]),
            .done(m_done[i]), .n_err(m_nerr[i]), .n_issued(m_niss[i]), .n_resp(m_nrsp[i]),
            .n_flt(m_nflt[i]),
            .cyc_o(m_cyc[i]), .stb_o(m_stb[i]), .we_o(m_we[i]), .lock_o(m_lock[i]),
            .addr_o(m_addr[i*A +: A]), .dat_o(m_dat[i*D +: D]), .sel_o(m_sel[i*B +: B]),
            .tga_o(m_tga[i*TGA_W +: TGA_W]), .tgc_o(m_tgc[i*TGC_W +: TGC_W]),
            .dat_i(m_rdat), .ack_i(m_ack[i]), .err_i(m_err[i]), .rty_i(m_rty[i]),
            .stall_i(m_stall[i])
        );

        wba_b4_mon #(.A(A), .D(D), .B(B), .TGA_W(TGA_W), .TGC_W(TGC_W)) u_b4 (
            .clk_i(clk_i), .rst_i(rst_i),
            .cyc(m_cyc[i]), .stb(m_stb[i]), .we(m_we[i]), .lock(m_lock[i]),
            .addr(m_addr[i*A +: A]), .wdat(m_dat[i*D +: D]), .sel(m_sel[i*B +: B]),
            .tga(m_tga[i*TGA_W +: TGA_W]), .tgc(m_tgc[i*TGC_W +: TGC_W]),
            .rdat(m_rdat), .ack(m_ack[i]), .err(m_err[i]), .rty(m_rty[i]),
            .stall(m_stall[i]), .n_viol(m_b4_viol[i]), .n_req(m_b4_req[i])
        );
    end

    //-----------------------------------------------------------------------------------
    // Scoreboard
    //-----------------------------------------------------------------------------------
    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] env%0d %s @%t", ID, lbl, $realtime);
        end
    endtask

    task automatic set_all(input int ncyc, input int maxreq, input int gap, input int wgap,
                           input int lock, input int fault);
        for (int i = 0; i < N; i++) begin
            c_ncyc[i] = ncyc;  c_maxreq[i] = maxreq;  c_gap[i]   = gap;
            c_wgap[i] = wgap;  c_lock[i]   = lock;    c_fault[i] = fault;
        end
    endtask

    int last_nflt;                              // err / rty responses in the last run

    // Start every master, wait for all of them, then score the run
    task automatic run(input string tag);
        int bad, nflt;
        int ncyc_tot;
        u_chk.clear_stats();
        for (int i = 0; i < N; i++) m_go[i] = 1'b1;
        @(posedge clk_i);
        for (int i = 0; i < N; i++) m_go[i] = 1'b0;
        for (int i = 0; i < N; i++) wait (m_done[i]);
        repeat (3) @(posedge clk_i);
        bad = 0;  nflt = 0;  ncyc_tot = 0;
        for (int i = 0; i < N; i++) begin
            if (m_nrsp[i] != m_niss[i]) bad = bad + 1;
            nflt     = nflt + m_nflt[i];
            ncyc_tot = ncyc_tot + c_ncyc[i];
        end
        check({tag, ": every request answered"},             bad == 0);
        check({tag, ": one grant per bus cycle"},            u_chk.n_arb == ncyc_tot);
        last_nflt = nflt;
    endtask

    //-----------------------------------------------------------------------------------
    // Scenarios
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int sum, s3_flt, b4_viol, b4_idle;
        done       = 1'b0;
        pass_count = 0;
        fail_count = 0;
        for (int i = 0; i < N; i++) m_go[i] = 1'b0;
        set_all(0, 1, 1, 0, 0, 0);
        wait (go);
        repeat (4) @(posedge clk_i);
        rst_i <= 1'b0;
        repeat (2) @(posedge clk_i);

        // S1: each master alone (grant one clock after CYC_O, no contention)
        for (int m = 0; m < N; m++) begin
            set_all(0, 3, 2, 1, 0, 0);
            c_ncyc[m] = 3;
            run($sformatf("S1 master %0d alone", m));
            check($sformatf("S1 master %0d: no contention", m), u_chk.n_contend == 0);
            check($sformatf("S1 master %0d: all grants its own", m), u_chk.grants[m] == 3);
        end

        // S2: every master asks again one clock after it lets go (saturated bus)
        set_all(12, 3, 1, 0, 0, 0);
        run("S2 saturated");
        if (N > 1) begin
            check("S2 arbitrations with contention", u_chk.n_contend > 0);
            if (ROUND_ROBIN != 0) begin
                sum = 0;
                for (int i = 0; i < N; i++) sum = (u_chk.max_wait[i] > sum) ? u_chk.max_wait[i] : sum;
                check("S2 round-robin: no master waits more than N-1 grants", sum <= N - 1);
            end else begin
                check("S2 fixed priority: master 0 never waits", u_chk.max_wait[0] == 0);
                check("S2 fixed priority: the last master waits", u_chk.max_wait[N-1] > 0);
            end
        end

        // S3: random rounds: gaps, wait states, LOCK, faults, stall, latency 0-3
        s3_flt = 0;
        for (int rnd = 0; rnd < 4; rnd++) begin
            for (int i = 0; i < N; i++) begin
                c_ncyc[i]   = $urandom_range(4, 12);
                c_maxreq[i] = $urandom_range(1, 5);
                c_gap[i]    = $urandom_range(1, 6);
                c_wgap[i]   = $urandom_range(0, 2);
                c_lock[i]   = $urandom_range(0, 50);
                c_fault[i]  = $urandom_range(10, 40);
            end
            s_stall_pct = $urandom_range(0, 40);
            s_lat_min   = 0;
            s_lat_max   = $urandom_range(1, 3);
            run($sformatf("S3 random round %0d", rnd));
            s3_flt = s3_flt + last_nflt;
        end
        check("S3 err / rty responses routed to their masters", s3_flt > 0);
        check("S3 combinational acks exercised", u_slv.n_comb > 0);

        // S4: master 0 holds a locked cycle with long wait states while the rest saturate
        set_all(8, 3, 1, 0, 0, 0);
        c_ncyc[0] = 4;  c_maxreq[0] = 4;  c_wgap[0] = 3;  c_lock[0] = 100;  c_gap[0] = 2;
        s_stall_pct = 20;  s_lat_min = 1;  s_lat_max = 2;
        run("S4 locked cycle with wait states");
        check("S4 locked requests reached the slave", u_chk.n_lock_acc > 0);

        sum = 0;
        for (int i = 0; i < N; i++) sum = sum + m_nerr[i];
        check("every response matched its request and read data its model", sum == 0);
        check("grant matches the reference model every clock", u_chk.gnt_viol == 0);
        check("slave request is the owner's every clock",      u_chk.mux_viol == 0);
        check("responses to the owner only, STALL to the rest", u_chk.rsp_viol == 0);
        check("CYC_I low for a clock between owners",          u_chk.gap_viol == 0);
        b4_viol = 0;  b4_idle = 0;
        for (int i = 0; i < N; i++) begin
            b4_viol = b4_viol + m_b4_viol[i];
            if (m_b4_req[i] == 0) b4_idle = b4_idle + 1;
        end
        check("B4 protocol checker: slave port saw requests, no violations",
              s_b4_req > 0 && s_b4_viol == 0);
        check("B4 protocol checker: every master port saw requests, no violations",
              b4_idle == 0 && b4_viol == 0);
        $display("[env%0d] N=%0d ROUND_ROBIN=%0d: %0d passed, %0d failed",
                 ID, N, ROUND_ROBIN, pass_count, fail_count);
        done = 1'b1;
    end : RUN

endmodule : wba_env

//---------------------------------------------------------------------------------------
// AXI-Lite requester around a wishbone_generic_master: K read-modify-write increments of
// the shared counter at address 0, under req_lock_i when LOCKED. AxPROT and req_tgc_i
// carry the requester's number, so TGA_O and TGC_O identify it at the slave.
//---------------------------------------------------------------------------------------
module wba_requester
#(  parameter int ID     = 0,
    parameter int LOCKED = 1,
    parameter int K      = 8
)  (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         go,
    output reg          done,
    output integer      n_bad,                  // non-OKAY AXI responses or timeouts
    output wire         cyc_o,
    output wire         stb_o,
    output wire         we_o,
    output wire         lock_o,
    output wire [31:0]  addr_o,
    output wire [31:0]  dat_o,
    output wire [3:0]   sel_o,
    output wire [2:0]   tga_o,
    output wire [2:0]   tgc_o,
    input  wire [31:0]  dat_i,
    input  wire         ack_i,
    input  wire         err_i,
    input  wire         rty_i,
    input  wire         stall_i
);

    localparam logic [31:0] CNT = 32'h0000_0000;

    reg          s_axi_awvalid = 1'b0;  wire s_axi_awready;
    reg  [31:0]  s_axi_awaddr  = '0;
    reg          s_axi_wvalid  = 1'b0;  wire s_axi_wready;
    reg  [31:0]  s_axi_wdata   = '0;    reg [3:0] s_axi_wstrb = '0;
    wire         s_axi_bvalid;          reg s_axi_bready = 1'b0;
    wire [1:0]   s_axi_bresp;
    reg          s_axi_arvalid = 1'b0;  wire s_axi_arready;
    reg  [31:0]  s_axi_araddr  = '0;
    wire         s_axi_rvalid;          reg s_axi_rready = 1'b0;
    wire [31:0]  s_axi_rdata;           wire [1:0] s_axi_rresp;
    reg          req_lock_i    = 1'b0;

    wishbone_generic_master
    #(.D(32), .A(32), .REQ_DEPTH(2), .MAX_OUTSTANDING(2), .MAX_RETRIES(0),
      .USE_LOCK(1), .USE_TGA(1), .USE_TGC(1))
    u_wgm (
        .clk_i(clk_i), .rst_i(rst_i),
        .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_awaddr (s_axi_awaddr),  .s_axi_awprot (3'(ID)),
        .s_axi_wvalid (s_axi_wvalid),  .s_axi_wready (s_axi_wready),
        .s_axi_wdata  (s_axi_wdata),   .s_axi_wstrb  (s_axi_wstrb),
        .s_axi_bvalid (s_axi_bvalid),  .s_axi_bready (s_axi_bready),
        .s_axi_bresp  (s_axi_bresp),
        .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_araddr (s_axi_araddr),  .s_axi_arprot (3'(ID)),
        .s_axi_rvalid (s_axi_rvalid),  .s_axi_rready (s_axi_rready),
        .s_axi_rdata  (s_axi_rdata),   .s_axi_rresp  (s_axi_rresp),
        .req_lock_i   (req_lock_i),    .req_tgc_i    (3'(ID)),
        .addr_o(addr_o), .dat_o(dat_o), .dat_i(dat_i),
        .we_o(we_o),     .sel_o(sel_o),
        .stb_o(stb_o),   .cyc_o(cyc_o),
        .lock_o(lock_o), .tga_o(tga_o), .tgc_o(tgc_o),
        .ack_i(ack_i),   .err_i(err_i), .rty_i(rty_i),
        .stall_i(stall_i)
    );

    clocking cb @(posedge clk_i);
        default input #1step;
        input s_axi_awready, s_axi_wready, s_axi_bvalid, s_axi_bresp,
              s_axi_arready, s_axi_rvalid, s_axi_rdata, s_axi_rresp;
    endclocking

    task automatic axi_write(input [31:0] addr, input [31:0] data, output [1:0] bresp);
        int g;
        reg aw_d, w_d;
        s_axi_awaddr <= addr;  s_axi_awvalid <= 1'b1;
        s_axi_wdata  <= data;  s_axi_wstrb   <= 4'hF;  s_axi_wvalid <= 1'b1;
        s_axi_bready <= 1'b1;
        aw_d = 1'b0;  w_d = 1'b0;  g = 0;
        while (!(aw_d && w_d) && g < 20000) begin
            @(cb);
            g = g + 1;
            if (!aw_d && cb.s_axi_awready) begin aw_d = 1'b1; s_axi_awvalid <= 1'b0; end
            if (!w_d  && cb.s_axi_wready)  begin w_d  = 1'b1; s_axi_wvalid  <= 1'b0; end
        end
        g = 0;
        do begin
            @(cb);
            g = g + 1;
        end while (!cb.s_axi_bvalid && g < 20000);
        bresp = (g < 20000) ? cb.s_axi_bresp : 2'b11;
        s_axi_bready <= 1'b0;
    endtask

    task automatic axi_read(input [31:0] addr, output [31:0] data, output [1:0] rresp);
        int g;
        s_axi_araddr <= addr;  s_axi_arvalid <= 1'b1;  s_axi_rready <= 1'b1;
        g = 0;
        do begin
            @(cb);
            g = g + 1;
        end while (!cb.s_axi_arready && g < 20000);
        s_axi_arvalid <= 1'b0;
        g = 0;
        do begin
            @(cb);
            g = g + 1;
        end while (!cb.s_axi_rvalid && g < 20000);
        data  = cb.s_axi_rdata;
        rresp = (g < 20000) ? cb.s_axi_rresp : 2'b11;
        s_axi_rready <= 1'b0;
    endtask

    initial begin : PROGRAM
        reg [31:0] v;
        reg [1:0]  r;
        done  = 1'b0;
        n_bad = 0;
        wait (go);
        @(cb);
        for (int k = 0; k < K; k++) begin
            if (LOCKED != 0) req_lock_i <= 1'b1;
            axi_read(CNT, v, r);
            if (r != 2'b00) n_bad = n_bad + 1;
            repeat (1 + ID) @(cb);                // time to "modify"
            axi_write(CNT, v + 1, r);
            if (r != 2'b00) n_bad = n_bad + 1;
            if (LOCKED != 0) req_lock_i <= 1'b0;
            repeat (1 + (k % 3)) @(cb);
        end
        done = 1'b1;
    end : PROGRAM

endmodule : wba_requester

//---------------------------------------------------------------------------------------
// Three generic masters incrementing one counter through the arbiter
//---------------------------------------------------------------------------------------
module wba_rmw_env
#(  parameter int ID     = 0,
    parameter int LOCKED = 1
)  (
    input  wire    clk_i,
    input  wire    go,
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    localparam int NR = 3, K = 10;
    localparam int A = 32, D = 32, B = 4;

    reg                  rst_i = 1'b1;
    reg                  r_go  = 1'b0;
    wire [NR-1:0]        m_cyc, m_stb, m_we, m_lock, m_ack, m_err, m_rty, m_stall, gnt;
    wire [NR*A-1:0]      m_addr;
    wire [NR*D-1:0]      m_dat;
    wire [NR*B-1:0]      m_sel;
    wire [NR*3-1:0]      m_tga, m_tgc;
    wire [D-1:0]         m_rdat;
    wire                 s_cyc, s_stb, s_we, s_lock, s_ack, s_err, s_rty, s_stall;
    wire [A-1:0]         s_addr;
    wire [D-1:0]         s_dat, s_rdat;
    wire [B-1:0]         s_sel;
    wire [2:0]           s_tga, s_tgc;
    wire                 r_done [0:NR-1];
    integer              r_bad  [0:NR-1];
    integer              stall_pct = 20, lat_min = 1, lat_max = 2;

    wishbone_bus_arbiter #(.N(NR), .A(A), .D(D), .B(B), .ROUND_ROBIN(1)) u_dut (
        .clk_i(clk_i), .rst_i(rst_i),
        .m_cyc_i(m_cyc), .m_stb_i(m_stb), .m_we_i(m_we), .m_lock_i(m_lock),
        .m_addr_i(m_addr), .m_dat_i(m_dat), .m_sel_i(m_sel), .m_tga_i(m_tga), .m_tgc_i(m_tgc),
        .m_dat_o(m_rdat), .m_ack_o(m_ack), .m_err_o(m_err), .m_rty_o(m_rty),
        .m_stall_o(m_stall), .gnt_o(gnt),
        .s_cyc_o(s_cyc), .s_stb_o(s_stb), .s_we_o(s_we), .s_lock_o(s_lock),
        .s_addr_o(s_addr), .s_dat_o(s_dat), .s_sel_o(s_sel), .s_tga_o(s_tga), .s_tgc_o(s_tgc),
        .s_dat_i(s_rdat), .s_ack_i(s_ack), .s_err_i(s_err), .s_rty_i(s_rty), .s_stall_i(s_stall)
    );

    wba_slave #(.A(A), .D(D), .B(B)) u_slv (
        .clk_i(clk_i), .rst_i(rst_i),
        .cyc_i(s_cyc), .stb_i(s_stb), .we_i(s_we), .addr_i(s_addr), .dat_i(s_dat), .sel_i(s_sel),
        .dat_o(s_rdat), .ack_o(s_ack), .err_o(s_err), .rty_o(s_rty), .stall_o(s_stall),
        .stall_pct(stall_pct), .lat_min(lat_min), .lat_max(lat_max)
    );

    wba_checker #(.N(NR), .A(A), .D(D), .B(B), .ROUND_ROBIN(1)) u_chk (
        .clk_i(clk_i), .rst_i(rst_i),
        .m_cyc_i(m_cyc), .m_stb_i(m_stb), .m_we_i(m_we), .m_lock_i(m_lock),
        .m_addr_i(m_addr), .m_dat_i(m_dat), .m_sel_i(m_sel), .m_tga_i(m_tga), .m_tgc_i(m_tgc),
        .m_dat_o(m_rdat), .m_ack_o(m_ack), .m_err_o(m_err), .m_rty_o(m_rty),
        .m_stall_o(m_stall), .gnt_o(gnt),
        .s_cyc_o(s_cyc), .s_stb_o(s_stb), .s_we_o(s_we), .s_lock_o(s_lock),
        .s_addr_o(s_addr), .s_dat_o(s_dat), .s_sel_o(s_sel), .s_tga_o(s_tga), .s_tgc_o(s_tgc),
        .s_dat_i(s_rdat), .s_ack_i(s_ack), .s_err_i(s_err), .s_rty_i(s_rty), .s_stall_i(s_stall)
    );

    // B4 protocol checkers on the slave port and on every master port
    wire [31:0] s_b4_viol, s_b4_req;
    wire [31:0] m_b4_viol [0:NR-1];
    wire [31:0] m_b4_req  [0:NR-1];

    wba_b4_mon #(.A(A), .D(D), .B(B)) u_b4_s (
        .clk_i(clk_i), .rst_i(rst_i),
        .cyc(s_cyc), .stb(s_stb), .we(s_we), .lock(s_lock), .addr(s_addr), .wdat(s_dat),
        .sel(s_sel), .tga(s_tga), .tgc(s_tgc), .rdat(s_rdat), .ack(s_ack), .err(s_err),
        .rty(s_rty), .stall(s_stall), .n_viol(s_b4_viol), .n_req(s_b4_req)
    );

    for (genvar i = 0; i < NR; i++) begin : g_r
        wba_requester #(.ID(i), .LOCKED(LOCKED), .K(K)) u_r (
            .clk_i(clk_i), .rst_i(rst_i), .go(r_go), .done(r_done[i]), .n_bad(r_bad[i]),
            .cyc_o(m_cyc[i]), .stb_o(m_stb[i]), .we_o(m_we[i]), .lock_o(m_lock[i]),
            .addr_o(m_addr[i*A +: A]), .dat_o(m_dat[i*D +: D]), .sel_o(m_sel[i*B +: B]),
            .tga_o(m_tga[i*3 +: 3]), .tgc_o(m_tgc[i*3 +: 3]),
            .dat_i(m_rdat), .ack_i(m_ack[i]), .err_i(m_err[i]), .rty_i(m_rty[i]),
            .stall_i(m_stall[i])
        );

        wba_b4_mon #(.A(A), .D(D), .B(B)) u_b4 (
            .clk_i(clk_i), .rst_i(rst_i),
            .cyc(m_cyc[i]), .stb(m_stb[i]), .we(m_we[i]), .lock(m_lock[i]),
            .addr(m_addr[i*A +: A]), .wdat(m_dat[i*D +: D]), .sel(m_sel[i*B +: B]),
            .tga(m_tga[i*3 +: 3]), .tgc(m_tgc[i*3 +: 3]),
            .rdat(m_rdat), .ack(m_ack[i]), .err(m_err[i]), .rty(m_rty[i]),
            .stall(m_stall[i]), .n_viol(m_b4_viol[i]), .n_req(m_b4_req[i])
        );
    end

    // Every accepted request carries its owner's number in TGA and TGC, and LOCK when locked
    int tag_viol = 0, lock_viol = 0, n_acc = 0;

    always @(posedge clk_i) begin : TAGS
        int owner;
        if (!rst_i && s_cyc && s_stb && !s_stall) begin
            owner = -1;
            for (int i = 0; i < NR; i++) if (gnt[i]) owner = i;
            n_acc = n_acc + 1;
            if (s_tga !== 3'(owner) || s_tgc !== 3'(owner)) tag_viol  = tag_viol + 1;
            if (s_lock !== 1'(LOCKED))                      lock_viol = lock_viol + 1;
        end
    end : TAGS

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] env%0d %s @%t", ID, lbl, $realtime);
        end
    endtask

    initial begin : RUN
        int bad, b4_viol, b4_idle;
        done       = 1'b0;
        pass_count = 0;
        fail_count = 0;
        wait (go);
        repeat (4) @(posedge clk_i);
        rst_i <= 1'b0;
        u_slv.mem[0] = 32'h0;
        repeat (2) @(posedge clk_i);
        r_go = 1'b1;
        for (int i = 0; i < NR; i++) wait (r_done[i]);
        repeat (5) @(posedge clk_i);
        bad = 0;
        for (int i = 0; i < NR; i++) bad = bad + r_bad[i];
        check("every AXI response OKAY", bad == 0);
        if (LOCKED != 0)
            check($sformatf("locked: every increment lands (%0d of %0d)", u_slv.mem[0], NR * K),
                  u_slv.mem[0] == NR * K);
        else
            check($sformatf("unlocked: updates are lost (%0d of %0d)", u_slv.mem[0], NR * K),
                  u_slv.mem[0] < NR * K);
        check("TGA and TGC name the owner on every request", tag_viol == 0 && n_acc == 2 * NR * K);
        check("LOCK on every request exactly when locked",   lock_viol == 0);
        check("bus changed hands",                           u_chk.n_switch > 0);
        check("grant matches the reference model every clock", u_chk.gnt_viol == 0);
        check("slave request is the owner's every clock",      u_chk.mux_viol == 0);
        check("responses to the owner only, STALL to the rest", u_chk.rsp_viol == 0);
        check("CYC_I low for a clock between owners",          u_chk.gap_viol == 0);
        b4_viol = 0;  b4_idle = 0;
        for (int i = 0; i < NR; i++) begin
            b4_viol = b4_viol + m_b4_viol[i];
            if (m_b4_req[i] == 0) b4_idle = b4_idle + 1;
        end
        check("B4 protocol checker: slave port saw requests, no violations",
              s_b4_req > 0 && s_b4_viol == 0);
        check("B4 protocol checker: every master port saw requests, no violations",
              b4_idle == 0 && b4_viol == 0);
        $display("[env%0d] read-modify-write, %0d generic masters, LOCKED=%0d: counter %0d, %0d passed, %0d failed",
                 ID, NR, LOCKED, u_slv.mem[0], pass_count, fail_count);
        done = 1'b1;
    end : RUN

endmodule : wba_rmw_env

//---------------------------------------------------------------------------------------
// Top level: run each environment in turn
//---------------------------------------------------------------------------------------
module wishbone_bus_arbiter_tb;

    bit clk_i = 1'b0;
    initial forever #5ns clk_i = ~clk_i;

    reg  go0 = 0, go1 = 0, go2 = 0, go3 = 0, go4 = 0, go5 = 0;
    wire dn0, dn1, dn2, dn3, dn4, dn5;
    integer p0, p1, p2, p3, p4, p5;
    integer f0, f1, f2, f3, f4, f5;

    wba_env     #(.ID(0), .N(4), .ROUND_ROBIN(1))
        e0 (.clk_i(clk_i), .go(go0), .done(dn0), .pass_count(p0), .fail_count(f0));
    wba_env     #(.ID(1), .N(4), .ROUND_ROBIN(0))
        e1 (.clk_i(clk_i), .go(go1), .done(dn1), .pass_count(p1), .fail_count(f1));
    wba_env     #(.ID(2), .N(3), .ROUND_ROBIN(1))
        e2 (.clk_i(clk_i), .go(go2), .done(dn2), .pass_count(p2), .fail_count(f2));
    wba_env     #(.ID(3), .N(1), .ROUND_ROBIN(1))
        e3 (.clk_i(clk_i), .go(go3), .done(dn3), .pass_count(p3), .fail_count(f3));
    wba_rmw_env #(.ID(4), .LOCKED(1))
        e4 (.clk_i(clk_i), .go(go4), .done(dn4), .pass_count(p4), .fail_count(f4));
    wba_rmw_env #(.ID(5), .LOCKED(0))
        e5 (.clk_i(clk_i), .go(go5), .done(dn5), .pass_count(p5), .fail_count(f5));

    initial begin : TIMEOUT
        #20ms;
        $display("[TIMEOUT] @%t", $realtime);
        $display("[wishbone_bus_arbiter_tb] SIMULATION FAIL");
        $finish;
    end : TIMEOUT

    initial begin : MAIN
        integer pass_total, fail_total;
        $timeformat(-9, 3, " ns", 12);
        go0 = 1;  wait (dn0);
        go1 = 1;  wait (dn1);
        go2 = 1;  wait (dn2);
        go3 = 1;  wait (dn3);
        go4 = 1;  wait (dn4);
        go5 = 1;  wait (dn5);
        pass_total = p0 + p1 + p2 + p3 + p4 + p5;
        fail_total = f0 + f1 + f2 + f3 + f4 + f5;
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_total, fail_total);
        if (fail_total == 0) $display("[wishbone_bus_arbiter_tb] SIMULATION PASS");
        else                 $display("[wishbone_bus_arbiter_tb] SIMULATION FAIL");
        $finish;
    end : MAIN

endmodule : wishbone_bus_arbiter_tb
`default_nettype wire
