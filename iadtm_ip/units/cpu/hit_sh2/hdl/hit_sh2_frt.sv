//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2_frt.sv
//  Module:      hit_sh2_frt
//  Description:
//      SH7604 16-bit free-running timer (HM section 11). Byte registers:
//
//          H'FFFFFE10 TIER   ICIE OCIAE OCIBE OVIE; bit 0 reads 1     (H'01)
//          H'FFFFFE11 FTCSR  ICF OCFA OCFB OVF (cleared by reading 1, then writing 0),
//                            CCLRA                                       (H'00)
//          H'FFFFFE12 FRC    high, low (through TEMP)                    (H'0000)
//          H'FFFFFE14 OCRA/B high, low; TOCR.OCRS picks; writes through
//                            TEMP, reads direct                          (H'FFFF)
//          H'FFFFFE16 TCR    IEDG, CKS1-0                                (H'00)
//          H'FFFFFE17 TOCR   OCRS, OLVLA, OLVLB; bits 7-5 read 1         (H'E0)
//          H'FFFFFE18 ICR    high, low (through TEMP)                    (H'0000)
//
//      TEMP (HM 11.3): writing a high byte keeps it in TEMP and writing the low byte
//      writes both; reading FRC's or ICR's high byte puts the low byte in TEMP, which
//      the low byte's read returns. A word access moves both bytes at once.
//
//      FRC counts at phi/8, phi/32 or phi/128 (i_ce is phi); CKS = 3, the external
//      clock FTCI, never counts: the Saturn leaves it unconnected. OCFA and OCFB set
//      when FRC counts to OCRA or OCRB; with CCLRA the count after OCRA is 0, so FRC
//      runs 0 to OCRA. OVF sets on H'FFFF to 0. An edge on i_fti (falling, or rising
//      with TCR.IEDG) copies FRC to ICR and sets ICF. The FTOA/FTOB outputs are not
//      pins on the Saturn and are not modelled.
//
//      Interrupts: ICI = ICF & ICIE, OCI = OCFA & OCIAE | OCFB & OCIBE, OVI = OVF & OVIE.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_frt
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // CPU clock enable (phi)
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
    //------------------------------------------//---------------------------------------
    // Pins and interrupts                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_fti,                // Input capture pin
    output logic          o_ici,
    output logic          o_oci,
    output logic          o_ovi
);
    logic [7:0]   r_tier, r_tcr, r_tocr, r_temp;
    logic         r_icf, r_ocfa, r_ocfb, r_ovf, r_cclra;
    logic [3:0]   r_rd1;                        // ICF OCFA OCFB OVF read as 1
    logic [15:0]  r_frc, r_ocra, r_ocrb, r_icr;
    logic [6:0]   r_pre;
    logic [1:0]   r_fti;                        // synchronizer

    //-----------------------------------------------------------------------------------
    // Access
    //-----------------------------------------------------------------------------------
    wire  [6:0]   w_lw  = i_pb_adr[8:2];
    wire          w_adr = w_lw == 7'h04 || w_lw == 7'h05 || w_lw == 7'h06;
    wire          w_sel = i_pb_req && w_adr;
    wire          w_rd  = i_ce && w_sel && !i_pb_we;
    wire          w_wr  = i_ce && w_sel && i_pb_we;
    wire  [7:0]   w_ftcsr = {r_icf, 3'b000, r_ocfa, r_ocfb, r_ovf, r_cclra};
    wire  [15:0]  w_ocr   = r_tocr[4] ? r_ocrb : r_ocra;

    always_comb begin
        o_pb_rdat = 32'h0;
        if (w_adr) begin
            unique case (w_lw)
                7'h04: o_pb_rdat = {r_tier | 8'h01, w_ftcsr, r_frc[15:8],
                                    i_pb_be[1] ? r_frc[7:0] : r_temp};
                7'h05: o_pb_rdat = {w_ocr, r_tcr, r_tocr | 8'hE0};
                7'h06: o_pb_rdat = {r_icr[15:8], i_pb_be[3] ? r_icr[7:0] : r_temp, 16'h0};
                default: ;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Counting
    //-----------------------------------------------------------------------------------
    logic         w_tick;
    always_comb begin
        unique case (r_tcr[1:0])
            2'd0:    w_tick = r_pre[2:0] == 3'h7;
            2'd1:    w_tick = r_pre[4:0] == 5'h1F;
            2'd2:    w_tick = r_pre[6:0] == 7'h7F;
            default: w_tick = 1'b0;                 // FTCI: not connected
        endcase
    end
    wire  [15:0]  w_next  = (r_cclra && r_frc == r_ocra) ? 16'h0 : r_frc + 16'd1;
    wire          w_edge  = r_tcr[7] ? (r_fti == 2'b01) : (r_fti == 2'b10);

    assign o_ici = r_icf && r_tier[7];
    assign o_oci = (r_ocfa && r_tier[3]) || (r_ocfb && r_tier[2]);
    assign o_ovi = r_ovf && r_tier[1];

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_tier <= 8'h01; r_tcr <= 8'h00; r_tocr <= 8'hE0; r_temp <= 8'h00;
            r_icf <= 1'b0; r_ocfa <= 1'b0; r_ocfb <= 1'b0; r_ovf <= 1'b0; r_cclra <= 1'b0;
            r_rd1 <= '0; r_frc <= '0; r_ocra <= 16'hFFFF; r_ocrb <= 16'hFFFF; r_icr <= '0;
            r_pre <= '0; r_fti <= 2'b11;
        end else begin
            if (i_ce) begin
                r_fti <= {r_fti[0], i_fti};     // sampled per SH-2 clock: an edge is seen
                r_pre <= r_pre + 7'd1;
                if (w_tick) begin
                    r_frc <= w_next;
                    if (r_frc == 16'hFFFF && w_next == 16'h0) r_ovf <= 1'b1;
                    if (w_next == r_ocra) r_ocfa <= 1'b1;
                    if (w_next == r_ocrb) r_ocfb <= 1'b1;
                end
                if (w_edge) begin
                    r_icr <= r_frc;
                    r_icf <= 1'b1;
                end
                // Reads: TEMP, and which flags were seen as 1
                if (w_rd) begin
                    if (w_lw == 7'h04 && i_pb_be[2])
                        r_rd1 <= r_rd1 | {r_icf, r_ocfa, r_ocfb, r_ovf};
                    if (w_lw == 7'h04 && i_pb_be[1] && !i_pb_be[0]) r_temp <= r_frc[7:0];
                    if (w_lw == 7'h06 && i_pb_be[3] && !i_pb_be[2]) r_temp <= r_icr[7:0];
                end
                // Writes
                if (w_wr) begin
                    unique case (w_lw)
                        7'h04: begin
                            if (i_pb_be[3]) r_tier <= i_pb_wdat[31:24] & 8'h8E;
                            if (i_pb_be[2]) begin                   // FTCSR
                                r_cclra <= i_pb_wdat[16];
                                if (!i_pb_wdat[23] && r_rd1[3]) r_icf  <= w_edge;
                                if (!i_pb_wdat[19] && r_rd1[2])
                                    r_ocfa <= w_tick && w_next == r_ocra;
                                if (!i_pb_wdat[18] && r_rd1[1])
                                    r_ocfb <= w_tick && w_next == r_ocrb;
                                if (!i_pb_wdat[17] && r_rd1[0])
                                    r_ovf  <= w_tick && r_frc == 16'hFFFF && w_next == 16'h0;
                                r_rd1 <= '0;
                            end
                            if (i_pb_be[1] && i_pb_be[0]) r_frc  <= i_pb_wdat[15:0];
                            else if (i_pb_be[1])          r_temp <= i_pb_wdat[15:8];
                            else if (i_pb_be[0])          r_frc  <= {r_temp, i_pb_wdat[7:0]};
                        end
                        7'h05: begin
                            if (i_pb_be[3] && i_pb_be[2]) begin
                                if (r_tocr[4]) r_ocrb <= i_pb_wdat[31:16];
                                else           r_ocra <= i_pb_wdat[31:16];
                            end else if (i_pb_be[3]) begin
                                r_temp <= i_pb_wdat[31:24];
                            end else if (i_pb_be[2]) begin
                                if (r_tocr[4]) r_ocrb <= {r_temp, i_pb_wdat[23:16]};
                                else           r_ocra <= {r_temp, i_pb_wdat[23:16]};
                            end
                            if (i_pb_be[1]) r_tcr  <= i_pb_wdat[15:8] & 8'h83;
                            if (i_pb_be[0]) r_tocr <= (i_pb_wdat[7:0] & 8'h13) | 8'hE0;
                        end
                        default: ;                                  // ICR is read-only
                    endcase
                end
            end
        end
    end

    wire unused = &{1'b0, i_pb_adr[1:0], i_pb_wdat[22:20]};
endmodule
`default_nettype wire
