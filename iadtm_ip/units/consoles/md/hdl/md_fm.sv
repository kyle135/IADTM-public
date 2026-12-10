//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_fm.sv
//  Module:      md_fm
//  Description:
//      The YM2612's FM, channel 6 DAC and output stage (Gate 8): six channels of four
//      operators, one stereo sample each FM sample (i_sample, 144 YM2612 clocks or 1,008
//      master clocks, 53.3 kHz). It is ng_fm (the YM2610's four channels) with the
//      YM2612's six channels and its 9-bit output: one operator at a time in 9 master
//      clocks, 236 in all, so i_sample must be at least 237 master clocks apart.
//
//      Channels 0-5 here are the chip's 1-6: port A (part I) register offsets 0-2, then
//      port B (part II) offsets 0-2. Operators 1-4 of a channel are its register slots
//      S1 (+0), S2 (+8), S3 (+4) and S4 (+12).
//
//        Register     Port  Bits
//        $22          A     D3 LFO on, D2-D0 LFO rate
//        $28          A     D7-D4 key on operators 4-1, D2 port, D1-D0 offset (3: none)
//        $2A          A     DAC data, unsigned ($80 is zero)
//        $2B          A     D7: channel 6 plays the DAC
//        $2C          A     D3: the DAC's ninth, lowest bit (the test bits are ignored)
//        $30-$3F      A, B  D6-D4 detune, D3-D0 multiple
//        $40-$4F            D6-D0 total level TL
//        $50-$5F            D7-D6 key scale KS, D4-D0 attack rate AR
//        $60-$6F            D7 AM on, D4-D0 decay rate DR
//        $70-$7F            D4-D0 sustain rate SR
//        $80-$8F            D7-D4 sustain level SL, D3-D0 release rate RR
//        $90-$9F            D3 SSG-EG on, D2-D0 SSG-EG mode
//        $A0-$A2      A, B  FNUM bits 7-0; the write also loads D5-D0 of the latch
//        $A4-$A6      A, B  to the latch only (block D5-D3, FNUM bits 10-8)
//        $A8-$AA      A     channel 3's multi-frequency FNUM for operators 3, 1 and 2,
//        $AC-$AE      A, B  with their own latch, as $A0/$A4
//        $B0-$B2      A, B  D5-D3 feedback, D2-D0 algorithm
//        $B4-$B6      A, B  D7 left, D6 right, D5-D4 AMS, D2-D0 PMS (reset: $C0)
//        i_mode             $27 D7-D6: 1 multi-frequency, 2 CSM (multi-frequency too)
//      Both latches are shared by every channel and both ports; offset 3 is ignored.
//
//      Each sample the LFO, envelopes, SSG-EG, phases, feedback and operators go exactly
//      as ng_fm's header describes, with channel 3 in the place of its channel 1 for
//      multi-frequency and CSM. The output stage is the YM2612's:
//        - A channel is operator 4 >> 5, then plus operators 1, 2 and 3 >> 5 where the
//          algorithm has them, limited to -257..256 after each addition.
//        - With $2B D7 set, channel 6 is the 9-bit DAC value instead. Its operators
//          still run.
//        - A side whose pan bit is clear gets 0 from the channel. Then every channel, on
//          both sides, has the DAC's step at zero added: +4 from 0 up, -3 below.
//        - o_l and o_r are the six channels' sum S x 4096 / 195, truncated toward 0:
//          +-32,768 at most, +504 in silence.
//
//      This is the behavior of ymfm's ym2612 (BSD-3-Clause); `make fm_ref_check` compares
//      the two sample by sample. The chip sends the six channels to its DAC in turn; as
//      in ymfm, their average stands for that. A 9-bit DAC would end at -256 and 255, as
//      Nuked-OPN2 has it: ymfm's limits are one step wider at each end.
//
//  Date:        2026-12-09
//---------------------------------------------------------------------------------------
`default_nettype none
module md_fm
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_sample,             // Pulse: an FM sample starts
    //------------------------------------------//---------------------------------------
    // Registers                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Data write pulse
    input  wire           i_port,               // 0 port A, 1 port B
    input  wire  [ 7:0]   i_adr,                // Register
    input  wire  [ 7:0]   i_dat,                // Data
    input  wire  [ 1:0]   i_mode,               // $27 D7-D6
    input  wire           i_csm,                // Timer A overflow, with i_sample
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tick,               // Pulse: a new sample below
    output logic signed [16:0] o_l,             // Left
    output logic signed [16:0] o_r              // Right
);

    `include "ng_fm_tables.svh"

    //-----------------------------------------------------------------------------------
    //  Local parameters and tables
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] ST_ATT = 2'd0;
    localparam logic [1:0] ST_DEC = 2'd1;
    localparam logic [1:0] ST_SUS = 2'd2;
    localparam logic [1:0] ST_REL = 2'd3;
    localparam integer     CH     = 6;          // Channels
    localparam integer     OPS    = 4 * CH;     // Operators
    localparam logic [2:0] CH_MF  = 3'd2;       // The multi-frequency and CSM channel
    localparam logic [2:0] CH_DAC = 3'd5;       // The channel the DAC replaces

    typedef enum logic [3:0] {
        S_IDLE = 4'd0,                          // Waiting for i_sample
        S_CH   = 4'd1,                          // Feedback delay of channel r_k
        S_O1   = 4'd2,                          // Operator: block and FNUM; read state
        S_O2   = 4'd3,                          // Key code, rates, detune, PM
        S_O3   = 4'd4,                          // Phase step; key on and off
        S_O4   = 4'd5,                          // SSG-EG
        S_O5   = 4'd6,                          // Envelope
        S_O6   = 4'd7,                          // Phase; output attenuation
        S_O7   = 4'd8,                          // Write back; sine index
        S_O8   = 4'd9,                          // Log-sine
        S_O9   = 4'd10,                         // Exponent: the operator's output
        S_CHO  = 4'd11,                         // Channel output
        S_ACC  = 4'd12,                         // Pan, zero step and sum
        S_OUT  = 4'd13                          // Sample output
    } state_t;

    // Envelope step patterns: eight 4-bit steps per rate, step 0 in the low nibble.
    function automatic logic [3:0] eg_inc(input logic [5:0] rate, input logic [2:0] idx);
        logic [31:0] w;
        if (rate < 6'd2)       w = 32'h00000000;
        else if (rate < 6'd6)  w = 32'h10101010;
        else if (rate < 6'd8)  w = 32'h11101110;
        else if (rate < 6'd48) begin
            case (rate[1:0])
                2'd0:    w = 32'h10101010;
                2'd1:    w = 32'h10111010;
                2'd2:    w = 32'h11101110;
                default: w = 32'h11111110;
            endcase
        end
        else begin
            case (rate)
                6'd48: w = 32'h11111111;  6'd49: w = 32'h21112111;
                6'd50: w = 32'h21212121;  6'd51: w = 32'h22212221;
                6'd52: w = 32'h22222222;  6'd53: w = 32'h42224222;
                6'd54: w = 32'h42424242;  6'd55: w = 32'h44424442;
                6'd56: w = 32'h44444444;  6'd57: w = 32'h84448444;
                6'd58: w = 32'h84848484;  6'd59: w = 32'h88848884;
                default: w = 32'h88888888;
            endcase
        end
        eg_inc = w[{idx, 2'b00} +: 4];
    endfunction

    // Detune magnitude by key code and detune D1-D0 (0 gives 0).
    function automatic logic [4:0] fm_dt(input logic [4:0] kc, input logic [1:0] dt);
        logic [14:0] w;                         // {dt 3, dt 2, dt 1}
        case (kc)
            5'd0, 5'd1, 5'd2, 5'd3: w = {5'd2, 5'd1, 5'd0};
            5'd4:  w = {5'd2,  5'd2,  5'd1};
            5'd5, 5'd6, 5'd7: w = {5'd3, 5'd2, 5'd1};
            5'd8:  w = {5'd4,  5'd2,  5'd1};
            5'd9, 5'd10: w = {5'd4, 5'd3, 5'd1};
            5'd11: w = {5'd5,  5'd3,  5'd1};
            5'd12: w = {5'd5,  5'd4,  5'd2};
            5'd13, 5'd14: w = {5'd6, 5'd4, 5'd2};
            5'd15: w = {5'd7,  5'd5,  5'd2};
            5'd16: w = {5'd8,  5'd5,  5'd2};
            5'd17: w = {5'd8,  5'd6,  5'd3};
            5'd18: w = {5'd9,  5'd6,  5'd3};
            5'd19: w = {5'd10, 5'd7,  5'd3};
            5'd20: w = {5'd11, 5'd8,  5'd4};
            5'd21: w = {5'd12, 5'd8,  5'd4};
            5'd22: w = {5'd13, 5'd9,  5'd4};
            5'd23: w = {5'd14, 5'd10, 5'd5};
            5'd24: w = {5'd16, 5'd11, 5'd5};
            5'd25: w = {5'd17, 5'd12, 5'd6};
            5'd26: w = {5'd19, 5'd13, 5'd6};
            5'd27: w = {5'd20, 5'd14, 5'd7};
            default: w = {5'd22, 5'd16, 5'd8};
        endcase
        case (dt)
            2'd0:    fm_dt = 5'd0;
            2'd1:    fm_dt = w[4:0];
            2'd2:    fm_dt = w[9:5];
            default: fm_dt = w[14:10];
        endcase
    endfunction

    // LFO PM: two right shifts of FNUM's top 7 bits, {high, low}, by PMS and |PM|.
    function automatic logic [7:0] pm_shift(input logic [2:0] pms, input logic [2:0] mag);
        logic [63:0] w;                         // entry for |PM| = m at bits 8m+7..8m
        case (pms)
            3'd0:    w = 64'h7777777777777777;
            3'd1:    w = 64'h7272727277777777;
            3'd2:    w = 64'h1717727272777777;
            3'd3:    w = 64'h1212171772727777;
            3'd4:    w = 64'h0712171717727777;
            default: w = 64'h0102070712177777;
        endcase
        pm_shift = w[{mag, 3'b000} +: 8];
    endfunction

    function automatic logic [6:0] lfo_max(input logic [2:0] rate);
        case (rate)
            3'd0: lfo_max = 7'd109;  3'd1: lfo_max = 7'd78;
            3'd2: lfo_max = 7'd72;   3'd3: lfo_max = 7'd68;
            3'd4: lfo_max = 7'd63;   3'd5: lfo_max = 7'd45;
            3'd6: lfo_max = 7'd9;    default: lfo_max = 7'd6;
        endcase
    endfunction

    // Modulation source of operator i (1-3) in an algorithm: 0 none, 1-3 that
    // operator's output, 5 O1 + O2, 6 O1 + O3, 7 O2 + O3.
    function automatic logic [2:0] alg_src(input logic [2:0] alg, input logic [1:0] i);
        logic [8:0] w;                          // {op 4, op 3, op 2}
        case (alg)
            3'd0: w = {3'd3, 3'd2, 3'd1};
            3'd1: w = {3'd3, 3'd5, 3'd0};
            3'd2: w = {3'd6, 3'd2, 3'd0};
            3'd3: w = {3'd7, 3'd0, 3'd1};
            3'd4: w = {3'd3, 3'd0, 3'd1};
            3'd5: w = {3'd1, 3'd1, 3'd1};
            3'd6: w = {3'd0, 3'd0, 3'd1};
            default: w = 9'd0;
        endcase
        case (i)
            2'd1:    alg_src = w[2:0];
            2'd2:    alg_src = w[5:3];
            default: alg_src = w[8:6];
        endcase
    endfunction

    // Operators 1-3 that join operator 4 at the output, {O3, O2, O1}.
    function automatic logic [2:0] alg_out(input logic [2:0] alg);
        case (alg)
            3'd4:    alg_out = 3'b010;
            3'd5:    alg_out = 3'b110;
            3'd6:    alg_out = 3'b110;
            3'd7:    alg_out = 3'b111;
            default: alg_out = 3'b000;
        endcase
    endfunction

    // A channel's range.
    function automatic logic signed [10:0] limit(input logic signed [10:0] v);
        if (v > 11'sd256)       limit = 11'sd256;
        else if (v < -11'sd257) limit = -11'sd257;
        else                    limit = v;
    endfunction

    // The DAC's step at zero.
    function automatic logic signed [10:0] zero_step(input logic signed [10:0] v);
        zero_step = v[10] ? v - 11'sd3 : v + 11'sd4;
    endfunction

    // v x 4096 / 195, truncated toward 0; exact for |v| <= 1,560 (5,506,369 / 2^18).
    function automatic logic signed [16:0] scale(input logic signed [11:0] v);
        logic [11:0] mag;
        /* verilator lint_off UNUSEDSIGNAL */
        logic [34:0] prod;                      // Bits 17-0 are the fraction
        /* verilator lint_on UNUSEDSIGNAL */
        mag   = v[11] ? -v : v;
        prod  = 35'(mag) * 35'd5506369;
        scale = v[11] ? -$signed({1'b0, 16'(prod >> 18)}) : $signed({1'b0, 16'(prod >> 18)});
    endfunction

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registers, by operator n = {channel, operator - 1} or by channel
    logic [ 6:0]  r_dtmul [OPS];                 // $30: detune, multiple
    logic [ 6:0]  r_tl    [OPS];                 // $40
    logic [ 7:0]  r_ksar  [OPS];                 // $50 (D5 unused)
    logic [ 5:0]  r_amdr  [OPS];                 // $60: {AM, DR}
    logic [ 4:0]  r_sr    [OPS];                 // $70
    logic [ 7:0]  r_slrr  [OPS];                 // $80
    logic [ 3:0]  r_ssg   [OPS];                 // $90
    logic [ 7:0]  r_flo   [CH];                  // $A0-$A2
    logic [ 5:0]  r_fhi   [CH];                  // From the latch
    logic [ 5:0]  r_fbalg [CH];                  // $B0-$B2
    logic [ 7:0]  r_pan   [CH];                  // $B4-$B6
    logic [ 7:0]  r_mlo   [3];                  // $A8-$AA
    logic [ 5:0]  r_mhi   [3];
    logic [ 5:0]  r_lat;                        // $A4-$A6 latch
    logic [ 5:0]  r_lat_m;                      // $AC-$AE latch
    logic [ 3:0]  r_lfo;                        // $22
    logic [ 8:0]  r_dac;                        // $2A and $2C: signed DAC value
    logic         r_dac_en;                     // $2B
    logic [OPS-1:0] r_kon;                      // $28 key bits

    // Operator and channel state
    logic [19:0]  r_ph    [OPS];                 // Phase
    logic [ 9:0]  r_att   [OPS];                 // Envelope attenuation
    logic [ 1:0]  r_st    [OPS];                 // Envelope state
    logic [OPS-1:0] r_inv;                      // SSG-EG inversion
    logic [OPS-1:0] r_key;                      // Key state
    logic [OPS-1:0] r_kcsm;                      // CSM key-on, this sample
    logic signed [13:0] r_fb0  [CH];             // Operator 1's outputs, two back
    logic signed [13:0] r_fb1  [CH];             //   and one back
    logic signed [13:0] r_fbin [CH];             //   and the newest

    // Global
    logic [ 1:0]  r_eg_sub;                     // Samples since the envelope tick
    logic [13:0]  r_eg_cnt;                     // Envelope counter
    logic         r_eg_tick;                    // This sample clocks the envelopes
    logic [14:0]  r_lfo_cnt;
    logic [ 5:0]  r_am;                         // LFO AM, 0-63
    logic [ 2:0]  r_pm_mag;                     // LFO PM magnitude
    logic         r_pm_neg;                     //   and sign

    // Sequencer
    state_t       r_state;
    logic [ 2:0]  r_k;                          // Channel
    logic [ 1:0]  r_i;                          // Operator - 1
    logic [13:0]  q_bf;                         // Block and FNUM
    logic [ 5:0]  q_rate [4];                   // Rates by state
    logic [ 9:0]  q_sus;                        // Sustain level
    logic signed [5:0] q_dt;                    // Detune
    logic [11:0]  q_fnum;                       // FNUM x 2 with PM
    logic [19:0]  q_step;                       // Phase step, low 20 bits
    logic [19:0]  w_ph;                         // Working state of operator n
    logic [ 9:0]  w_att;
    logic [ 1:0]  w_st;
    logic         w_inv;
    logic         w_key;
    logic [ 9:0]  q_env;                        // Output attenuation
    logic         q_quiet;                      // Attenuation above $380
    logic [ 9:0]  q_idx;                        // Sine index
    logic [11:0]  q_sa;                         // Log-sine
    logic         q_neg;
    logic signed [13:0] r_o [3];                // Outputs of operators 1-3
    logic signed [13:0] r_o4;                   //   and 4
    logic signed [10:0] q_res;                  // Channel output
    logic signed [11:0] r_acc_l;                // Sum of the channels so far
    logic signed [11:0] r_acc_r;
    logic signed [16:0] r_l;
    logic signed [16:0] r_r;
    logic         r_tick;

    // Combinational signals
    logic [ 1:0]  c_off;                        // Write: register offset
    logic [ 2:0]  c_wk;                         // Write: channel
    logic         c_wch;                        // Write: a channel here
    logic [ 4:0]  c_wn;                         // Write: operator
    logic [ 4:0]  c_n;                          // Sequencer's operator
    logic [14:0]  c_lfo_cnt;
    logic [13:0]  c_bf;
    logic [ 4:0]  c_kc;
    logic [ 4:0]  c_ksr;
    logic [ 5:0]  c_rate [4];
    logic [ 3:0]  c_sl;
    logic [ 4:0]  c_dtm;
    logic [ 7:0]  c_pmsh;
    logic [ 9:0]  c_adj;
    logic [11:0]  c_fnum;
    logic [18:0]  c_blk;
    logic [16:0]  c_step17;
    logic [ 4:0]  c_mul;
    logic [21:0]  c_prod;
    logic [ 3:0]  c_ssg;
    // Key, SSG-EG and envelope next states
    logic [19:0]  k_ph;   logic [9:0] k_att;  logic [1:0] k_st;  logic k_inv;  logic k_key;
    logic [19:0]  g_ph;   logic [9:0] g_att;  logic [1:0] g_st;  logic g_inv;
    logic [ 9:0]  e_att;  logic [1:0] e_st;
    logic [ 1:0]  e_st1;
    logic [ 5:0]  e_rate;
    logic [13:0]  e_wide;                       // Counter << rate / 4, low 14 bits
    logic [ 2:0]  e_idx;
    logic [ 3:0]  e_inc;
    logic [14:0]  e_prod;
    logic [10:0]  e_sum;
    logic [ 6:0]  c_am_off;
    logic [11:0]  c_env;
    logic signed [14:0] c_src;
    /* verilator lint_off UNUSEDSIGNAL */
    logic signed [14:0] c_mod;                  // Only bits 9-0 reach the index
    /* verilator lint_on UNUSEDSIGNAL */
    logic [12:0]  c_x;
    logic [12:0]  c_v;
    logic [ 2:0]  c_aout;                       // Operators 1-3 at the output
    logic signed [10:0] c_res;                  // Channel output, 10 bits used
    logic signed [10:0] c_out_l, c_out_r;       //   with the pan and the zero step

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_off = i_adr[1:0];
    assign c_wk  = i_port ? 3'd3 + {1'b0, c_off} : {1'b0, c_off};
    assign c_wch = (c_off != 2'd3);
    assign c_wn  = {c_wk, i_adr[2], i_adr[3]};
    assign c_n   = {r_k, r_i};

    // LFO step, as of the sample that starts now
    assign c_lfo_cnt = (r_lfo_cnt[7:0] >= {1'b0, lfo_max(r_lfo[2:0])})
                     ? {r_lfo_cnt[14:8] + 7'd1, 8'd2} : r_lfo_cnt + 15'd1;

    // Block and FNUM of operator n (multi-frequency for channel 3's operators 1-3)
    always_comb begin : BLOCK_FNUM
        if ((r_k == CH_MF) && (i_mode != 2'd0) && (r_i != 2'd3)) begin
            case (r_i)
                2'd0:    c_bf = {r_mhi[1], r_mlo[1]};
                2'd1:    c_bf = {r_mhi[2], r_mlo[2]};
                default: c_bf = {r_mhi[0], r_mlo[0]};
            endcase
        end
        else
            c_bf = {r_fhi[r_k], r_flo[r_k]};
    end : BLOCK_FNUM

    // Key code, rates, sustain level, detune and PM, from q_bf
    always_comb begin : RATES
        c_kc  = {q_bf[13:10], (q_bf[10:7] == 4'd7) || (q_bf[10:7] >= 4'd9)};
        c_ksr = c_kc >> (~r_ksar[c_n][7:6]);
        c_rate[0] = (r_ksar[c_n][4:0] == 5'd0) ? 6'd0
                  : (7'({r_ksar[c_n][4:0], 1'b0}) + 7'(c_ksr) > 7'd63) ? 6'd63
                  : 6'({r_ksar[c_n][4:0], 1'b0} + 6'(c_ksr));
        c_rate[1] = (r_amdr[c_n][4:0] == 5'd0) ? 6'd0
                  : (7'({r_amdr[c_n][4:0], 1'b0}) + 7'(c_ksr) > 7'd63) ? 6'd63
                  : 6'({r_amdr[c_n][4:0], 1'b0} + 6'(c_ksr));
        c_rate[2] = (r_sr[c_n] == 5'd0) ? 6'd0
                  : (7'({r_sr[c_n], 1'b0}) + 7'(c_ksr) > 7'd63) ? 6'd63
                  : 6'({r_sr[c_n], 1'b0} + 6'(c_ksr));
        c_rate[3] = (7'({r_slrr[c_n][3:0], 2'b10}) + 7'(c_ksr) > 7'd63) ? 6'd63
                  : 6'({r_slrr[c_n][3:0], 2'b10} + 6'(c_ksr));
        c_sl  = r_slrr[c_n][7:4];
        c_dtm = fm_dt(c_kc, r_dtmul[c_n][5:4]);
        c_pmsh = pm_shift(r_pan[r_k][2:0], r_pm_mag);
        c_adj = 10'(q_bf[10:4] >> c_pmsh[3:0]) + 10'(q_bf[10:4] >> c_pmsh[7:4]);
        if (r_pan[r_k][2:0] > 3'd5) c_adj = c_adj << (r_pan[r_k][2:0] - 3'd5);
        c_adj = c_adj >> 2;
        if (r_pan[r_k][2:0] == 3'd0)
            c_fnum = {q_bf[10:0], 1'b0};
        else if (r_pm_neg)
            c_fnum = {q_bf[10:0], 1'b0} - 12'(c_adj);
        else
            c_fnum = {q_bf[10:0], 1'b0} + 12'(c_adj);
    end : RATES

    // Phase step from q_fnum, the block, q_dt and the multiple
    always_comb begin : PHASE_STEP
        c_blk    = 19'(q_fnum) << q_bf[13:11];
        c_step17 = 17'(c_blk >> 2) + 17'($signed(q_dt));
        c_mul    = (r_dtmul[c_n][3:0] == 4'd0) ? 5'd1 : {r_dtmul[c_n][3:0], 1'b0};
        c_prod   = 22'(c_step17) * 22'(c_mul);
    end : PHASE_STEP

    assign c_ssg = r_ssg[c_n];

    // Key on and off
    always_comb begin : KEY
        k_ph = w_ph;  k_att = w_att;  k_st = w_st;  k_inv = w_inv;  k_key = w_key;
        if ((r_kon[c_n] | r_kcsm[c_n]) != w_key) begin
            k_key = r_kon[c_n] | r_kcsm[c_n];
            if (k_key) begin
                if (w_st != ST_ATT) begin
                    k_st  = ST_ATT;
                    k_inv = c_ssg[3] & c_ssg[2];
                    k_ph  = 20'd0;
                    if (q_rate[0] >= 6'd62) k_att = 10'd0;
                end
            end
            else if (w_st != ST_REL) begin
                k_st = ST_REL;
                if (w_inv) begin
                    k_att = 10'h200 - w_att;
                    k_inv = 1'b0;
                end
            end
        end
    end : KEY

    // SSG-EG
    always_comb begin : SSG_EG
        g_ph = w_ph;  g_att = w_att;  g_st = w_st;  g_inv = w_inv;
        if (!c_ssg[3])
            g_inv = 1'b0;
        else if (w_att[9]) begin
            if (c_ssg[0]) begin
                g_inv = c_ssg[2] ^ c_ssg[1];
                if (w_st != ST_ATT) g_att = g_inv ? 10'h200 : 10'h3FF;
            end
            else begin
                g_inv = w_inv ^ c_ssg[1];
                if ((w_st == ST_DEC) || (w_st == ST_SUS)) begin
                    g_st = ST_ATT;
                    if (q_rate[0] >= 6'd62) g_att = 10'd0;
                end
                if (!c_ssg[1]) g_ph = 20'd0;
            end
            if (g_st == ST_REL) g_att = 10'h3FF;
        end
    end : SSG_EG

    // Envelope
    always_comb begin : ENVELOPE
        e_st1 = w_st;
        if ((e_st1 == ST_ATT) && (w_att == 10'd0)) e_st1 = ST_DEC;
        if ((e_st1 == ST_DEC) && (w_att >= q_sus)) e_st1 = ST_SUS;
        e_rate = q_rate[e_st1];
        e_wide = r_eg_cnt << e_rate[5:2];
        e_idx  = (e_rate[5:2] <= 4'd11) ? e_wide[13:11] : r_eg_cnt[2:0];
        e_inc  = eg_inc(e_rate, e_idx);
        e_prod = 15'(11'(w_att) + 11'd1) * 15'(e_inc) + 15'd15;
        e_sum  = 11'(w_att);
        if (!c_ssg[3])                e_sum = 11'(w_att) + 11'(e_inc);
        else if (w_att < 10'h200)     e_sum = 11'(w_att) + 11'({e_inc, 2'b00});
        e_st  = e_st1;
        e_att = w_att;
        if (e_wide[10:0] == 11'd0) begin
            if (e_st1 == ST_ATT) begin
                if (e_rate < 6'd62) e_att = w_att - 10'(e_prod >> 4);
            end
            else
                e_att = e_sum[10] ? 10'h3FF : e_sum[9:0];
        end
    end : ENVELOPE

    // Output attenuation
    always_comb begin : ATTENUATION
        case (r_pan[r_k][5:4])
            2'd0:    c_am_off = 7'd0;
            2'd1:    c_am_off = 7'({r_am, 1'b0} >> 3);
            2'd2:    c_am_off = 7'({r_am, 1'b0} >> 1);
            default: c_am_off = {r_am, 1'b0};
        endcase
        c_env = 12'(w_inv ? 10'(10'h200 - w_att) : w_att)
              + (r_amdr[c_n][5] ? 12'(c_am_off) : 12'd0)
              + 12'({r_tl[c_n], 3'b000});
    end : ATTENUATION

    // Modulation of operator n
    always_comb begin : MODULATION
        case (alg_src(r_fbalg[r_k][2:0], r_i))
            3'd1:    c_src = 15'(r_o[0]);
            3'd2:    c_src = 15'(r_o[1]);
            3'd3:    c_src = 15'(r_o[2]);
            3'd5:    c_src = 15'(r_o[0]) + 15'(r_o[1]);
            3'd6:    c_src = 15'(r_o[0]) + 15'(r_o[2]);
            3'd7:    c_src = 15'(r_o[1]) + 15'(r_o[2]);
            default: c_src = 15'sd0;
        endcase
        if (r_i != 2'd0)
            c_mod = c_src >>> 1;
        else if (r_fbalg[r_k][5:3] == 3'd0)
            c_mod = 15'sd0;
        else
            c_mod = (15'(r_fb0[r_k]) + 15'(r_fb1[r_k])) >>> (4'd10 - {1'b0, r_fbalg[r_k][5:3]});
    end : MODULATION

    // Exponent: 13-bit magnitude of the operator's output
    assign c_x = 13'(q_sa) + {1'b0, q_env, 2'b00};
    assign c_v = {1'b1, fm_exp(~c_x[7:0]), 2'b00} >> c_x[12:8];

    // Channel output: operators at 9 bits, limited after each addition, or the DAC
    always_comb begin : CHANNEL
        c_aout = alg_out(r_fbalg[r_k][2:0]);
        c_res  = 11'(r_o4 >>> 5);
        if (c_aout[0]) c_res = limit(c_res + 11'(r_o[0] >>> 5));
        if (c_aout[1]) c_res = limit(c_res + 11'(r_o[1] >>> 5));
        if (c_aout[2]) c_res = limit(c_res + 11'(r_o[2] >>> 5));
        if ((r_k == CH_DAC) && r_dac_en) c_res = 11'($signed(r_dac));
        c_out_l = zero_step(r_pan[r_k][7] ? q_res : 11'sd0);
        c_out_r = zero_step(r_pan[r_k][6] ? q_res : 11'sd0);
    end : CHANNEL

    assign o_tick = r_tick;
    assign o_l    = r_l;
    assign o_r    = r_r;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            for (int n = 0; n < OPS; n++) begin
                r_dtmul[n] <= '0;  r_tl[n] <= '0;  r_ksar[n] <= '0;  r_amdr[n] <= '0;
                r_sr[n] <= '0;  r_slrr[n] <= '0;  r_ssg[n] <= '0;
            end
            for (int k = 0; k < CH; k++) begin
                r_flo[k] <= '0;  r_fhi[k] <= '0;  r_fbalg[k] <= '0;  r_pan[k] <= 8'hC0;
            end
            for (int m = 0; m < 3; m++) begin
                r_mlo[m] <= '0;  r_mhi[m] <= '0;
            end
            r_lat   <= '0;
            r_lat_m <= '0;
            r_lfo    <= '0;
            r_dac    <= '0;
            r_dac_en <= 1'b0;
            r_kon   <= '0;
        end
        else if (i_wr) begin
            if (!i_port && (i_adr == 8'h22)) r_lfo <= i_dat[3:0];
            if (!i_port && (i_adr == 8'h28) && (i_dat[1:0] != 2'd3))
                for (int i = 0; i < 4; i++)
                    r_kon[{(i_dat[2] ? 3'd3 : 3'd0) + {1'b0, i_dat[1:0]}, 2'(i)}] <= i_dat[4 + i];
            if (!i_port && (i_adr == 8'h2A)) r_dac[8:1] <= {!i_dat[7], i_dat[6:0]};
            if (!i_port && (i_adr == 8'h2B)) r_dac_en   <= i_dat[7];
            if (!i_port && (i_adr == 8'h2C)) r_dac[0]   <= i_dat[3];
            if ((i_adr >= 8'h30) && (i_adr <= 8'h9F) && c_wch) begin
                case (i_adr[7:4])
                    4'h3:    r_dtmul[c_wn] <= i_dat[6:0];
                    4'h4:    r_tl[c_wn]    <= i_dat[6:0];
                    4'h5:    r_ksar[c_wn]  <= i_dat;
                    4'h6:    r_amdr[c_wn]  <= {i_dat[7], i_dat[4:0]};
                    4'h7:    r_sr[c_wn]    <= i_dat[4:0];
                    4'h8:    r_slrr[c_wn]  <= i_dat;
                    default: r_ssg[c_wn]   <= i_dat[3:0];
                endcase
            end
            if ((i_adr[7:4] == 4'hA) && (c_off != 2'd3)) begin
                if (!i_adr[3]) begin
                    if (i_adr[2])
                        r_lat <= i_dat[5:0];
                    else if (c_wch) begin
                        r_flo[c_wk] <= i_dat;
                        r_fhi[c_wk] <= r_lat;
                    end
                end
                else begin
                    if (i_adr[2])
                        r_lat_m <= i_dat[5:0];
                    else if (!i_port) begin
                        r_mlo[c_off] <= i_dat;
                        r_mhi[c_off] <= r_lat_m;
                    end
                end
            end
            if ((i_adr[7:2] == 6'b101100) && c_wch) r_fbalg[c_wk] <= i_dat[5:0];
            if ((i_adr[7:2] == 6'b101101) && c_wch) r_pan[c_wk]   <= i_dat;
        end
    end : REGISTERS

    always_ff @(posedge i_clk) begin : SEQUENCER
        if (!i_rst_n) begin
            for (int n = 0; n < OPS; n++) begin
                r_ph[n]  <= '0;
                r_att[n] <= 10'h3FF;
                r_st[n]  <= ST_REL;
            end
            for (int k = 0; k < CH; k++) begin
                r_fb0[k] <= '0;  r_fb1[k] <= '0;  r_fbin[k] <= '0;
            end
            for (int j = 0; j < 3; j++) r_o[j] <= '0;
            for (int s = 0; s < 4; s++) q_rate[s] <= '0;
            r_inv     <= '0;
            r_key     <= '0;
            r_kcsm    <= '0;
            r_eg_sub  <= '0;
            r_eg_cnt  <= '0;
            r_eg_tick <= 1'b0;
            r_lfo_cnt <= '0;
            r_am      <= '0;
            r_pm_mag  <= '0;
            r_pm_neg  <= 1'b0;
            r_state   <= S_IDLE;
            r_k       <= '0;
            r_i       <= '0;
            q_bf      <= '0;
            q_sus     <= '0;
            q_dt      <= '0;
            q_fnum    <= '0;
            q_step    <= '0;
            w_ph      <= '0;
            w_att     <= '0;
            w_st      <= '0;
            w_inv     <= 1'b0;
            w_key     <= 1'b0;
            q_env     <= '0;
            q_quiet   <= 1'b0;
            q_idx     <= '0;
            q_sa      <= '0;
            q_neg     <= 1'b0;
            r_o4      <= '0;
            q_res     <= '0;
            r_acc_l   <= '0;
            r_acc_r   <= '0;
            r_l       <= '0;
            r_r       <= '0;
            r_tick    <= 1'b0;
        end
        else begin
            r_tick <= 1'b0;
            case (r_state)
                S_IDLE: if (i_sample) begin
                    if (i_csm && (i_mode == 2'd2)) r_kcsm[{CH_MF, 2'b00} +: 4] <= 4'hF;
                    r_eg_sub  <= (r_eg_sub == 2'd2) ? 2'd0 : r_eg_sub + 2'd1;
                    r_eg_tick <= (r_eg_sub == 2'd2);
                    if (r_eg_sub == 2'd2) r_eg_cnt <= r_eg_cnt + 14'd1;
                    if (!r_lfo[3]) begin
                        r_lfo_cnt <= '0;
                        r_am      <= 6'h3F;
                        r_pm_mag  <= 3'd0;
                        r_pm_neg  <= 1'b0;
                    end
                    else begin
                        r_lfo_cnt <= c_lfo_cnt;
                        r_am      <= c_lfo_cnt[13:8] ^ {6{!c_lfo_cnt[14]}};
                        r_pm_mag  <= c_lfo_cnt[12:10] ^ {3{c_lfo_cnt[13]}};
                        r_pm_neg  <= c_lfo_cnt[14];
                    end
                    r_k     <= 3'd0;
                    r_acc_l <= '0;
                    r_acc_r <= '0;
                    r_state <= S_CH;
                end
                S_CH: begin
                    r_fb0[r_k] <= r_fb1[r_k];
                    r_fb1[r_k] <= r_fbin[r_k];
                    r_i        <= 2'd0;
                    r_state    <= S_O1;
                end
                S_O1: begin
                    q_bf    <= c_bf;
                    w_ph    <= r_ph[c_n];
                    w_att   <= r_att[c_n];
                    w_st    <= r_st[c_n];
                    w_inv   <= r_inv[c_n];
                    w_key   <= r_key[c_n];
                    r_state <= S_O2;
                end
                S_O2: begin
                    for (int s = 0; s < 4; s++) q_rate[s] <= c_rate[s];
                    q_sus   <= {((c_sl == 4'd15) ? 5'd31 : {1'b0, c_sl}), 5'd0};
                    q_dt    <= r_dtmul[c_n][6] ? -$signed({1'b0, c_dtm}) : $signed({1'b0, c_dtm});
                    q_fnum  <= c_fnum;
                    r_state <= S_O3;
                end
                S_O3: begin
                    q_step  <= 20'(c_prod >> 1);
                    w_ph    <= k_ph;
                    w_att   <= k_att;
                    w_st    <= k_st;
                    w_inv   <= k_inv;
                    w_key   <= k_key;
                    r_kcsm[c_n] <= 1'b0;
                    r_state <= S_O4;
                end
                S_O4: begin
                    w_ph    <= g_ph;
                    w_att   <= g_att;
                    w_st    <= g_st;
                    w_inv   <= g_inv;
                    r_state <= S_O5;
                end
                S_O5: begin
                    if (r_eg_tick) begin
                        w_att <= e_att;
                        w_st  <= e_st;
                    end
                    r_state <= S_O6;
                end
                S_O6: begin
                    w_ph    <= w_ph + q_step;
                    q_env   <= (c_env > 12'h3FF) ? 10'h3FF : c_env[9:0];
                    q_quiet <= (w_att > 10'h380);
                    r_state <= S_O7;
                end
                S_O7: begin
                    r_ph[c_n]  <= w_ph;
                    r_att[c_n] <= w_att;
                    r_st[c_n]  <= w_st;
                    r_inv[c_n] <= w_inv;
                    r_key[c_n] <= w_key;
                    q_idx      <= w_ph[19:10] + c_mod[9:0];
                    r_state    <= S_O8;
                end
                S_O8: begin
                    q_sa    <= fm_logsin(q_idx[8] ? ~q_idx[7:0] : q_idx[7:0]);
                    q_neg   <= q_idx[9];
                    r_state <= S_O9;
                end
                S_O9: begin
                    if (r_i == 2'd3)
                        r_o4 <= q_quiet ? 14'sd0 : q_neg ? -$signed({1'b0, c_v}) : $signed({1'b0, c_v});
                    else
                        r_o[r_i] <= q_quiet ? 14'sd0 : q_neg ? -$signed({1'b0, c_v}) : $signed({1'b0, c_v});
                    r_i     <= r_i + 2'd1;
                    r_state <= (r_i == 2'd3) ? S_CHO : S_O1;
                end
                S_CHO: begin
                    r_fbin[r_k] <= r_o[0];
                    q_res       <= c_res;
                    r_state     <= S_ACC;
                end
                S_ACC: begin
                    r_acc_l <= r_acc_l + 12'(c_out_l);
                    r_acc_r <= r_acc_r + 12'(c_out_r);
                    r_k     <= r_k + 3'd1;
                    r_state <= (r_k == 3'(CH - 1)) ? S_OUT : S_CH;
                end
                default: begin                  // S_OUT
                    r_l     <= scale(r_acc_l);
                    r_r     <= scale(r_acc_r);
                    r_tick  <= 1'b1;
                    r_state <= S_IDLE;
                end
            endcase
        end
    end : SEQUENCER

endmodule : md_fm
`default_nettype wire
