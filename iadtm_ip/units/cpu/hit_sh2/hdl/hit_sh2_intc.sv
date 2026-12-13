//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        hit_sh2_intc.sv
//  Module:      hit_sh2_intc
//  Description:
//      SH7604 interrupt controller registers and on-chip module arbitration (HM
//      section 5). Registers, 16 bits, at these longwords of the peripheral port:
//
//          H'FFFFFE60  IPRB   | VCRA          H'FFFFFEE0  ICR    | IPRA
//          H'FFFFFE64  VCRB   | VCRC          H'FFFFFEE4  VCRWDT | (none)
//          H'FFFFFE68  VCRD   | (none)
//
//      and VCRDMA0/VCRDMA1 (H'FFFFFFA0/A8, 32 bits, vector in bits 7-0), which belong
//      to the DMAC and live here until it arrives (Gate 2 step 4). Writable bits are
//      those of sh2_ref.py's INTC_REGS; the rest read 0. ICR.NMIL reads the NMI pin.
//      VCRDIV belongs to the DIVU, which passes its vector in.
//
//      Arbitration (HM 5.4, table 5.4): the requesting source with the highest
//      IPRA/IPRB level wins, level 0 masking it; equal levels go by the default order
//      below, which is also the source number given to the core (o_msrc):
//          0 DIVU OVFI   1 DMAC0   2 DMAC1   3 WDT ITI   4 BSC CMI   5 SCI ERI
//          6 SCI RXI     7 SCI TXI 8 SCI TEI 9 FRT ICI  10 FRT OCI  11 FRT OVI
//      The core weighs the winner against NMI and IRL.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_intc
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
    output logic [31:0]   o_pb_rdat,            // Read data (0 when not addressed)
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_nmi,                // NMI pin (ICR.NMIL)
    output logic          o_nmie,               // ICR.NMIE
    output logic          o_vecmd,              // ICR.VECMD
    input  wire  [11:0]   i_req,                // Module requests, by source number
    input  wire  [6:0]    i_vec_divu,           // VCRDIV bits 6-0
    output logic          o_mreq,               // Winner
    output logic [3:0]    o_mlvl,
    output logic [7:0]    o_mvec,
    output logic [3:0]    o_msrc
);
    logic [15:0]  r_icr, r_ipra, r_iprb, r_vcra, r_vcrb, r_vcrc, r_vcrd, r_vcrwdt;
    logic [7:0]   r_vcrdma0, r_vcrdma1;

    assign o_nmie  = r_icr[8];
    assign o_vecmd = r_icr[0];

    //-----------------------------------------------------------------------------------
    // Register access, by longword
    //-----------------------------------------------------------------------------------
    wire  [6:0]   w_lw = i_pb_adr[8:2];
    wire  [15:0]  w_icr_rd = {i_nmi, r_icr[14:0]};
    always_comb begin
        unique case (w_lw)
            7'h18:   o_pb_rdat = {r_iprb, r_vcra};
            7'h19:   o_pb_rdat = {r_vcrb, r_vcrc};
            7'h1A:   o_pb_rdat = {r_vcrd, 16'h0};
            7'h38:   o_pb_rdat = {w_icr_rd, r_ipra};
            7'h39:   o_pb_rdat = {r_vcrwdt, 16'h0};
            7'h68:   o_pb_rdat = {24'h0, r_vcrdma0};
            7'h6A:   o_pb_rdat = {24'h0, r_vcrdma1};
            default: o_pb_rdat = 32'h0;
        endcase
        if (!i_pb_req) o_pb_rdat = 32'h0;
    end

    // Merge a write into a 16-bit register in the upper (hi) or lower half
    function automatic logic [15:0] wr16(input logic [15:0] old, input logic hi,
                                         input logic [15:0] mask);
        logic [15:0] d;
        logic [1:0]  be;
        d  = hi ? i_pb_wdat[31:16] : i_pb_wdat[15:0];
        be = hi ? i_pb_be[3:2] : i_pb_be[1:0];
        wr16 = old;
        if (be[1]) wr16[15:8] = (old[15:8] & ~mask[15:8]) | (d[15:8] & mask[15:8]);
        if (be[0]) wr16[7:0]  = (old[7:0]  & ~mask[7:0])  | (d[7:0]  & mask[7:0]);
    endfunction

    wire          w_wr = i_ce && i_pb_req && i_pb_we;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_icr <= '0; r_ipra <= '0; r_iprb <= '0; r_vcra <= '0; r_vcrb <= '0;
            r_vcrc <= '0; r_vcrd <= '0; r_vcrwdt <= '0; r_vcrdma0 <= '0; r_vcrdma1 <= '0;
        end else if (w_wr) begin
            unique case (w_lw)
                7'h18: begin r_iprb <= wr16(r_iprb, 1, 16'hFF00);
                             r_vcra <= wr16(r_vcra, 0, 16'h7F7F); end
                7'h19: begin r_vcrb <= wr16(r_vcrb, 1, 16'h7F7F);
                             r_vcrc <= wr16(r_vcrc, 0, 16'h7F7F); end
                7'h1A:       r_vcrd <= wr16(r_vcrd, 1, 16'h7F00);
                7'h38: begin r_icr  <= wr16(r_icr,  1, 16'h0101);
                             r_ipra <= wr16(r_ipra, 0, 16'hFFF0); end
                7'h39:       r_vcrwdt <= wr16(r_vcrwdt, 1, 16'h7F7F);
                7'h68: if (i_pb_be[0]) r_vcrdma0 <= i_pb_wdat[7:0];
                7'h6A: if (i_pb_be[0]) r_vcrdma1 <= i_pb_wdat[7:0];
                default: ;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Arbitration
    //-----------------------------------------------------------------------------------
    logic [3:0]   w_lvl [12];
    logic [7:0]   w_vec [12];
    always_comb begin
        w_lvl[0]  = r_ipra[15:12]; w_vec[0]  = {1'b0, i_vec_divu};
        w_lvl[1]  = r_ipra[11:8];  w_vec[1]  = r_vcrdma0;
        w_lvl[2]  = r_ipra[11:8];  w_vec[2]  = r_vcrdma1;
        w_lvl[3]  = r_ipra[7:4];   w_vec[3]  = {1'b0, r_vcrwdt[14:8]};
        w_lvl[4]  = r_ipra[7:4];   w_vec[4]  = {1'b0, r_vcrwdt[6:0]};
        w_lvl[5]  = r_iprb[15:12]; w_vec[5]  = {1'b0, r_vcra[14:8]};
        w_lvl[6]  = r_iprb[15:12]; w_vec[6]  = {1'b0, r_vcra[6:0]};
        w_lvl[7]  = r_iprb[15:12]; w_vec[7]  = {1'b0, r_vcrb[14:8]};
        w_lvl[8]  = r_iprb[15:12]; w_vec[8]  = {1'b0, r_vcrb[6:0]};
        w_lvl[9]  = r_iprb[11:8];  w_vec[9]  = {1'b0, r_vcrc[14:8]};
        w_lvl[10] = r_iprb[11:8];  w_vec[10] = {1'b0, r_vcrc[6:0]};
        w_lvl[11] = r_iprb[11:8];  w_vec[11] = {1'b0, r_vcrd[14:8]};
        o_mreq = 1'b0; o_mlvl = '0; o_mvec = '0; o_msrc = '0;
        for (int i = 0; i < 12; i++) begin
            if (i_req[i] && w_lvl[i] > o_mlvl) begin           // level 0 never wins
                o_mreq = 1'b1; o_mlvl = w_lvl[i]; o_mvec = w_vec[i]; o_msrc = 4'(i);
            end
        end
    end

    wire unused = &{1'b0, r_icr[15], r_ipra[3:0], r_iprb[7:0], r_vcrd[7:0], r_vcrwdt[15],
                    r_vcrwdt[7], r_vcra[15], r_vcra[7], r_vcrb[15], r_vcrb[7], r_vcrc[15],
                    r_vcrc[7], r_vcrd[15], i_pb_adr[1:0], i_pb_wdat[31:8] & 24'h0};
endmodule
`default_nettype wire
