//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scsp_slot.sv
//  Module:      ss_scsp_slot
//  Description:
//      The SCSP's 32 slots and their mix (Gate 7 steps 3 to 5, doc/SS_GATE7.md;
//      Sega's SCSP User's Manual 4.2.1-4.2.8 and "FM sound source method"). It computes what sw/tools/scsp_ref.py computes,
//      sample for sample; the rules are written out there and in doc/SS_HARDWARE.md.
//
//      Once a sample (i_smp) it outputs the sample it computed last time, applies the
//      slot register writes made since (H'000-H'3FF and MVOL, in order, KYONEX among
//      them), then works through the 32 slots one after another: each slot's six
//      register longwords from its own copy of the registers, FM's two sound stack words
//      (MDL, MDXSL, MDYSL), the data at the read position and the one after it from sound
//      RAM (kept per slot, so a slot reads sound RAM only when its read position moves
//      on) or the noise generator, linear interpolation, the envelope, TL, the LFO
//      (ALFO on the level, PLFO on the pitch) and the direct mix (DISDL, DIPAN), then
//      MVOL. The writes wait in a 64-entry
//      queue until the sample tick, so a write takes effect at the next sample whatever
//      the slot engine was doing: o_full holds the writer off when it is full.
//
//      The sound stack (H'600-H'67F) is written here and read through o_sous; CA (H'408)
//      is the read position of the slot MSLC names, in 4096-sample units.
//
//      Step 5: each slot also adds its output at IMXL's level into MIXS[ISEL], the DSP's
//      input. The queue holds the DSP's writes (H'400, H'700-H'EDF) too and gives them
//      to ss_scsp_dsp only while it is idle. After slot 31 the engine waits for the
//      DSP's last run to end, takes the CD's last sample as EXTS, adds EFREG 0-15 (with
//      DSP) and EXTS 0-1 with slots 0-17's EFSDL / EFPAN to the sum, applies MVOL and
//      starts the DSP's run on this sample's MIXS. So EFREG reaches the output a sample
//      after the slots that fed it.
//      Step 6 (timing on the ZedBoard): the phase step's increment (FNS, OCT, the PLFO)
//      is worked out in C0 and kept in r_inc for C1, where the position moves.
//  Date:        2026-12-25
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scsp_slot
#(  parameter bit DSP = 1'b0                    // EFREG reaches the mix (ss_scsp_dsp runs)
)
(   input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire           i_smp,                // a sample tick (44.1 kHz)
    // register writes (the caller gives only those to H'000-H'403 and H'700-H'EDF)
    input  wire           i_wr,
    input  wire  [9:0]    i_idx,                // longword index
    input  wire  [3:0]    i_be,
    input  wire  [31:0]   i_wdat,
    output logic          o_full,               // hold the write
    // the DSP: its writes (H'400, H'700-H'EDF), its run, its output
    output logic          o_dw,
    output logic [9:0]    o_dw_idx,
    output logic [3:0]    o_dw_be,
    output logic [31:0]   o_dw_wdat,
    input  wire           i_dsp_busy,
    output logic          o_dsp_start,
    output logic [319:0]  o_mixs,               // MIXS 15-0 for the run
    output logic [31:0]   o_exts,               // EXTS 1, EXTS 0
    output logic [3:0]    o_ef_idx,
    input  wire  [15:0]   i_ef,
    // the CD's audio (EXTS)
    input  wire           i_cdda_ce,
    input  wire  [15:0]   i_cdda_l,
    input  wire  [15:0]   i_cdda_r,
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

    // the LFO's samples per step, 44100 / (256 f) for table 4.14's frequencies f
    function automatic logic [9:0] lfo_n(input logic [4:0] f);
        case (f)
            5'h00: return 10'd1013; 5'h01: return 10'd907; 5'h02: return 10'd749;
            5'h03: return 10'd638;  5'h04: return 10'd507; 5'h05: return 10'd442;
            5'h06: return 10'd383;  5'h07: return 10'd313; 5'h08: return 10'd253;
            5'h09: return 10'd221;  5'h0A: return 10'd187; 5'h0B: return 10'd157;
            5'h0C: return 10'd124;  5'h0D: return 10'd108; 5'h0E: return 10'd92;
            5'h0F: return 10'd76;   5'h10: return 10'd60;  5'h11: return 10'd52;
            5'h12: return 10'd44;   5'h13: return 10'd36;  5'h14: return 10'd28;
            5'h15: return 10'd24;   5'h16: return 10'd20;  5'h17: return 10'd16;
            5'h18: return 10'd12;   5'h19: return 10'd10;  5'h1A: return 10'd8;
            5'h1B: return 10'd6;    5'h1C: return 10'd4;   5'h1D: return 10'd3;
            5'h1E: return 10'd2;    default: return 10'd1;
        endcase
    endfunction

    // an LFO waveform at position a: saw, square, triangle, noise
    function automatic logic [7:0] lfo_w(input logic [1:0] ws, input logic [7:0] a,
                                         input logic [7:0] nz);
        case (ws)
            2'd0: return a;
            2'd1: return {8{a[7]}};
            2'd2: return a[7] ? ~{a[6:0], 1'b0} : {a[6:0], 1'b0};
            default: return nz;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // The write queue
    //-----------------------------------------------------------------------------------
    logic [45:0] r_q [64];                      // {idx[9:0], be, wdat}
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
    // the rest, one LUT RAM: {position 17.18 samples, moving backward, the loop start
    // reached, attenuation (3FF silent), the envelope's fraction, the data at cip held
    // (cv), cip (the read index, FM's displacement included), the data at cip and
    // cip + 1, the LFO}
    typedef struct packed {
        logic [34:0] ph;
        logic        bk, lpf;
        logic [9:0]  eg;
        logic [12:0] acc;
        logic        cv;
        logic [18:0] cip;
        logic [15:0] ca, cb;
        logic [7:0]  lpos;                      // the LFO's position
        logic [9:0]  lcnt;                      // and samples since it moved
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
    // what the last four stack words visited held before ([0] the latest): FM's reads
    // at MDXSL / MDYSL 3C-3F (the four words before a slot's own, which the SCSP's slot
    // pipeline has not written yet when it reads)
    logic [15:0] r_hist [4];

    //-----------------------------------------------------------------------------------
    // The engine
    //-----------------------------------------------------------------------------------
    typedef enum logic [4:0] {E_IDLE, E_DRAIN, E_KEY, E_REGS, E_MX, E_MY, E_FETCH, E_MEM,
                              E_C0, E_C1, E_C2, E_C3, E_FW, E_FA, E_FB, E_FC, E_FD,
                              E_MIX} est_t;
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
    logic [18:0] r_cip;
    logic [15:0] r_ca, r_cb;
    logic        r_mb;                          // the read goes to r_cb
    logic        r_m2;                          // a second read (r_cb) follows
    logic [18:0] r_mi;                          // the sample index read
    logic [7:0]  r_lpos;
    logic [9:0]  r_lcnt;
    logic [16:0] r_nz;                          // the noise generator
    logic [15:0] r_nzv;                         // its value for this slot
    logic signed [15:0] r_mdx;                  // FM: the stack word at MDXSL
    logic signed [28:0] r_disp;                 // FM's displacement, 11.18 samples
    logic [9:0]  r_rf;                          // the read position's fraction
    logic [15:0] r_old;                         // the slot's own stack word, before
    // the DSP's input (MIXS, summed through the sample) and the effect mix
    logic [19:0] r_mxa [16];
    logic [16:0] r_gm;                          // the slot's gain into MIXS (IMXL)
    logic signed [32:0] r_pm;
    logic [15:0] r_xl, r_xr;                    // the CD's last sample
    logic [15:0] r_exts [2];                    // EXTS for this sample's mix and run
    logic [4:0]  r_j;                           // the effect source: EFREG 0-15, EXTS 0-1

    // its register fields
    wire  [15:0] w_w0  = r_lw[0][31:16], w_w2  = r_lw[0][15:0];
    wire  [15:0] w_w4  = r_lw[1][31:16], w_w6  = r_lw[1][15:0];
    wire  [15:0] w_w8  = r_lw[2][31:16], w_wa  = r_lw[2][15:0];
    wire  [15:0] w_wc  = r_lw[3][31:16], w_we  = r_lw[3][15:0];
    wire  [15:0] w_w10 = r_lw[4][31:16], w_w12 = r_lw[4][15:0];
    wire  [15:0] w_w14 = r_lw[5][31:16], w_w16 = r_lw[5][15:0];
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
    wire  [3:0]  w_isel  = w_w14[6:3];
    wire  [2:0]  w_imxl  = w_w14[2:0];
    wire  [2:0]  w_disdl = w_w16[15:13];
    wire  [4:0]  w_dipan = w_w16[12:8];
    wire  [3:0]  w_mdl   = w_we[15:12];
    wire  [5:0]  w_mdxsl = w_we[11:6], w_mdysl = w_we[5:0];
    wire         w_lfore = w_w12[15];
    wire  [4:0]  w_lfof  = w_w12[14:10];
    wire  [1:0]  w_plfows = w_w12[9:8], w_alfows = w_w12[4:3];
    wire  [2:0]  w_plfos = w_w12[7:5], w_alfos = w_w12[2:0];

    wire  [16:0] w_ip = r_ph[34:18];

    // the LFO: this sample's ALFO and PLFO (signed: ALFO's waveform with its MSB turned
    // over), and where it goes next
    wire  [7:0]  w_alfo = lfo_w(w_alfows, r_lpos, r_nzv[15:8]);
    wire  [7:0]  w_plfu = lfo_w(w_plfows, r_lpos, r_nzv[15:8]);
    wire  signed [7:0] w_plfo = $signed({~w_plfu[7], w_plfu[6:0]});
    wire  [7:0]  w_am   = (w_alfos == 3'd0) ? 8'd0 : (w_alfo >> (3'd7 - w_alfos));
    wire         w_lstep = r_lcnt + 10'd1 >= lfo_n(w_lfof);
    wire  [7:0]  w_lpos_n = w_lfore ? 8'd0 : w_lstep ? r_lpos + 8'd1 : r_lpos;
    wire  [9:0]  w_lcnt_n = (w_lfore || w_lstep) ? 10'd0 : r_lcnt + 10'd1;

    // the noise generator's next value (17-bit LFSR, x^17 + x^14 + 1)
    wire  [16:0] w_nz_n = {1'b0, r_nz[16:1]} ^ (r_nz[0] ? 17'h12000 : 17'h0);

    // FM: a stack word for MDXSL / MDYSL (E_MX, E_MY), or the slot's own (its old data)
    logic [5:0]  w_msel, w_mda;
    logic [15:0] w_mdv;
    always_comb begin
        w_msel = (r_e == E_MX) ? w_mdxsl : (r_e == E_MY) ? w_mdysl : 6'd0;
        w_mda  = {r_gen, r_n} + w_msel;
        w_mdv  = w_mda[0] ? r_stk_o[w_mda[5:1]] : r_stk_e[w_mda[5:1]];
        if (w_msel >= 6'h3C) w_mdv = r_hist[2'(6'h3F - w_msel)];
    end
    wire  signed [16:0] w_zs = 17'(r_mdx) + 17'($signed(w_mdv));
    wire  signed [33:0] w_zd = 34'(w_zs >>> 1) <<< (5'(w_mdl) + 5'd3);

    // the read position: the position with FM's displacement
    wire  signed [36:0] w_rp = r_bk ? $signed({2'b00, r_ph}) - 37'(r_disp)
                                    : $signed({2'b00, r_ph}) + 37'(r_disp);
    wire  [18:0] w_ri = w_rp[36:18];

    // sound RAM's address for sample index r_mi
    wire  [19:0] w_ma = w_pcm8 ? (w_sa + {1'b0, r_mi})
                               : ({w_sa[19:1], 1'b0} + {r_mi, 1'b0});
    assign o_m_adr = {w_ma[18:1], 1'b0};
    assign o_m_req = r_e == E_MEM;
    wire  [15:0] w_mval = w_pcm8 ? {(w_ma[0] ? i_m_rdat[7:0] : i_m_rdat[15:8]), 8'h00}
                                 : i_m_rdat;

    // the applied write; H'400 (MVOL with RBL / RBP) and the DSP's wait while it runs
    wire  [45:0] w_qe    = r_q[r_qr[5:0]];
    wire  [9:0]  w_ap_idx = w_qe[45:36];
    wire  [3:0]  w_ap_be  = w_qe[35:32];
    wire  [31:0] w_ap_wdat = w_qe[31:0];
    wire         w_hold  = w_ap_idx >= 10'h100 && i_dsp_busy;
    wire         w_apply = r_e == E_DRAIN && r_qn != 7'd0 && !w_hold;
    wire         w_kx = w_ap_idx < 10'h100 && w_ap_idx[2:0] == 3'd0 && w_ap_be[3] &&
                        w_ap_wdat[28];
    assign o_dw      = w_apply && w_ap_idx >= 10'h100;
    assign o_dw_idx  = w_ap_idx;
    assign o_dw_be   = w_ap_be;
    assign o_dw_wdat = w_ap_wdat;

    always_comb begin
        w_rca = {r_n, r_sub};
        if (r_e == E_KEY) w_rca = {r_kn[4:0], 3'd0};
        if (r_e == E_FA)  w_rca = {r_j, 3'd5};          // +14 / +16: EFSDL, EFPAN
    end
    assign o_ef_idx = r_j[3:0];
    assign o_dsp_start = r_e == E_MIX;          // with this sample's MIXS (cleared after)
    wire w_xtake = r_e == E_FW && !i_dsp_busy;     // EXTS taken (the bench logs it)
    assign o_exts   = {r_exts[1], r_exts[0]};
    always_comb for (int i = 0; i < 16; i++) o_mixs[20*i +: 20] = r_mxa[i];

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
                     cip: r_cip, ca: r_ca, cb: r_cb, lpos: w_lpos_n, lcnt: w_lcnt_n};
        end
    end

    // the sound stack: this sample's generation; 0 for a slot that is off
    wire        w_stk_we = r_e == E_C3 && !w_si;
    wire [15:0] w_stk_d  = (r_s_st[r_n] != OFF) ? r_ps[31:16] : 16'd0;
    always_ff @(posedge i_clk) begin
        if (w_stk_we &&  r_n[0]) r_stk_o[{r_gen, r_n[4:1]}] <= w_stk_d;
        if (w_stk_we && !r_n[0]) r_stk_e[{r_gen, r_n[4:1]}] <= w_stk_d;
        if (r_e == E_C3) r_hist <= '{r_old, r_hist[0], r_hist[1], r_hist[2]};
    end

    always_ff @(posedge i_clk) begin
        r_rcd <= r_rc[w_rca];
        if (w_apply && w_ap_idx < 10'h100)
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

    // the phase step's increment, from FNS, OCT and the PLFO: worked out in C0 and kept in
    // r_inc for C1 (for timing on the board; its inputs don't change between the two)
    logic signed [36:0] w_inc, r_inc;
    always_comb begin
        logic signed [26:0] pm;
        // PLFO: PLFOS 7 moves 1024 + FNS by PLFO / 512 of itself; each step less halves it
        pm    = 27'($signed({1'b0, 1'b1, w_fns}) * w_plfo) <<< (w_plfos - 3'd1);
        w_inc = 37'({1'b1, w_fns});
        if (w_plfos != 3'd0) w_inc = w_inc + 37'(pm >>> 15);
        w_inc = w_inc << 5'({w_oct[3], w_oct} + 5'd8);
    end

    // phase step (C1) and the envelope (C2), from the latched state
    logic signed [36:0] w_p;
    logic        w_bk, w_lpf, w_stop;
    always_comb begin
        logic signed [36:0] inc, l0, l1;
        inc = r_inc;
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
        if (i_cdda_ce) begin r_xl <= i_cdda_l; r_xr <= i_cdda_r; end
        if (!i_rst_n) begin
            r_e <= E_IDLE; r_pend <= 1'b0; r_gen <= 1'b0; r_qw <= '0; r_qr <= '0; r_qn <= '0;
            r_mixl <= '0; r_mixr <= '0; r_mvol <= '0; o_ovr <= '0; o_ca <= '0;
            r_nz <= 17'd1;
            o_l <= '0; o_r <= '0;
            r_xl <= '0; r_xr <= '0; r_exts[0] <= '0; r_exts[1] <= '0;
            for (int i = 0; i < 16; i++) r_mxa[i] <= '0;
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
                end else if (!w_hold) begin
                    r_qr <= r_qr + 7'd1;
                    r_qn <= r_qn - 7'd1;
                    if (w_ap_idx == 10'h100 && w_ap_be[2]) r_mvol <= w_ap_wdat[19:16];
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
                        r_lpos <= w_sr.lpos; r_lcnt <= w_sr.lcnt;
                        r_disp <= '0;
                    end
                    r_sub <= r_sub + 3'd1;
                    if (r_sub == 3'd6)
                        r_e <= (r_st != OFF && w_mdl >= 4'd5) ? E_MX : E_FETCH;
                end
                E_MX: begin
                    r_mdx <= $signed(w_mdv);
                    r_e   <= E_MY;
                end
                E_MY: begin                         // the average, MDL's shift, 11 bits
                    r_disp <= w_zd[28:0];
                    r_e    <= E_FETCH;
                end
                E_FETCH: begin
                    r_nz  <= w_nz_n;                // the noise moves on once a slot
                    r_nzv <= w_nz_n[15:0];
                    r_old <= w_mdv;
                    r_rf  <= w_rp[17:8];
                    if (r_n == i_mslc) o_ca <= w_ip[15:12];
                    if (r_st == OFF) r_e <= E_C3;
                    else if (w_ssctl != 2'd0 || (r_cv && w_ri == r_cip)) r_e <= E_C0;
                    else if (r_cv && w_ri == r_cip + 19'd1) begin
                        r_ca <= r_cb; r_cip <= w_ri; r_mi <= w_ri + 19'd1;
                        r_mb <= 1'b1; r_m2 <= 1'b0; r_e <= E_MEM;
                    end else begin
                        r_cv <= 1'b1; r_cip <= w_ri; r_mi <= w_ri;
                        r_mb <= 1'b0; r_m2 <= 1'b1; r_e <= E_MEM;
                    end
                end
                E_MEM: if (i_m_ready) begin
                    if (r_mb) r_cb <= w_mval; else r_ca <= w_mval;
                    r_cv <= 1'b1;
                    if (r_m2) begin r_mb <= 1'b1; r_m2 <= 1'b0; r_mi <= r_mi + 19'd1; end
                    else r_e <= E_C0;
                end
                E_C0: begin
                    logic [15:0] m;
                    logic signed [15:0] a, b;
                    logic signed [16:0] d;
                    m = {w_sbctl[1], {15{w_sbctl[0]}}};
                    case (w_ssctl)
                        2'd0:    begin a = $signed(r_ca ^ m); b = $signed(r_cb ^ m); end
                        2'd1:    begin a = $signed(r_nzv ^ m); b = a; end    // noise
                        default: begin a = $signed(m); b = a; end            // zero
                    endcase
                    d = 17'(b) - 17'(a);
                    r_inc <= w_inc;
                    r_xa <= a;
                    r_d  <= 27'(d) * $signed({1'b0, r_rf});
                    r_att <= w_sd ? 12'd0
                           : {2'b00, (r_st == ATK && w_ho) ? 10'd0 : r_eg} + {2'b00, w_tl, 2'b00}
                             + {4'd0, w_am};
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
                    r_gm <= gain(r_att + 12'({3'd7 - w_imxl, 6'd0}));
                    // the position moves (a register: it is the next state's)
                    r_ph <= w_p[34:0]; r_bk <= w_bk; r_lpf <= w_lpf; r_stop <= w_stop;
                    r_e  <= E_C2;
                end
                E_C2: begin
                    r_ps <= r_v * $signed({1'b0, r_gs});
                    r_pl <= r_v * $signed({1'b0, r_gl});
                    r_pr <= r_v * $signed({1'b0, r_gr});
                    r_pm <= r_v * $signed({1'b0, r_gm});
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
                    // the DSP's input: IMXL's level into MIXS[ISEL], no overflow
                    // protection (4.2.7)
                    if (r_s_st[r_n] != OFF && w_imxl != 3'd0)
                        r_mxa[w_isel] <= r_mxa[w_isel] + 20'(r_pm >>> 12);
                    r_s_st[r_n] <= r_st;
                    r_stop <= 1'b0;
                    r_sub  <= '0;
                    r_n    <= r_n + 5'd1;
                    r_e    <= (r_n == 5'd31) ? E_FW : E_REGS;
                end
                // the effect mix (table 4.24): the DSP's last run done, EXTS taken; then
                // EFREG 0-15 with slot 0-15's EFSDL / EFPAN, EXTS 0-1 with slot 16-17's
                E_FW: if (w_xtake) begin
                    r_exts[0] <= r_xl;
                    r_exts[1] <= r_xr;
                    r_j <= '0;
                    r_e <= E_FA;
                end
                E_FA: r_e <= E_FB;                  // slot r_j's +14 / +16 is read
                E_FB: begin
                    logic [11:0] base, pan;
                    logic [2:0]  sdl;
                    logic [4:0]  pn;
                    sdl  = r_rcd[7:5];
                    pn   = r_rcd[4:0];
                    base = 12'({3'd7 - sdl, 6'd0});
                    pan  = (pn[3:0] == 4'hF) ? 12'd1024 : 12'({pn[3:0], 5'd0});
                    r_gl <= gain(base + (pn[4] ? 12'd0 : pan));
                    r_gr <= gain(base + (pn[4] ? pan : 12'd0));
                    r_v  <= $signed(r_j[4] ? r_exts[r_j[0]] : i_ef);
                    if (sdl != 3'd0 && (r_j[4] || DSP)) r_e <= E_FC;
                    else begin                      // not sent: the next source
                        r_j <= r_j + 5'd1;
                        r_e <= (r_j == 5'd17) ? E_MIX : E_FA;
                    end
                end
                E_FC: begin
                    r_pl <= r_v * $signed({1'b0, r_gl});
                    r_pr <= r_v * $signed({1'b0, r_gr});
                    r_e  <= E_FD;
                end
                E_FD: begin
                    r_suml <= r_suml + 22'(r_pl >>> 16);
                    r_sumr <= r_sumr + 22'(r_pr >>> 16);
                    r_j <= r_j + 5'd1;
                    r_e <= (r_j == 5'd17) ? E_MIX : E_FA;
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
                    // the DSP's run on this sample's MIXS (o_dsp_start); the next
                    // sample's from 0
                    for (int i = 0; i < 16; i++) r_mxa[i] <= '0;
                    r_e   <= E_IDLE;
                end
                default: r_e <= E_IDLE;
            endcase
        end
    end

    // KYONEX and KYONB (word +00) act from the queue; EFSDL / EFPAN (+16 bits 7-0) are
    // read again for the effect mix
    wire unused = &{1'b0, w_w0[15:11], w_wa[15], w_wc[15:10], w_w10[15], w_w10[10],
                    w_w16[7:0], w_w14[15:7], w_ma[19], r_ps[32], r_ps[15:0],
                    r_pm[32], r_pm[11:0], w_zd[33:29], w_rp[7:0], w_ip[16],
                    w_ip[11:0]};
endmodule
`default_nettype wire
