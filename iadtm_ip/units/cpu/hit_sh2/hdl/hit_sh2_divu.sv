//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2_divu.sv
//  Module:      hit_sh2_divu
//  Description:
//      SH7604 division unit (HM section 10): signed 64/32 and 32/32 division.
//
//          H'FFFFFF00 DVSR     divisor
//          H'FFFFFF04 DVDNT    dividend: a write sets DVDNTL, sign-extends into DVDNTH
//                              and starts a 32/32 division
//          H'FFFFFF08 DVCR     bit 1 OVFIE, bit 0 OVF
//          H'FFFFFF0C VCRDIV   bits 15-0 writable, the vector is bits 6-0
//          H'FFFFFF10 DVDNTH   dividend high; the remainder after a division
//          H'FFFFFF14 DVDNTL   dividend low (a write starts a 64/32 division); the
//                              quotient after one
//
//      DVDNT and DVDNTL are one register (HIT_SH2_GATE2.md, VERIFY E). The quotient
//      truncates toward 0; the remainder has the dividend's sign. A zero divisor, or
//      a quotient outside signed 32 bits, sets OVF; then DVDNTH and DVDNTL keep the
//      dividend (VERIFY D), except that with OVFIE = 0 DVDNTL takes H'7FFFFFFF or
//      H'80000000 by the quotient's sign, the dividend's for a zero divisor (VERIFY F).
//      OVF stays until written 0; OVF and OVFIE request OVFI.
//
//      A division takes 39 clocks (HM 10.3), one quotient bit per clock; any access to the
//      unit waits until it ends (HM 10.4.1). One that overflows ends after 6: its first
//      clock compares the dividend with the divisor. A read right after a write takes a
//      clock more (HM 10.4.1).
//
//      Registers that the HM leaves undefined at reset start at 0, as in sh2_ref.py.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_divu
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // CPU clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Peripheral port                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_pb_req,             // Access request
    input  wire  [8:0]    i_pb_adr,             // A8-A0
    input  wire           i_pb_we,              // Write
    input  wire  [3:0]    i_pb_be,              // Byte enables
    input  wire  [31:0]   i_pb_wdat,            // Write data
    output logic [31:0]   o_pb_rdat,            // Read data, by address alone (hit_sh2.sv)
    output logic          o_pb_ready,           // Low while an access to the unit waits
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_req,                // OVFI
    output logic [6:0]    o_vec                 // VCRDIV bits 6-0
);
    logic [31:0]  r_dvsr, r_dvdnth, r_dvdntl;
    logic [1:0]   r_dvcr;                       // OVFIE, OVF
    logic [15:0]  r_vcrdiv;
    // Division
    logic [5:0]   r_cnt;                        // clocks left (39 at the start)
    logic         r_qneg, r_rneg, r_ovf;        // signs of quotient, remainder; overflow
    logic [31:0]  r_dm;                         // |divisor|
    logic [32:0]  r_rem;                        // partial remainder
    logic [31:0]  r_q;                          // |quotient| so far, then the dividend low

    wire          w_adr  = i_pb_adr[8:5] == 4'b1000;                 // H'FFFFFF00-1F
    wire          w_sel  = i_pb_req && w_adr;
    wire  [2:0]   w_reg  = i_pb_adr[4:2];
    wire          w_busy = r_cnt != 6'd0;

    logic         r_wrote;                      // the clock after a write
    // read with i_pb_req only
    assign o_pb_ready = !(w_adr && (w_busy || (r_wrote && !i_pb_we)));
    assign o_req      = r_dvcr[0] && r_dvcr[1];
    assign o_vec      = r_vcrdiv[6:0];

    always_comb begin
        unique case (w_reg)
            3'd0:    o_pb_rdat = r_dvsr;
            3'd1:    o_pb_rdat = r_dvdntl;
            3'd2:    o_pb_rdat = {30'h0, r_dvcr};
            3'd3:    o_pb_rdat = {16'h0, r_vcrdiv};
            3'd4:    o_pb_rdat = r_dvdnth;
            3'd5:    o_pb_rdat = r_dvdntl;
            default: o_pb_rdat = 32'h0;
        endcase
        if (!w_adr) o_pb_rdat = 32'h0;
    end

    // The byte enables and data are arguments, not read from the ports inside: w_lo is a
    // continuous assign, sensitive only to what it passes (VER-061).
    function automatic logic [31:0] merge(input logic [31:0] old, input logic [3:0] be,
                                          input logic [31:0] wd);
        merge = old;
        for (int b = 0; b < 4; b++) if (be[b]) merge[8*b +: 8] = wd[8*b +: 8];
    endfunction

    // The dividend a starting write gives (DVDNT: sign-extended; DVDNTL: with DVDNTH)
    wire  [31:0]  w_lo  = merge(r_dvdntl, i_pb_be, i_pb_wdat);
    wire  [31:0]  w_hi  = (w_reg == 3'd1) ? {32{w_lo[31]}} : r_dvdnth;
    wire          w_nneg = w_hi[31];
    wire  [63:0]  w_nm  = w_nneg ? -{w_hi, w_lo} : {w_hi, w_lo};     // |dividend|
    wire          w_dneg = r_dvsr[31];
    wire  [31:0]  w_dm  = w_dneg ? -r_dvsr : r_dvsr;                  // |divisor|

    // One restoring step
    wire  [32:0]  w_try = {r_rem[31:0], r_q[31]};
    wire          w_qb  = w_try >= {1'b0, r_dm};
    wire  [32:0]  w_nrem = w_qb ? w_try - {1'b0, r_dm} : w_try;
    // The end: |quotient| in r_q, |remainder| in r_rem
    wire  [31:0]  w_q   = r_qneg ? -r_q : r_q;
    wire  [31:0]  w_r   = r_rneg ? -r_rem[31:0] : r_rem[31:0];
    // Overflow, in the first clock, when r_rem and r_q hold |dividend|: with T its bits 63-31
    // and L its bits 30-0, |q| >= 2^31 when T >= |D|, and |q| > 2^31 when also T > |D| or
    // L >= |D|. A zero divisor overflows by either.
    wire  [32:0]  w_top  = {r_rem[31:0], r_q[31]};
    wire          w_qovf = w_top > {1'b0, r_dm}
                        || w_top == {1'b0, r_dm} && (!r_qneg || {1'b0, r_q[30:0]} >= r_dm);

    wire          w_wr = i_ce && w_sel && i_pb_we && !w_busy;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_dvsr <= '0; r_dvdnth <= '0; r_dvdntl <= '0; r_dvcr <= '0; r_vcrdiv <= '0;
            r_cnt <= '0; r_qneg <= 1'b0; r_rneg <= 1'b0; r_ovf <= 1'b0; r_dm <= '0;
            r_rem <= '0; r_q <= '0; r_wrote <= 1'b0;
        end else if (i_ce) begin
            r_wrote <= w_wr;
            if (w_wr) begin
                unique case (w_reg)
                    3'd0: r_dvsr <= merge(r_dvsr, i_pb_be, i_pb_wdat);
                    3'd1, 3'd5: begin                               // start
                        r_dvdntl <= w_lo; r_dvdnth <= w_hi;
                        r_cnt  <= 6'd39;
                        r_qneg <= w_nneg ^ w_dneg; r_rneg <= w_nneg; r_ovf <= 1'b0;
                        r_dm   <= w_dm;
                        r_rem  <= {1'b0, w_nm[63:32]};
                        r_q    <= w_nm[31:0];
                    end
                    3'd2: begin
                        if (i_pb_be[0]) r_dvcr <= i_pb_wdat[1:0];
                    end
                    3'd3: begin
                        if (i_pb_be[1]) r_vcrdiv[15:8] <= i_pb_wdat[15:8];
                        if (i_pb_be[0]) r_vcrdiv[7:0]  <= i_pb_wdat[7:0];
                    end
                    3'd4: r_dvdnth <= merge(r_dvdnth, i_pb_be, i_pb_wdat);
                    default: ;
                endcase
            end
            if (w_busy) begin
                r_cnt <= r_cnt - 6'd1;
                if (r_cnt == 6'd39) begin
                    r_ovf <= w_qovf;
                    if (w_qovf) r_cnt <= 6'd5;                      // 6 clocks in all
                end
                if (r_cnt > 6'd6 && r_cnt < 6'd39) begin            // 32 quotient bits
                    r_rem <= w_nrem;
                    r_q   <= {r_q[30:0], w_qb};
                end
                if (r_cnt == 6'd1) begin                            // the end
                    if (r_ovf) begin
                        r_dvcr[0] <= 1'b1;
                        // the quotient's sign (a zero divisor's is positive: the dividend's)
                        if (!r_dvcr[1]) r_dvdntl <= r_qneg ? 32'h8000_0000 : 32'h7FFF_FFFF;
                    end else begin
                        r_dvdntl <= w_q;
                        r_dvdnth <= w_r;
                    end
                end
            end
        end
    end

    wire unused = &{1'b0, i_pb_adr[1:0], r_rem[32]};
endmodule
`default_nettype wire
