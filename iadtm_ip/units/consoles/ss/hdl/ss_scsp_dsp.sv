//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scsp_dsp.sv
//  Module:      ss_scsp_dsp
//  Description:
//      The SCSP's effect DSP (Gate 7 step 5, doc/SS_GATE7.md; Sega's SCSP User's Manual
//      4.3 and chapter 5, figure 5.1, and the SCSP/DSP Assembler User's Manual). It
//      computes what sw/tools/scsp_ref.py's Dsp computes, run for run.
//
//      Once a sample (i_start, from the slot engine after its mix) it runs the 128
//      steps of MPRO on that sample's MIXS and EXTS. Each step reads its operands
//      (INPUTS from MEMS, MIXS or EXTS by IRA; TEMP at TRA; X by XSEL, Y by YSEL from
//      FRC_REG, COEF, or YREG's two views; B by BSEL, ZERO and NEGB), multiplies X by Y
//      (24 x 13 bits, the product's top 25 bits) and adds B into the 26-bit SFT_REG,
//      reads and writes sound RAM if MRD / MWT ask (an address of MADRS, ADRS_REG, NXADR
//      and MDEC_CT inside the ring buffer RBP / RBL, or without MDEC_CT and the ring with
//      TABLE), then stores the shifter's output (SHFT) to TEMP, EFREG, FRC_REG, ADRS_REG,
//      and INPUTS to YREG and the memory's data to MEMS. TEMP's addresses and the ring's
//      move down by one a run (MDEC_CT). Three clocks a step, and the memory's.
//
//      Where each field sits in the 64-bit MPRO word is ours (decision 1, VERIFY): no
//      Sega document gives it. It is the table below, the same as scsp_ref.py's MPRO.
//      So is the order inside a step and the 16-bit form of data in sound RAM (NOFL 0).
//      With ON = 0 (the default) the DSP never runs: a program written for the SCSP's
//      real layout would read and write sound RAM wrongly in ours. ss_scsp_slot leaves
//      EFREG out of the mix then too.
//
//      The registers (H'400's RBL / RBP, COEF H'700-H'77F, MADRS H'780-H'7BF, MPRO
//      H'800-H'BFF, TEMP H'C00-H'DFF, MEMS H'E00-H'E7F, EFREG H'EC0-H'EDF) come from the
//      slot engine's write queue, which gives them only while the DSP is idle. TEMP,
//      MEMS, MIXS and EFREG read back through o_rdat (TEMP at its physical index).
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scsp_dsp
#(  parameter bit ON = 1'b0                     // the DSP runs
)
(   input  wire           i_clk,
    input  wire           i_rst_n,
    // a run, after the slot engine's mix
    input  wire           i_start,
    input  wire  [319:0]  i_mixs,               // MIXS 15-0, 20 bits each (MIXS 0 lowest)
    input  wire  [31:0]   i_exts,               // EXTS 1, EXTS 0
    output logic          o_busy,
    // register writes (H'400, H'700-H'EDF), from the slot engine's queue
    input  wire           i_wr,
    input  wire  [9:0]    i_idx,
    input  wire  [3:0]    i_be,
    input  wire  [31:0]   i_wdat,
    // reads of H'C00-H'EDF
    input  wire  [9:0]    i_ridx,
    output logic [31:0]   o_rdat,
    // EFREG, for the effect mix
    input  wire  [3:0]    i_ef_idx,
    output logic [15:0]   o_ef,
    // sound RAM
    output logic          o_m_req,
    output logic [18:0]   o_m_adr,
    output logic          o_m_we,
    output logic [15:0]   o_m_wdat,
    input  wire           i_m_ready,
    input  wire  [15:0]   i_m_rdat
);
    //-----------------------------------------------------------------------------------
    // The 16-bit form of data in sound RAM (NOFL 0), ours: sign, a 4-bit shift e (the
    // bits below the sign that repeat it, at most 11), the 11 bits after the sign once
    // shifted left by e
    //-----------------------------------------------------------------------------------
    function automatic logic [15:0] to_float(input logic [23:0] v);
        logic [3:0]  e;
        e = 4'd0;
        for (int i = 0; i < 11; i++)
            if (e == 4'(i) && v[22 - i] == v[23]) e = 4'(i + 1);
        return {v[23], e, 11'((v << e) >> 12)};
    endfunction

    function automatic logic [23:0] from_float(input logic [15:0] w);
        return 24'($signed({w[15], w[10:0], 12'd0}) >>> w[14:11]);
    endfunction

    //-----------------------------------------------------------------------------------
    // The memories
    //-----------------------------------------------------------------------------------
    logic [31:0] r_mph [128];                   // MPRO bits 63-32 (H'800 + 8 s)
    logic [31:0] r_mpl [128];                   // MPRO bits 31-0  (H'804 + 8 s)
    logic [31:0] r_coef [32];                   // COEF, two to a longword, bits 15-3
    logic [31:0] r_madrs [16];                  // MADRS, two to a longword
    logic [7:0]  r_t0 [128], r_t1 [128], r_t2 [128];    // TEMP bits 7-0, 15-8, 23-16
    logic [7:0]  r_m0 [32],  r_m1 [32],  r_m2 [32];     // MEMS
    logic [7:0]  r_eh [16],  r_el [16];                 // EFREG bits 15-8, 7-0
    logic [19:0] r_mixs [16];
    logic [15:0] r_exts [2];
    logic [1:0]  r_rbl;
    logic [6:0]  r_rbp;

    //-----------------------------------------------------------------------------------
    // The engine's registers
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {S_IDLE, S_A, S_M, S_MR, S_MW, S_W} st_t;
    st_t         r_s;
    logic [6:0]  r_pc;
    logic [63:0] r_iw;                          // this step's MPRO
    logic [15:0] r_mdec;                        // MDEC_CT
    logic [12:0] r_frc;                         // FRC_REG
    logic [11:0] r_adrs;                        // ADRS_REG
    logic [19:0] r_yreg;                        // YREG: INPUTS bits 23-4
    logic [25:0] r_sft;                         // SFT_REG
    logic [23:0] r_inpreg;                      // INP_REG: the memory's data
    logic signed [23:0] r_x, r_inp;
    logic signed [12:0] r_y;
    logic signed [25:0] r_b;
    logic [23:0] r_sh;                          // the shifter's output
    logic [18:0] r_ma;                          // the memory address, bytes

    assign o_busy = r_s != S_IDLE;
    wire   w_go    = ON && i_start && r_s == S_IDLE;  // a run begins (the bench logs these)
    wire   w_rdone = r_s == S_MR && i_m_ready;

    // the fields (our layout, VERIFY)
    wire  [6:0]  f_tra   = r_iw[63:57];
    wire         f_twt   = r_iw[56];
    wire  [6:0]  f_twa   = r_iw[55:49];
    wire         f_xsel  = r_iw[47];
    wire  [1:0]  f_ysel  = r_iw[46:45];
    wire  [5:0]  f_ira   = r_iw[44:39];
    wire         f_iwt   = r_iw[38];
    wire  [4:0]  f_iwa   = r_iw[37:33];
    wire         f_table = r_iw[31];
    wire         f_mwt   = r_iw[30];
    wire         f_mrd   = r_iw[29];
    wire         f_ewt   = r_iw[28];
    wire  [3:0]  f_ewa   = r_iw[27:24];
    wire         f_adrl  = r_iw[23];
    wire         f_frcl  = r_iw[22];
    wire  [1:0]  f_shft  = r_iw[21:20];
    wire         f_yrl   = r_iw[19];
    wire         f_negb  = r_iw[18];
    wire         f_zero  = r_iw[17];
    wire         f_bsel  = r_iw[16];
    wire         f_nofl  = r_iw[15];
    wire  [5:0]  f_coef  = r_iw[14:9];
    wire  [4:0]  f_masa  = r_iw[8:4];
    wire         f_adreb = r_iw[3];
    wire         f_nxadr = r_iw[2];

    //-----------------------------------------------------------------------------------
    // S_A: the operands
    //-----------------------------------------------------------------------------------
    wire  [6:0]  w_tra = f_tra + r_mdec[6:0];
    wire  [23:0] w_t   = {r_t2[w_tra], r_t1[w_tra], r_t0[w_tra]};
    wire  [31:0] w_clw = r_coef[f_coef[5:1]];
    wire  [15:0] w_ch  = f_coef[0] ? w_clw[15:0] : w_clw[31:16];
    wire  [31:0] w_mlw = r_madrs[f_masa[4:1]];
    wire  [15:0] w_mad = f_masa[0] ? w_mlw[15:0] : w_mlw[31:16];

    logic [23:0] w_inp;
    always_comb begin
        if (!f_ira[5])
            w_inp = {r_m2[f_ira[4:0]], r_m1[f_ira[4:0]], r_m0[f_ira[4:0]]};
        else if (f_ira[5:4] == 2'b10)
            w_inp = {r_mixs[f_ira[3:0]], 4'd0};
        else if (f_ira[5:1] == 5'b11000)
            w_inp = {r_exts[f_ira[0]], 8'd0};
        else
            w_inp = '0;
    end

    logic [12:0] w_y;
    always_comb begin
        case (f_ysel)
            2'd0:    w_y = r_frc;
            2'd1:    w_y = w_ch[15:3];
            2'd2:    w_y = r_yreg[19:7];            // YREG bits 23-11
            default: w_y = {1'b0, r_yreg[11:0]};    // 0, YREG bits 15-4
        endcase
    end

    logic signed [25:0] w_b;
    always_comb begin
        w_b = f_zero ? 26'sd0 : f_bsel ? $signed(r_sft) : 26'($signed(w_t));
        if (f_negb) w_b = -w_b;
    end

    // the memory address: words in the ring (or not, with TABLE), then bytes from RBP
    logic [15:0] w_a;
    always_comb begin
        w_a = w_mad + {15'd0, f_nxadr};
        if (f_adreb) w_a = w_a + {{4{r_adrs[11]}}, r_adrs};
        if (!f_table) w_a = (w_a + r_mdec) & ((16'h2000 << r_rbl) - 16'd1);
    end
    wire  [18:0] w_ma = {r_rbp[5:0], 13'd0} + {2'b00, w_a, 1'b0};

    //-----------------------------------------------------------------------------------
    // S_M: the multiply and add, and the shifter
    //-----------------------------------------------------------------------------------
    wire  signed [36:0] w_prod = r_x * r_y;
    wire  signed [25:0] w_sum  = 26'(w_prod >>> 12) + r_b;
    logic [23:0] w_sh;
    always_comb begin
        logic signed [26:0] v;
        v = (f_shft == 2'd1 || f_shft == 2'd2) ? {w_sum, 1'b0} : 27'(w_sum);
        if (f_shft[1] == 1'b0 && v > 27'sh7FFFFF)       w_sh = 24'h7FFFFF;
        else if (f_shft[1] == 1'b0 && v < -27'sh800000) w_sh = 24'h800000;
        else                                            w_sh = v[23:0];
    end

    //-----------------------------------------------------------------------------------
    // Sound RAM
    //-----------------------------------------------------------------------------------
    assign o_m_req  = r_s == S_MR || r_s == S_MW;
    assign o_m_we   = r_s == S_MW;
    assign o_m_adr  = r_ma;
    assign o_m_wdat = f_nofl ? r_sh[23:8] : to_float(r_sh);

    //-----------------------------------------------------------------------------------
    // Writes: the registers (while idle) and the engine's stores (S_W)
    //-----------------------------------------------------------------------------------
    wire         w_cw  = i_wr && r_s == S_IDLE;
    wire         w_st  = r_s == S_W;
    wire  [6:0]  w_twa = f_twa + r_mdec[6:0];

    always_ff @(posedge i_clk) begin
        // MPRO (read synchronously: the step after this one)
        if (w_cw && i_idx[9:8] == 2'b10)
            for (int b = 0; b < 4; b++)
                if (i_be[b]) begin
                    if (i_idx[0]) r_mpl[i_idx[7:1]][8*b +: 8] <= i_wdat[8*b +: 8];
                    else          r_mph[i_idx[7:1]][8*b +: 8] <= i_wdat[8*b +: 8];
                end
        // COEF, MADRS
        if (w_cw && i_idx[9:5] == 5'b01110)
            for (int b = 0; b < 4; b++)
                if (i_be[b]) r_coef[i_idx[4:0]][8*b +: 8] <= i_wdat[8*b +: 8];
        if (w_cw && i_idx[9:4] == 6'b011110)
            for (int b = 0; b < 4; b++)
                if (i_be[b]) r_madrs[i_idx[3:0]][8*b +: 8] <= i_wdat[8*b +: 8];
        // TEMP: the registers at H'C00 + 4 i (bits 7-0 at +1, 23-8 at +2), or a store
        if (w_cw && i_idx[9:7] == 3'b110) begin
            if (i_be[2]) r_t0[i_idx[6:0]] <= i_wdat[23:16];
            if (i_be[0]) r_t1[i_idx[6:0]] <= i_wdat[7:0];
            if (i_be[1]) r_t2[i_idx[6:0]] <= i_wdat[15:8];
        end else if (w_st && f_twt) begin
            r_t0[w_twa] <= r_sh[7:0];
            r_t1[w_twa] <= r_sh[15:8];
            r_t2[w_twa] <= r_sh[23:16];
        end
        // MEMS
        if (w_cw && i_idx[9:5] == 5'b11100) begin
            if (i_be[2]) r_m0[i_idx[4:0]] <= i_wdat[23:16];
            if (i_be[0]) r_m1[i_idx[4:0]] <= i_wdat[7:0];
            if (i_be[1]) r_m2[i_idx[4:0]] <= i_wdat[15:8];
        end else if (w_st && f_iwt) begin
            r_m0[f_iwa] <= r_inpreg[7:0];
            r_m1[f_iwa] <= r_inpreg[15:8];
            r_m2[f_iwa] <= r_inpreg[23:16];
        end
        // EFREG: two to a longword
        if (w_cw && i_idx[9:3] == 7'b1110110) begin
            if (i_be[3]) r_eh[{i_idx[2:0], 1'b0}] <= i_wdat[31:24];
            if (i_be[2]) r_el[{i_idx[2:0], 1'b0}] <= i_wdat[23:16];
            if (i_be[1]) r_eh[{i_idx[2:0], 1'b1}] <= i_wdat[15:8];
            if (i_be[0]) r_el[{i_idx[2:0], 1'b1}] <= i_wdat[7:0];
        end else if (w_st && f_ewt) begin
            r_eh[f_ewa] <= r_sh[23:16];
            r_el[f_ewa] <= r_sh[15:8];
        end
        // MPRO: step 0 while idle, the next step in S_W
        if (r_s == S_IDLE || r_s == S_W)
            r_iw <= {r_mph[(r_s == S_W) ? r_pc + 7'd1 : 7'd0],
                     r_mpl[(r_s == S_W) ? r_pc + 7'd1 : 7'd0]};
    end

    //-----------------------------------------------------------------------------------
    // The engine
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_s <= S_IDLE; r_pc <= '0; r_mdec <= '0; r_frc <= '0; r_adrs <= '0;
            r_yreg <= '0; r_sft <= '0; r_inpreg <= '0; r_rbl <= '0; r_rbp <= '0;
            for (int i = 0; i < 16; i++) r_mixs[i] <= '0;
            r_exts[0] <= '0; r_exts[1] <= '0;
        end else begin
            if (w_cw && i_idx == 10'h100) begin     // RBL bits 8-7, RBP bits 6-0
                if (i_be[1]) r_rbl[1] <= i_wdat[8];
                if (i_be[0]) begin r_rbl[0] <= i_wdat[7]; r_rbp <= i_wdat[6:0]; end
            end
            case (r_s)
                S_IDLE: if (w_go) begin
                    for (int i = 0; i < 16; i++) r_mixs[i] <= i_mixs[20*i +: 20];
                    r_exts[0] <= i_exts[15:0];
                    r_exts[1] <= i_exts[31:16];
                    r_pc <= '0;
                    r_s  <= S_A;
                end
                S_A: begin
                    r_inp <= $signed(w_inp);
                    r_x   <= f_xsel ? $signed(w_inp) : $signed(w_t);
                    r_y   <= $signed(w_y);
                    r_b   <= w_b;
                    r_ma  <= w_ma;
                    r_s   <= S_M;
                end
                S_M: begin
                    r_sft <= w_sum;
                    r_sh  <= w_sh;
                    r_s   <= f_mrd ? S_MR : f_mwt ? S_MW : S_W;
                end
                S_MR: if (w_rdone) begin
                    r_inpreg <= f_nofl ? {i_m_rdat, 8'd0} : from_float(i_m_rdat);
                    r_s      <= f_mwt ? S_MW : S_W;
                end
                S_MW: if (i_m_ready) r_s <= S_W;
                S_W: begin
                    if (f_frcl) r_frc  <= (f_shft == 2'd3) ? {1'b0, r_sh[11:0]} : r_sh[23:11];
                    if (f_adrl) r_adrs <= (f_shft == 2'd3) ? r_sh[23:12]
                                                           : {{4{r_inp[23]}}, r_inp[23:16]};
                    if (f_yrl)  r_yreg <= r_inp[23:4];
                    r_pc <= r_pc + 7'd1;
                    if (r_pc == 7'd127) begin
                        r_mdec <= r_mdec - 16'd1;
                        r_s    <= S_IDLE;
                    end else r_s <= S_A;
                end
                default: r_s <= S_IDLE;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Reads: TEMP and MEMS ({0, bits 7-0} at +0, bits 23-8 at +2), MIXS ({0, bits 3-0},
    // bits 19-4), EFREG (two to a longword); EFREG for the mix
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_rdat = '0;
        if (i_ridx[9:7] == 3'b110)
            o_rdat = {8'd0, r_t0[i_ridx[6:0]], r_t2[i_ridx[6:0]], r_t1[i_ridx[6:0]]};
        else if (i_ridx[9:5] == 5'b11100)
            o_rdat = {8'd0, r_m0[i_ridx[4:0]], r_m2[i_ridx[4:0]], r_m1[i_ridx[4:0]]};
        else if (i_ridx[9:4] == 6'b111010)
            o_rdat = {12'd0, r_mixs[i_ridx[3:0]][3:0], r_mixs[i_ridx[3:0]][19:4]};
        else if (i_ridx[9:3] == 7'b1110110)
            o_rdat = {r_eh[{i_ridx[2:0], 1'b0}], r_el[{i_ridx[2:0], 1'b0}],
                      r_eh[{i_ridx[2:0], 1'b1}], r_el[{i_ridx[2:0], 1'b1}]};
    end
    assign o_ef = {r_eh[i_ef_idx], r_el[i_ef_idx]};

    wire unused = &{1'b0, r_iw[48], r_iw[32], r_iw[1:0], r_rbp[6], w_prod[11:0], w_ch[2:0],
                    r_inp[3:0]};
endmodule
`default_nettype wire
