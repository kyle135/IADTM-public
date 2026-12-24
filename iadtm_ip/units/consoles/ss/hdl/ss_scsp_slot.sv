//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scsp_slot.sv
//  Module:      ss_scsp_slot
//  Description:
//      The SCSP's 32 slots and their direct mix (Gate 7 step 3, doc/SS_GATE7.md; Sega's
//      SCSP User's Manual 4.2.1-4.2.8). It computes what sw/tools/scsp_ref.py computes,
//      sample for sample; the rules are written out there and in doc/SS_HARDWARE.md.
//
//      Once a sample (i_smp) it outputs the sample it computed last time, applies the
//      slot register writes made since (H'000-H'3FF and MVOL, in order, KYONEX among
//      them), then works through the 32 slots one after another: each slot's six
//      register longwords from its own copy of the registers, the data at the read
//      position and the one after it from sound RAM (kept per slot, so a slot reads
//      sound RAM only when its position moves on), linear interpolation, the envelope,
//      TL and the direct mix (DISDL, DIPAN), then MVOL. The writes wait in a 64-entry
//      queue until the sample tick, so a write takes effect at the next sample whatever
//      the slot engine was doing: o_full holds the writer off when it is full.
//
//      The sound stack (H'600-H'67F) is written here and read through o_sous; CA (H'408)
//      is the read position of the slot MSLC names, in 4096-sample units.
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scsp_slot
(   input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire           i_smp,                // a sample tick (44.1 kHz)
    // register writes (the caller gives only those to H'000-H'403)
    input  wire           i_wr,
    input  wire  [8:0]    i_idx,                // longword index, H'000-H'100
    input  wire  [3:0]    i_be,
    input  wire  [31:0]   i_wdat,
    output logic          o_full,               // hold the write
    // sound RAM, reads only
    output logic          o_m_req,
    output logic [18:0]   o_m_adr,
    input  wire           i_m_ready,
    input  wire  [15:0]   i_m_rdat,
    // slot status and the sound stack
    input  wire  [4:0]    i_mslc,
    output logic [3:0]    o_ca,
    input  wire  [4:0]    i_sidx,               // a pair of stack words
    output logic [31:0]   o_sous,
    // output
    output logic          o_smp_ce,
    output logic [15:0]   o_l,
    output logic [15:0]   o_r,
    output logic [7:0]    o_ovr                 // ticks that found the engine busy
);
    localparam logic [2:0] OFF = 3'd0, ATK = 3'd1, DC1 = 3'd2, DC2 = 3'd3, REL = 3'd4;

    //-----------------------------------------------------------------------------------
    // The gain of an attenuation (steps of 6/64 dB): EXP[att & 63] >> (att >> 6)
    //-----------------------------------------------------------------------------------
    function automatic logic [16:0] gain(input logic [11:0] att);
        logic [16:0] e;
        case (att[5:0])
            6'd0:  e = 17'd65536; 6'd1:  e = 17'd64830; 6'd2:  e = 17'd64132; 6'd3:  e = 17'd63441;
            6'd4:  e = 17'd62757; 6'd5:  e = 17'd62081; 6'd6:  e = 17'd61413; 6'd7:  e = 17'd60751;
            6'd8:  e = 17'd60097; 6'd9:  e = 17'd59449; 6'd10: e = 17'd58809; 6'd11: e = 17'd58176;
            6'd12: e = 17'd57549; 6'd13: e = 17'd56929; 6'd14: e = 17'd56316; 6'd15: e = 17'd55709;
            6'd16: e = 17'd55109; 6'd17: e = 17'd54515; 6'd18: e = 17'd53928; 6'd19: e = 17'd53347;
            6'd20: e = 17'd52773; 6'd21: e = 17'd52204; 6'd22: e = 17'd51642; 6'd23: e = 17'd51085;
            6'd24: e = 17'd50535; 6'd25: e = 17'd49991; 6'd26: e = 17'd49452; 6'd27: e = 17'd48920;
            6'd28: e = 17'd48393; 6'd29: e = 17'd47871; 6'd30: e = 17'd47356; 6'd31: e = 17'd46846;
            6'd32: e = 17'd46341; 6'd33: e = 17'd45842; 6'd34: e = 17'd45348; 6'd35: e = 17'd44859;
            6'd36: e = 17'd44376; 6'd37: e = 17'd43898; 6'd38: e = 17'd43425; 6'd39: e = 17'd42958;
            6'd40: e = 17'd42495; 6'd41: e = 17'd42037; 6'd42: e = 17'd41584; 6'd43: e = 17'd41136;
            6'd44: e = 17'd40693; 6'd45: e = 17'd40255; 6'd46: e = 17'd39821; 6'd47: e = 17'd39392;
            6'd48: e = 17'd38968; 6'd49: e = 17'd38548; 6'd50: e = 17'd38133; 6'd51: e = 17'd37722;
            6'd52: e = 17'd37316; 6'd53: e = 17'd36914; 6'd54: e = 17'd36516; 6'd55: e = 17'd36123;
            6'd56: e = 17'd35734; 6'd57: e = 17'd35349; 6'd58: e = 17'd34968; 6'd59: e = 17'd34591;
            6'd60: e = 17'd34219; 6'd61: e = 17'd33850; 6'd62: e = 17'd33486; default: e = 17'd33125;
        endcase
        return (att >= 12'd1024) ? 17'd0 : (e >> att[9:6]);
    endfunction

    // the envelope's rate: 2R + key rate scaling, then the step per sample's increment
    function automatic logic [5:0] eff(input logic [4:0] r, input logic [3:0] krs,
                                       input logic [3:0] oct);
        logic signed [5:0] k;
        logic [6:0] e;
        k = $signed({2'b00, krs}) + $signed({{2{oct[3]}}, oct});
        if (krs == 4'hF || k < 0) k = 6'sd0;
        else if (k > 6'sd15)      k = 6'sd15;
        e = {1'b0, r, 1'b0} + {1'b0, k};
        return (r == 5'd0) ? 6'd0 : (e > 7'd63 ? 6'd63 : e[5:0]);
    endfunction

    function automatic logic [17:0] rinc(input logic [5:0] e);
        return (e == 6'd0) ? 18'd0 : (18'({1'b1, e[1:0]}) << e[5:2]);
    endfunction

    //-----------------------------------------------------------------------------------
    // The write queue
    //-----------------------------------------------------------------------------------
    logic [44:0] r_q [64];                      // {idx[8:0], be, wdat}
    logic [6:0]  r_qw, r_qr, r_qn;              // write and read pointers; to apply

    assign o_full = (r_qw - r_qr) == 7'd64;

    always_ff @(posedge i_clk) if (i_wr && !o_full) r_q[r_qw[5:0]] <= {i_idx, i_be, i_wdat};

    //-----------------------------------------------------------------------------------
    // The engine's copy of the slot registers, and the slots' state
    //-----------------------------------------------------------------------------------
    logic [31:0] r_rc [256];
    logic [7:0]  w_rca;                         // read address
    logic [31:0] r_rcd;                         // read data, the clock after

    logic [2:0]  r_s_st  [32];                  // OFF, ATK, DC1, DC2, REL (flip-flops)
    // the rest, one LUT RAM: {read position 17.18 samples, moving backward, the loop
    // start reached, attenuation (3FF silent), the envelope's fraction, the data at
    // cip held (cv), cip, the data at cip and cip + 1}
    typedef struct packed {
        logic [34:0] ph;
        logic        bk, lpf;
        logic [9:0]  eg;
        logic [12:0] acc;
        logic        cv;
        logic [16:0] cip;
        logic [15:0] ca, cb;
    } sst_t;
    sst_t        r_s [32];
    logic [4:0]  w_sra, w_swa;                  // read and write slot
    logic        w_swe;
    sst_t        w_sw, w_sr;
    assign w_sr = r_s[w_sra];
    always_ff @(posedge i_clk) if (w_swe) r_s[w_swa] <= w_sw;

    logic [15:0] r_stk_e [32];                  // the sound stack, even and odd words
    logic [15:0] r_stk_o [32];
    assign o_sous = {r_stk_e[i_sidx], r_stk_o[i_sidx]};

    //-----------------------------------------------------------------------------------
    // The engine
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {E_IDLE, E_DRAIN, E_KEY, E_REGS, E_FETCH, E_MEM, E_C0, E_C1,
                              E_C2, E_C3, E_MIX} est_t;
    est_t        r_e;
    logic        r_pend, r_gen;
    logic [5:0]  r_kn;                          // key: slot being read
    logic [4:0]  r_n;                           // the slot
    logic [2:0]  r_sub;
    logic [31:0] r_lw [6];                      // its registers
    logic [3:0]  r_mvol;
    logic signed [21:0] r_suml, r_sumr;
    logic [15:0] r_mixl, r_mixr;

    // the slot's state, worked on
    logic [34:0] r_ph;
    logic        r_bk, r_lpf, r_cv;
    logic [2:0]  r_st;
    logic [9:0]  r_eg;
    logic [12:0] r_acc;
    logic [16:0] r_cip;
    logic [15:0] r_ca, r_cb;
    logic        r_mb;                          // the read goes to r_cb
    logic        r_m2;                          // a second read (r_cb) follows
    logic [17:0] r_mi;                          // the sample index read

    // its register fields
    wire  [15:0] w_w0  = r_lw[0][31:16], w_w2  = r_lw[0][15:0];
    wire  [15:0] w_w4  = r_lw[1][31:16], w_w6  = r_lw[1][15:0];
    wire  [15:0] w_w8  = r_lw[2][31:16], w_wa  = r_lw[2][15:0];
    wire  [15:0] w_wc  = r_lw[3][31:16];
    wire  [15:0] w_w10 = r_lw[4][31:16];
    wire  [15:0] w_w16 = r_lw[5][15:0];
    wire  [1:0]  w_sbctl = w_w0[10:9], w_ssctl = w_w0[8:7], w_lpctl = w_w0[6:5];
    wire         w_pcm8  = w_w0[4];
    wire  [19:0] w_sa    = {w_w0[3:0], w_w2};
    wire  [15:0] w_lsa   = w_w4, w_lea = w_w6;
    wire  [4:0]  w_d2r = w_w8[15:11], w_d1r = w_w8[10:6], w_ar = w_w8[4:0];
    wire         w_ho  = w_w8[5];
    wire         w_ls  = w_wa[14];
    wire  [3:0]  w_krs = w_wa[13:10];
    wire  [4:0]  w_dl  = w_wa[9:5], w_rr = w_wa[4:0];
    wire         w_si  = w_wc[9], w_sd = w_wc[8];
    wire  [7:0]  w_tl  = w_wc[7:0];
    wire  [3:0]  w_oct = w_w10[14:11];
    wire  [9:0]  w_fns = w_w10[9:0];
    wire  [2:0]  w_disdl = w_w16[15:13];
    wire  [4:0]  w_dipan = w_w16[12:8];

    wire  [16:0] w_ip = r_ph[34:18];

    // sound RAM's address for sample index r_mi
    wire  [19:0] w_ma = w_pcm8 ? (w_sa + {2'b00, r_mi})
                               : ({w_sa[19:1], 1'b0} + {1'b0, r_mi, 1'b0});
    assign o_m_adr = {w_ma[18:1], 1'b0};
    assign o_m_req = r_e == E_MEM;
    wire  [15:0] w_mval = w_pcm8 ? {(w_ma[0] ? i_m_rdat[7:0] : i_m_rdat[15:8]), 8'h00}
                                 : i_m_rdat;

    // the applied write
    wire  [44:0] w_qe    = r_q[r_qr[5:0]];
    wire         w_apply = r_e == E_DRAIN && r_qn != 7'd0;
    wire  [8:0]  w_ap_idx = w_qe[44:36];
    wire  [3:0]  w_ap_be  = w_qe[35:32];
    wire  [31:0] w_ap_wdat = w_qe[31:0];
    wire         w_kx = w_ap_idx[8] == 1'b0 && w_ap_idx[2:0] == 3'd0 && w_ap_be[3] &&
                        w_ap_wdat[28];

    always_comb begin
        w_rca = {r_n, r_sub};
        if (r_e == E_KEY) w_rca = {r_kn[4:0], 3'd0};
    end

    // key: r_rcd is word +00 of slot r_kn - 1
    wire  [4:0] w_kk   = 5'(r_kn - 6'd1);
    wire        w_kv   = r_e == E_KEY && r_kn != 6'd0;
    wire        w_kon  = w_kv &&  r_rcd[27] && (r_s_st[w_kk] == OFF || r_s_st[w_kk] == REL);
    wire        w_koff = w_kv && !r_rcd[27] &&  r_s_st[w_kk] != OFF && r_s_st[w_kk] != REL;

    always_comb begin
        w_sra = (r_e == E_KEY) ? w_kk : r_n;
        w_swa = w_sra;
        w_swe = 1'b0;
        w_sw  = w_sr;
        if (w_kon) begin
            w_swe = 1'b1;
            w_sw.ph = '0; w_sw.bk = 1'b0; w_sw.lpf = 1'b0; w_sw.eg = 10'd1023;
            w_sw.acc = '0; w_sw.cv = 1'b0;
        end else if (w_koff) begin
            w_swe = 1'b1;
            w_sw.acc = '0;
        end else if (r_e == E_C3) begin
            w_swe = 1'b1;
            w_sw = '{ph: r_ph, bk: r_bk, lpf: r_lpf, eg: r_eg, acc: r_acc, cv: r_cv,
                     cip: r_cip, ca: r_ca, cb: r_cb};
        end
    end

    // the sound stack: this sample's generation; 0 for a slot that is off
    wire        w_stk_we = r_e == E_C3 && !w_si;
    wire [15:0] w_stk_d  = (r_s_st[r_n] != OFF) ? r_ps[31:16] : 16'd0;
    always_ff @(posedge i_clk) begin
        if (w_stk_we &&  r_n[0]) r_stk_o[{r_gen, r_n[4:1]}] <= w_stk_d;
        if (w_stk_we && !r_n[0]) r_stk_e[{r_gen, r_n[4:1]}] <= w_stk_d;
    end

    always_ff @(posedge i_clk) begin
        r_rcd <= r_rc[w_rca];
        if (w_apply && !w_ap_idx[8])
            for (int b = 0; b < 4; b++)
                if (w_ap_be[b]) r_rc[w_ap_idx[7:0]][8*b +: 8] <= w_ap_wdat[8*b +: 8];
    end

    // calculation registers
    logic signed [15:0] r_xa;
    logic signed [26:0] r_d;                    // (b - a) x fraction
    logic signed [15:0] r_v;
    logic [11:0] r_att;
    logic [16:0] r_gs, r_gl, r_gr;
    logic signed [32:0] r_ps, r_pl, r_pr;
    logic        r_stop;                        // loop off and past LEA

    // phase step (C1) and the envelope (C2), from the latched state
    logic signed [36:0] w_p;
    logic        w_bk, w_lpf, w_stop;
    always_comb begin
        logic signed [36:0] inc, l0, l1;
        inc = 37'({1'b1, w_fns});
        inc = inc << 5'({w_oct[3], w_oct} + 5'd8);
        l0  = 37'({w_lsa, 18'd0});
        l1  = 37'({w_lea, 18'd0});
        w_p = 37'(r_ph);
        w_bk = r_bk; w_lpf = r_lpf; w_stop = 1'b0;
        if (!r_bk) begin
            w_p = w_p + inc;
            if (w_p[34:18] >= {1'b0, w_lsa}) w_lpf = 1'b1;
            case (w_lpctl)
                2'd0: if (w_p[34:18] >= {1'b0, w_lea}) w_stop = 1'b1;
                2'd1: if (w_p[34:18] >= {1'b0, w_lea}) begin
                    w_p = w_p - (l1 - l0);
                    if (w_lea <= w_lsa || w_p[34:18] >= {1'b0, w_lea}) w_p = l0;
                end
                2'd2: if (w_p[34:18] >= {1'b0, w_lsa}) begin
                    w_bk = 1'b1;
                    w_p  = l1 - (w_p - l0);
                    if (w_p < l0 || w_p > l1) w_p = l1;
                end
                default: if (w_p[34:18] >= {1'b0, w_lea}) begin
                    w_bk = 1'b1;
                    w_p  = 2 * l1 - w_p;
                    if (w_p < l0) w_p = l0;
                end
            endcase
        end else begin
            w_p = w_p - inc;
            if (w_lpctl == 2'd3) begin
                if (w_p < l0) begin
                    w_bk = 1'b0;
                    w_p  = 2 * l0 - w_p;
                    if (w_p > l1) w_p = l1;
                end
            end else if (w_p < l0) begin
                w_p = w_p + (l1 - l0);
                if (w_p < l0 || w_p > l1) w_p = l1;
            end
        end
    end

    logic [2:0]  w_st;
    logic [9:0]  w_eg;
    logic [12:0] w_acc;
    always_comb begin
        logic [5:0]  e;
        logic [18:0] t;
        logic [10:0] s;
        w_st = r_st; w_eg = r_eg; w_acc = r_acc;
        case (r_st)
            ATK: e = eff(w_ar, w_krs, w_oct);
            DC1: e = eff(w_d1r, w_krs, w_oct);
            DC2: e = eff(w_d2r, w_krs, w_oct);
            default: e = eff(w_rr, w_krs, w_oct);
        endcase
        t = {6'd0, r_acc} + {1'b0, rinc(e)};
        s = '0;
        case (r_st)
            ATK: begin
                if (e >= 6'd62) w_eg = 10'd0;
                else begin
                    w_acc = t[12:0];
                    w_eg  = ({4'd0, t[18:13]} >= r_eg) ? 10'd0 : r_eg - {4'd0, t[18:13]};
                end
                if (w_ls ? r_lpf : w_eg == 10'd0) begin
                    w_st = DC1; w_acc = '0;
                    if (w_ho) w_eg = 10'd0;         // a held attack: D1 from the top
                end
            end
            DC1, DC2, REL: begin
                w_acc = t[12:0];
                s     = {1'b0, r_eg} + {5'd0, t[18:13]};
                w_eg  = s > 11'd1023 ? 10'd1023 : s[9:0];
                if (r_st == DC1 && w_eg[9:5] >= w_dl) begin w_st = DC2; w_acc = '0; end
                if (r_st == REL && w_eg == 10'd1023) w_st = OFF;
            end
            default: ;
        endcase
    end

    always_ff @(posedge i_clk) begin
        o_smp_ce <= 1'b0;
        if (!i_rst_n) begin
            r_e <= E_IDLE; r_pend <= 1'b0; r_gen <= 1'b0; r_qw <= '0; r_qr <= '0; r_qn <= '0;
            r_mixl <= '0; r_mixr <= '0; r_mvol <= '0; o_ovr <= '0; o_ca <= '0;
            o_l <= '0; o_r <= '0;
            for (int n = 0; n < 32; n++) r_s_st[n] <= OFF;
        end else begin
            if (i_wr && !o_full) r_qw <= r_qw + 7'd1;
            if (i_smp && (r_e != E_IDLE || r_pend)) begin
                r_pend <= 1'b1;
                if (o_ovr != 8'hFF) o_ovr <= o_ovr + 8'd1;
            end
            case (r_e)
                E_IDLE: if (i_smp || r_pend) begin
                    r_pend   <= 1'b0;
                    o_smp_ce <= 1'b1;
                    o_l      <= r_mixl;
                    o_r      <= r_mixr;
                    r_qn     <= r_qw - r_qr;        // the writes made before this tick
                    r_e      <= E_DRAIN;
                end
                E_DRAIN: if (r_qn == 7'd0) begin
                    r_n <= '0; r_sub <= '0; r_suml <= '0; r_sumr <= '0;
                    r_e <= E_REGS;
                end else begin
                    r_qr <= r_qr + 7'd1;
                    r_qn <= r_qn - 7'd1;
                    if (w_ap_idx[8] && w_ap_be[2]) r_mvol <= w_ap_wdat[19:16];
                    if (w_kx) begin r_kn <= '0; r_e <= E_KEY; end
                end
                E_KEY: begin                        // r_rcd is slot r_kn - 1's word +00
                    if (r_kn != 6'd0) begin
                        logic [4:0] k;
                        k = w_kk;
                        if (w_kon)       r_s_st[k] <= ATK;
                        else if (w_koff) r_s_st[k] <= REL;
                    end
                    r_kn <= r_kn + 6'd1;
                    if (r_kn == 6'd32) r_e <= E_DRAIN;
                end
                E_REGS: begin                       // read longwords 0-5; the state
                    if (r_sub != 3'd0) r_lw[r_sub - 3'd1] <= r_rcd;
                    if (r_sub == 3'd0) begin
                        r_ph <= w_sr.ph; r_bk <= w_sr.bk; r_lpf <= w_sr.lpf;
                        r_st <= r_s_st[r_n]; r_eg <= w_sr.eg; r_acc <= w_sr.acc;
                        r_cv <= w_sr.cv; r_cip <= w_sr.cip; r_ca <= w_sr.ca; r_cb <= w_sr.cb;
                    end
                    r_sub <= r_sub + 3'd1;
                    if (r_sub == 3'd6) r_e <= E_FETCH;
                end
                E_FETCH: begin
                    if (r_n == i_mslc) o_ca <= w_ip[15:12];
                    if (r_st == OFF) r_e <= E_C3;
                    else if (w_ssctl != 2'd0 || (r_cv && w_ip == r_cip)) r_e <= E_C0;
                    else if (r_cv && w_ip == r_cip + 17'd1) begin
                        r_ca <= r_cb; r_cip <= w_ip; r_mi <= {1'b0, w_ip} + 18'd1;
                        r_mb <= 1'b1; r_m2 <= 1'b0; r_e <= E_MEM;
                    end else begin
                        r_cv <= 1'b1; r_cip <= w_ip; r_mi <= {1'b0, w_ip};
                        r_mb <= 1'b0; r_m2 <= 1'b1; r_e <= E_MEM;
                    end
                end
                E_MEM: if (i_m_ready) begin
                    if (r_mb) r_cb <= w_mval; else r_ca <= w_mval;
                    r_cv <= 1'b1;
                    if (r_m2) begin r_mb <= 1'b1; r_m2 <= 1'b0; r_mi <= r_mi + 18'd1; end
                    else r_e <= E_C0;
                end
                E_C0: begin
                    logic [15:0] m;
                    logic signed [15:0] a, b;
                    logic signed [16:0] d;
                    m = {w_sbctl[1], {15{w_sbctl[0]}}};
                    a = (w_ssctl == 2'd0) ? $signed(r_ca ^ m) : $signed(m);
                    b = (w_ssctl == 2'd0) ? $signed(r_cb ^ m) : $signed(m);
                    d = 17'(b) - 17'(a);
                    r_xa <= a;
                    r_d  <= 27'(d) * $signed({1'b0, r_ph[17:8]});
                    r_att <= w_sd ? 12'd0
                           : {2'b00, (r_st == ATK && w_ho) ? 10'd0 : r_eg} + {2'b00, w_tl, 2'b00};
                    r_e  <= E_C1;
                end
                E_C1: begin
                    logic [11:0] base, pan, al, ar;
                    r_v  <= r_xa + 16'(r_d >>> 10);
                    base = r_att + 12'({3'd7 - w_disdl, 6'd0});
                    pan  = (w_dipan[3:0] == 4'hF) ? 12'd1024 : 12'({w_dipan[3:0], 5'd0});
                    al   = base + (w_dipan[4] ? 12'd0 : pan);
                    ar   = base + (w_dipan[4] ? pan : 12'd0);
                    r_gs <= gain(r_att);
                    r_gl <= gain(al);
                    r_gr <= gain(ar);
                    // the position moves (a register: it is the next state's)
                    r_ph <= w_p[34:0]; r_bk <= w_bk; r_lpf <= w_lpf; r_stop <= w_stop;
                    r_e  <= E_C2;
                end
                E_C2: begin
                    r_ps <= r_v * $signed({1'b0, r_gs});
                    r_pl <= r_v * $signed({1'b0, r_gl});
                    r_pr <= r_v * $signed({1'b0, r_gr});
                    if (r_stop) begin r_st <= OFF; r_eg <= 10'd1023; end
                    else begin r_st <= w_st; r_eg <= w_eg; r_acc <= w_acc; end
                    r_e  <= E_C3;
                end
                E_C3: begin
                    // the state the slot began the sample in (r_s_st is written now)
                    if (r_s_st[r_n] != OFF && w_disdl != 3'd0) begin
                        r_suml <= r_suml + 22'(r_pl >>> 16);
                        r_sumr <= r_sumr + 22'(r_pr >>> 16);
                    end
                    r_s_st[r_n] <= r_st;
                    r_stop <= 1'b0;
                    r_sub  <= '0;
                    r_n    <= r_n + 5'd1;
                    r_e    <= (r_n == 5'd31) ? E_MIX : E_REGS;
                end
                E_MIX: begin
                    logic [16:0] g;
                    logic signed [39:0] pl, pr;
                    g  = gain(12'({4'hF - r_mvol, 5'd0}));
                    pl = (40'(r_suml) * $signed({1'b0, g})) >>> 16;
                    pr = (40'(r_sumr) * $signed({1'b0, g})) >>> 16;
                    if (r_mvol == 4'd0) begin r_mixl <= '0; r_mixr <= '0; end
                    else begin
                        r_mixl <= (pl > 40'sd32767) ? 16'h7FFF : (pl < -40'sd32768) ? 16'h8000 : pl[15:0];
                        r_mixr <= (pr > 40'sd32767) ? 16'h7FFF : (pr < -40'sd32768) ? 16'h8000 : pr[15:0];
                    end
                    r_gen <= !r_gen;
                    r_e   <= E_IDLE;
                end
                default: r_e <= E_IDLE;
            endcase
        end
    end

    // KYONEX and KYONB (word +00) act from the queue; FM (+0E), the LFO (+12), the DSP's
    // input (+14) and EFSDL / EFPAN (+16) are steps 4 and 5
    wire unused = &{1'b0, w_w0[15:11], w_wa[15], w_wc[15:10], w_w10[15], w_w10[10],
                    w_w16[7:0], w_ma[19], r_ps[32], r_ps[15:0], r_lw[3][15:0],
                    r_lw[4][15:0], r_lw[5][31:16]};
endmodule
`default_nettype wire
