//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scsp_ctl.sv
//  Module:      ss_scsp_ctl
//  Description:
//      The SCSP's common control registers with behaviour (Gate 7 step 2,
//      doc/SS_GATE7.md; Sega's SCSP User's Manual, table 4.3 and 4.2.10-4.2.13): the
//      sample clock, timers A, B and C, the interrupt controllers to the sound CPU and
//      to the main side (the SCU), the DMA between the registers and sound RAM, and
//      MIDI reading as an empty interface.
//
//      The register file (ss_regfile in ss_scsp) keeps every register's bits as
//      written. This module sees each write the register file takes (i_wr, from any
//      master: the B-bus, the 68000 or the DMA here) and keeps its own copies of what
//      it acts on. On a read it gives the register file's word with the live fields in
//      place (o_rdat, for the index the register file took, i_ridx): MIDI's flags at
//      H'404, DEXE at H'416, SCIPD at H'420 and MCIPD at H'42C.
//
//      Longword indexes (byte offset / 4, in the 4 KB the registers mirror in); the
//      high half (bits 31-16) is the lower address:
//        H'101 H'404 MIDI flags, MIBUF | H'406 MOBUF
//        H'104 H'410 -              | H'412 DMEA[15:1]
//        H'105 H'414 DMEA[19:16], DRGA[11:1] | H'416 GA DI EX, DTLG[11:1]
//        H'106 H'418 TACTL, TIMA   | H'41A TBCTL, TIMB
//        H'107 H'41C TCCTL, TIMC   | H'41E SCIEB
//        H'108 H'420 SCIPD          | H'422 SCIRE
//        H'109 H'424 SCILV0         | H'426 SCILV1
//        H'10A H'428 SCILV2         | H'42A MCIEB
//        H'10B H'42C MCIPD          | H'42E MCIRE
//
//      Interrupt bits (table 4.31, figure 4.56): 0-2 INT0N-INT2N (not connected,
//      figure 4.55), 3 MIDI in (never: nothing is received), 4 DMA end, 5 CPU (a 1
//      written to SCIPD or MCIPD bit 5), 6-8 timers A-C, 9 MIDI out, 10 each sample.
//      A source sets its bit in both SCIPD and MCIPD; SCIRE and MCIRE clear each set
//      separately. The sound CPU's level (figure 4.58) is {SCILV2, SCILV1, SCILV0} of
//      the source's bit, bit 7 for sources 7-10; o_ipl is the highest level among
//      the pending sources SCIEB enables, held until the program resets them (the
//      68000 takes it as an autovector). o_mc_irq is any pending source MCIEB enables:
//      the SCU takes its rising edge as the sound request.
//
//      Our choices where the manual gives no rule, marked VERIFY (doc/SS_HARDWARE.md):
//      - A timer counts every 2^TxCTL samples from the write of TIMx (the write
//        starts the prescaler again) and requests when it reaches H'FF (the text and
//        the formula of 4.2.11: 255 - TIMx counts; table 4.30's longest time is 256).
//        It then goes on counting, through H'00.
//      - MIDI out drains at once, so MOEMP reads 1, MOFULL 0, and source 9 (output
//        empty) is set on every clock. MIBUF reads 0 and the input flags 0.
//      - The DMA moves DTLG[11:1] words (DTLG is in bytes, as DMEA and DRGA are);
//        with GA it writes zeros without reading the source; DTLG = 0 moves nothing
//        and ends at once. A write of EX = 1 while one runs is ignored.
//      - Write-only registers (TIMx, SCILVx, SCIRE, MCIEB, MCIRE, MOBUF, the DMA's
//        addresses) read back what was written, as before.
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scsp_ctl
(   input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire           i_ce_scsp,            // 22.5792 MHz: 512 a sample
    //------------------------------------------//---------------------------------------
    // The register file's cycles                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // it takes a write this clock
    input  wire  [9:0]    i_idx,                // longword index
    input  wire  [3:0]    i_be,                 // byte enables
    input  wire  [31:0]   i_wdat,               // data
    input  wire  [9:0]    i_ridx,               // the index of the word it gives now
    input  wire  [31:0]   i_rf_rdat,            // that word as stored
    output logic [31:0]   o_rdat,               // with the live fields
    //------------------------------------------//---------------------------------------
    // DMA: a master on the registers and on sound RAM
    //------------------------------------------//---------------------------------------
    output logic          o_dr_req,             // registers
    output logic [9:0]    o_dr_idx,
    output logic          o_dr_we,
    output logic [3:0]    o_dr_be,
    output logic [31:0]   o_dr_wdat,
    input  wire           i_dr_ready,           // with o_rdat
    output logic          o_dm_req,             // sound RAM
    output logic [18:0]   o_dm_adr,
    output logic          o_dm_we,
    output logic [15:0]   o_dm_wdat,
    input  wire           i_dm_ready,
    input  wire  [15:0]   i_dm_rdat,
    //------------------------------------------//---------------------------------------
    // Out
    //------------------------------------------//---------------------------------------
    output logic [2:0]    o_ipl,                // the sound CPU's level (0 none)
    output logic          o_mc_irq,             // to the SCU: the sound request
    output logic          o_smp                 // one clock a sample
);
    localparam logic [9:0] I_MIDI = 10'h101, I_DMEA = 10'h104, I_DMA = 10'h105,
                           I_TAB = 10'h106, I_TC = 10'h107, I_SCPD = 10'h108,
                           I_LV01 = 10'h109, I_LV2 = 10'h10A, I_MCPD = 10'h10B;

    // A halfword written with its byte enables
    function automatic logic [15:0] merge(input logic [15:0] old, input logic [15:0] d,
                                          input logic [1:0] be);
        return {be[1] ? d[15:8] : old[15:8], be[0] ? d[7:0] : old[7:0]};
    endfunction

    wire [15:0] w_hi = i_wdat[31:16], w_lo = i_wdat[15:0];
    wire [1:0]  w_bhi = i_be[3:2], w_blo = i_be[1:0];
    wire        w_whi = i_wr && |w_bhi, w_wlo = i_wr && |w_blo;

    //-----------------------------------------------------------------------------------
    // The sample clock: 512 SCSP clocks
    //-----------------------------------------------------------------------------------
    logic [8:0] r_div;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_div <= '0;
            o_smp <= 1'b0;
        end else begin
            o_smp <= i_ce_scsp && r_div == 9'd511;
            if (i_ce_scsp) r_div <= r_div + 9'd1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Copies of the registers acted on
    //-----------------------------------------------------------------------------------
    logic [15:0] r_dmea_lo, r_dma_hi, r_dma_lo;    // H'412, H'414, H'416
    logic [15:0] r_ta, r_tb, r_tc;                 // H'418, H'41A, H'41C
    logic [10:0] r_scieb, r_mcieb;
    logic [7:0]  r_lv0, r_lv1, r_lv2;
    logic [10:0] r_scipd, r_mcipd;

    //-----------------------------------------------------------------------------------
    // Timers
    //-----------------------------------------------------------------------------------
    logic [7:0]  r_cnt [3];
    logic [6:0]  r_pre [3];
    logic [2:0]  w_load, w_fire;
    logic [2:0]  w_ctl [3];
    logic [7:0]  w_val [3];

    assign w_load[0] = w_whi && i_idx == I_TAB && w_bhi[0];   // TIMA: H'419
    assign w_load[1] = w_wlo && i_idx == I_TAB && w_blo[0];   // TIMB: H'41B
    assign w_load[2] = w_whi && i_idx == I_TC  && w_bhi[0];   // TIMC: H'41D
    assign w_val[0]  = w_hi[7:0];
    assign w_val[1]  = w_lo[7:0];
    assign w_val[2]  = w_hi[7:0];
    assign w_ctl[0]  = r_ta[10:8];
    assign w_ctl[1]  = r_tb[10:8];
    assign w_ctl[2]  = r_tc[10:8];

    always_comb begin
        for (int t = 0; t < 3; t++) begin
            w_fire[t] = 1'b0;
            if (!w_load[t] && o_smp && r_pre[t] >= 7'((1 << w_ctl[t]) - 1))
                w_fire[t] = r_cnt[t] == 8'hFE;
        end
    end

    always_ff @(posedge i_clk) begin
        for (int t = 0; t < 3; t++) begin
            if (!i_rst_n) begin
                r_cnt[t] <= '0;
                r_pre[t] <= '0;
            end else if (w_load[t]) begin
                r_cnt[t] <= w_val[t];
                r_pre[t] <= '0;
            end else if (o_smp) begin
                if (r_pre[t] >= 7'((1 << w_ctl[t]) - 1)) begin
                    r_pre[t] <= '0;
                    r_cnt[t] <= r_cnt[t] + 8'd1;
                end else r_pre[t] <= r_pre[t] + 7'd1;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // DMA
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {D_IDLE, D_READ, D_WRITE} dstate_t;
    dstate_t     r_ds;
    logic [18:0] r_dm_adr;                          // sound RAM byte address
    logic [11:0] r_dr_adr;                          // register byte address
    logic [10:0] r_dleft;                           // words left
    logic        r_ddir, r_dgate, r_dend;
    logic [15:0] r_ddat;

    wire  w_dstart = w_wlo && i_idx == I_DMA && w_blo[1] && w_lo[12] && r_ds == D_IDLE;
    // what the start takes: the copies with this write merged in
    wire  [15:0] w_dma_lo = merge(r_dma_lo, w_lo, w_blo);

    wire  w_src_mem = !r_ddir;                      // DDIR 0: sound RAM to the registers
    assign o_dm_adr  = r_dm_adr;
    assign o_dm_wdat = r_ddat;
    assign o_dm_we   = r_ds == D_WRITE;
    assign o_dm_req  = (r_ds == D_READ && w_src_mem) || (r_ds == D_WRITE && r_ddir);
    assign o_dr_idx  = r_dr_adr[11:2];
    assign o_dr_be   = r_dr_adr[1] ? 4'b0011 : 4'b1100;
    assign o_dr_wdat = {r_ddat, r_ddat};
    assign o_dr_we   = r_ds == D_WRITE;
    assign o_dr_req  = (r_ds == D_READ && !w_src_mem) || (r_ds == D_WRITE && !r_ddir);

    always_ff @(posedge i_clk) begin
        r_dend <= 1'b0;
        if (!i_rst_n) begin
            r_ds <= D_IDLE;
            r_dm_adr <= '0; r_dr_adr <= '0; r_dleft <= '0;
            r_ddir <= 1'b0; r_dgate <= 1'b0; r_ddat <= '0;
        end else case (r_ds)
            D_IDLE: if (w_dstart) begin
                r_dm_adr <= {r_dma_hi[14:12], r_dmea_lo[15:1], 1'b0};   // DMEA[18:1]
                r_dr_adr <= {r_dma_hi[11:1], 1'b0};
                r_dleft  <= w_dma_lo[11:1];
                r_ddir   <= w_dma_lo[13];
                r_dgate  <= w_dma_lo[14];
                r_ddat   <= '0;
                if (w_dma_lo[11:1] == '0) r_dend <= 1'b1;
                else                      r_ds   <= w_dma_lo[14] ? D_WRITE : D_READ;
            end
            D_READ: if (w_src_mem ? i_dm_ready : i_dr_ready) begin
                r_ddat <= w_src_mem ? i_dm_rdat : (r_dr_adr[1] ? o_rdat[15:0] : o_rdat[31:16]);
                r_ds   <= D_WRITE;
            end
            D_WRITE: if (r_ddir ? i_dm_ready : i_dr_ready) begin
                r_dm_adr <= r_dm_adr + 19'd2;
                r_dr_adr <= r_dr_adr + 12'd2;
                r_dleft  <= r_dleft - 11'd1;
                if (r_dleft == 11'd1) begin
                    r_ds   <= D_IDLE;
                    r_dend <= 1'b1;
                end else r_ds <= r_dgate ? D_WRITE : D_READ;
            end
            default: r_ds <= D_IDLE;
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Registers and interrupts
    //-----------------------------------------------------------------------------------
    logic [10:0] w_set;                             // sources this clock
    always_comb begin
        w_set = '0;
        w_set[4]  = r_dend;
        w_set[6]  = w_fire[0];
        w_set[7]  = w_fire[1];
        w_set[8]  = w_fire[2];
        w_set[9]  = 1'b1;                           // MIDI out is always empty
        w_set[10] = o_smp;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_dmea_lo <= '0; r_dma_hi <= '0; r_dma_lo <= '0;
            r_ta <= '0; r_tb <= '0; r_tc <= '0;
            r_scieb <= '0; r_mcieb <= '0; r_lv0 <= '0; r_lv1 <= '0; r_lv2 <= '0;
            r_scipd <= '0; r_mcipd <= '0;
        end else begin
            logic [10:0] sc, mc;                    // a source set wins over a reset
            sc = r_scipd;
            mc = r_mcipd;
            case (i_idx)
                I_DMEA: if (w_wlo) r_dmea_lo <= merge(r_dmea_lo, w_lo, w_blo);
                I_DMA: begin
                    if (w_whi) r_dma_hi <= merge(r_dma_hi, w_hi, w_bhi);
                    if (w_wlo) r_dma_lo <= merge(r_dma_lo, w_lo, w_blo);
                end
                I_TAB: begin
                    if (w_whi) r_ta <= merge(r_ta, w_hi, w_bhi);
                    if (w_wlo) r_tb <= merge(r_tb, w_lo, w_blo);
                end
                I_TC: begin
                    if (w_whi) r_tc <= merge(r_tc, w_hi, w_bhi);
                    if (w_wlo) r_scieb <= 11'(merge(16'(r_scieb), w_lo, w_blo));
                end
                I_SCPD: begin
                    if (w_whi && w_bhi[0] && w_hi[5]) sc[5] = 1'b1;     // SCIPD bit 5
                    if (w_wlo) sc = sc & ~(11'(w_lo) & {w_blo[1] ? 3'b111 : 3'b000,
                                                        w_blo[0] ? 8'hFF : 8'h00});
                end
                I_LV01: begin
                    if (w_whi && w_bhi[0]) r_lv0 <= w_hi[7:0];
                    if (w_wlo && w_blo[0]) r_lv1 <= w_lo[7:0];
                end
                I_LV2: begin
                    if (w_whi && w_bhi[0]) r_lv2 <= w_hi[7:0];
                    if (w_wlo) r_mcieb <= 11'(merge(16'(r_mcieb), w_lo, w_blo));
                end
                I_MCPD: begin
                    if (w_whi && w_bhi[0] && w_hi[5]) mc[5] = 1'b1;     // MCIPD bit 5
                    if (w_wlo) mc = mc & ~(11'(w_lo) & {w_blo[1] ? 3'b111 : 3'b000,
                                                        w_blo[0] ? 8'hFF : 8'h00});
                end
                default: ;
            endcase
            r_scipd <= sc | w_set;
            r_mcipd <= mc | w_set;
        end
    end

    // The sound CPU's level and the main side's request
    always_comb begin
        o_ipl = 3'd0;
        for (int b = 0; b < 11; b++) begin
            logic [2:0] c, lv;
            c  = b > 7 ? 3'd7 : 3'(b);
            lv = {r_lv2[c], r_lv1[c], r_lv0[c]};
            if (r_scipd[b] && r_scieb[b] && lv > o_ipl) o_ipl = lv;
        end
    end

    always_ff @(posedge i_clk)
        o_mc_irq <= i_rst_n && |(r_mcipd & r_mcieb);

    // Reads: the live fields over the stored word
    always_comb begin
        o_rdat = i_rf_rdat;
        case (i_ridx)
            I_MIDI: o_rdat[31:16] = 16'h0800;                   // MOEMP; FIFOs empty
            I_DMA:  o_rdat[12]    = r_ds != D_IDLE;             // DEXE
            I_SCPD: o_rdat[31:16] = {5'b0, r_scipd};
            I_MCPD: o_rdat[31:16] = {5'b0, r_mcipd};
            default: ;
        endcase
    end

    wire unused = &{1'b0, r_ta[15:11], r_ta[7:0], r_tb[15:11], r_tb[7:0], r_tc[15:11],
                    r_tc[7:0], r_dma_hi[15], r_dma_lo, r_dmea_lo[0], r_dma_hi[0],
                    w_dma_lo[15], w_dma_lo[12], w_dma_lo[0]};
endmodule
`default_nettype wire
