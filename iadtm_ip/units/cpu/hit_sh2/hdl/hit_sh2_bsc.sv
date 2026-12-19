//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2_bsc.sv
//  Module:      hit_sh2_bsc
//  Description:
//      SH7604 bus state controller registers (HM section 7.2): 16-bit registers in
//      longwords, the upper half reading 0; a 16-bit read at the address + 2.
//
//          H'FFFFFFE0 BCR1   MASTER (read-only: 0 = master) and bits 12-4, 2-0  (H'03F0)
//          H'FFFFFFE4 BCR2   bits 7-2                                            (H'00FC)
//          H'FFFFFFE8 WCR    all bits                                            (H'AAFF)
//          H'FFFFFFEC MCR    bits 15-9, 7-2                                      (H'0000)
//          H'FFFFFFF0 RTCSR  CMF (cleared by reading 1, then writing 0), CMIE,
//                            CKS2-0                                              (H'0000)
//          H'FFFFFFF4 RTCNT  bits 7-0                                            (H'0000)
//          H'FFFFFFF8 RTCOR  bits 7-0                                            (H'0000)
//
//      Only a longword write whose upper 16 bits are H'A55A writes (HM 7.1.4); a
//      16-bit write does nothing. The registers do not change the external bus: on the
//      Saturn its timing is the system's. The refresh timer runs: RTCNT counts at
//      CLK/4 ... CLK/4096 (CKS; 0 stops it); a count that reaches RTCOR sets CMF and
//      clears RTCNT, so RTCNT runs 0 to RTCOR - 1. CMI = CMF & CMIE.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_bsc
#(  parameter bit         MASTER = 1'b1         // MD5: master
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // CPU clock enable (CLK)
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
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cmi                 // Refresh compare match
);
    logic [15:0]  r_bcr1, r_bcr2, r_wcr, r_mcr;
    logic [7:0]   r_rtcsr, r_rtcnt, r_rtcor;    // RTCSR: CMF CMIE CKS2-0 0 0 0
    logic [11:0]  r_pre;
    logic         r_rdcmf;

    wire  [6:0]   w_lw  = i_pb_adr[8:2];
    wire          w_adr = w_lw >= 7'h78 && w_lw <= 7'h7E;
    wire          w_sel = i_pb_req && w_adr;
    wire          w_rd  = i_ce && w_sel && !i_pb_we;
    wire          w_wr  = i_ce && w_sel && i_pb_we && i_pb_be == 4'hF &&
                          i_pb_wdat[31:16] == 16'hA55A;

    always_comb begin
        o_pb_rdat = 32'h0;
        if (w_adr) begin
            unique case (w_lw)
                7'h78:   o_pb_rdat = {16'h0, !MASTER, r_bcr1[14:0]};
                7'h79:   o_pb_rdat = {16'h0, r_bcr2};
                7'h7A:   o_pb_rdat = {16'h0, r_wcr};
                7'h7B:   o_pb_rdat = {16'h0, r_mcr};
                7'h7C:   o_pb_rdat = {24'h0, r_rtcsr};
                7'h7D:   o_pb_rdat = {24'h0, r_rtcnt};
                7'h7E:   o_pb_rdat = {24'h0, r_rtcor};
                default: ;
            endcase
        end
    end

    logic         w_tick;
    always_comb begin
        unique case (r_rtcsr[5:3])
            3'd0:    w_tick = 1'b0;
            3'd1:    w_tick = r_pre[1:0]  == '1;
            3'd2:    w_tick = r_pre[3:0]  == '1;
            3'd3:    w_tick = r_pre[5:0]  == '1;
            3'd4:    w_tick = r_pre[7:0]  == '1;
            3'd5:    w_tick = r_pre[9:0]  == '1;
            3'd6:    w_tick = r_pre[10:0] == '1;
            default: w_tick = r_pre[11:0] == '1;
        endcase
    end
    wire  [7:0]   w_inc   = r_rtcnt + 8'd1;
    wire          w_match = w_tick && w_inc == r_rtcor;

    assign o_cmi = r_rtcsr[7] && r_rtcsr[6];

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_bcr1 <= 16'h03F0; r_bcr2 <= 16'h00FC; r_wcr <= 16'hAAFF; r_mcr <= 16'h0000;
            r_rtcsr <= '0; r_rtcnt <= '0; r_rtcor <= '0; r_pre <= '0; r_rdcmf <= 1'b0;
        end else if (i_ce) begin
            r_pre <= r_pre + 12'd1;
            if (w_tick) r_rtcnt <= w_match ? 8'h00 : w_inc;
            if (w_match) r_rtcsr[7] <= 1'b1;
            if (w_rd && w_lw == 7'h7C && r_rtcsr[7]) r_rdcmf <= 1'b1;
            if (w_wr) begin
                unique case (w_lw)
                    7'h78: r_bcr1 <= i_pb_wdat[15:0] & 16'h1FF7;
                    7'h79: r_bcr2 <= i_pb_wdat[15:0] & 16'h00FC;
                    7'h7A: r_wcr  <= i_pb_wdat[15:0];
                    7'h7B: r_mcr  <= i_pb_wdat[15:0] & 16'hFEFC;
                    7'h7C: begin
                        r_rtcsr[6:3] <= i_pb_wdat[6:3];
                        if (!i_pb_wdat[7] && r_rdcmf) r_rtcsr[7] <= w_match;
                        r_rdcmf <= 1'b0;
                    end
                    7'h7D: r_rtcnt <= i_pb_wdat[7:0];
                    7'h7E: r_rtcor <= i_pb_wdat[7:0];
                    default: ;
                endcase
            end
        end
    end

    wire unused = &{1'b0, i_pb_adr[1:0], r_bcr1[15], r_rtcsr[2:0]};
endmodule
`default_nettype wire
