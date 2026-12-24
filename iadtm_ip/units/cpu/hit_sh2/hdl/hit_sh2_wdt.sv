//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2_wdt.sv
//  Module:      hit_sh2_wdt
//  Description:
//      SH7604 watchdog timer (HM section 12).
//
//          Read (bytes):  H'FFFFFE80 WTCSR   OVF WT/IT TME 1 1 CKS2-0       (H'18)
//                         H'FFFFFE81 WTCNT                                  (H'00)
//                         H'FFFFFE83 RSTCSR  WOVF RSTE RSTS 1 1 1 1 1       (H'1F)
//          Write (words): H'FFFFFE80 H'A5xx  WTCSR (OVF can only be cleared)
//                                    H'5Axx  WTCNT
//                         H'FFFFFE82 H'A500  clears WOVF
//                                    H'5Axx  RSTE, RSTS from bits 6-5
//
//      Writes of any other size or key are ignored (HM 12.2.4). WOVF clears only when
//      read as 1 and then written 0. OVF clears when written 0, read first or not
//      (VERIFY Q): the HM asks for the read, but Star Wars Arcade (32X) restarts its
//      interval timer in its ITI handler with H'A518 and never reads WTCSR, and it
//      runs on a console; with the HM's rule ITI would be taken again at once, for
//      ever. TME = 0 clears WTCNT and stops it.
//      WTCNT counts at phi/2, /64, /128, /256, /512, /1024, /4096 or /8192 (CKS); on
//      H'FF to 0 it sets OVF in interval mode (WT/IT = 0), which requests ITI, or WOVF
//      in watchdog mode. The watchdog's WDTOVF pin and internal reset are not modelled:
//      the Saturn uses neither.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_wdt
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
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_iti                 // Interval timer interrupt
);
    logic         r_ovf, r_wtit, r_tme, r_wovf, r_rste, r_rsts;
    logic [2:0]   r_cks;
    logic [7:0]   r_cnt;
    logic [12:0]  r_pre;
    logic         r_rdwovf;                     // WOVF read as 1

    wire          w_adr = i_pb_adr[8:2] == 7'h20;                // H'FFFFFE80-83
    wire          w_sel = i_pb_req && w_adr;
    wire          w_rd  = i_ce && w_sel && !i_pb_we;
    wire          w_wr  = i_ce && w_sel && i_pb_we;
    wire  [7:0]   w_wtcsr  = {r_ovf, r_wtit, r_tme, 2'b11, r_cks};
    wire  [7:0]   w_rstcsr = {r_wovf, r_rste, r_rsts, 5'b11111};

    assign o_pb_rdat = w_adr ? {w_wtcsr, r_cnt, 8'h00, w_rstcsr} : 32'h0;
    assign o_iti     = r_ovf;

    logic         w_tick;
    always_comb begin
        unique case (r_cks)
            3'd0:    w_tick = r_pre[0]    == 1'b1;
            3'd1:    w_tick = r_pre[5:0]  == '1;
            3'd2:    w_tick = r_pre[6:0]  == '1;
            3'd3:    w_tick = r_pre[7:0]  == '1;
            3'd4:    w_tick = r_pre[8:0]  == '1;
            3'd5:    w_tick = r_pre[9:0]  == '1;
            3'd6:    w_tick = r_pre[11:0] == '1;
            default: w_tick = r_pre[12:0] == '1;
        endcase
    end
    wire          w_ovfl = r_tme && w_tick && r_cnt == 8'hFF;

    // Word writes: the key in the upper byte of the word
    wire          w_whi = w_wr && i_pb_be == 4'b1100;           // H'FFFFFE80
    wire          w_wlo = w_wr && i_pb_be == 4'b0011;           // H'FFFFFE82

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_ovf <= 1'b0; r_wtit <= 1'b0; r_tme <= 1'b0; r_cks <= '0; r_cnt <= '0;
            r_wovf <= 1'b0; r_rste <= 1'b0; r_rsts <= 1'b0; r_pre <= '0;
            r_rdwovf <= 1'b0;
        end else if (i_ce) begin
            r_pre <= r_pre + 13'd1;
            if (r_tme && w_tick) r_cnt <= r_cnt + 8'd1;
            if (w_ovfl) begin
                if (r_wtit) r_wovf <= 1'b1;
                else        r_ovf  <= 1'b1;
            end
            if (w_rd) begin
                if (i_pb_be[0] && r_wovf) r_rdwovf <= 1'b1;
            end
            if (w_whi && i_pb_wdat[31:24] == 8'hA5) begin             // WTCSR
                if (!i_pb_wdat[23]) r_ovf <= w_ovfl && !r_wtit;     // VERIFY Q
                r_wtit  <= i_pb_wdat[22];
                r_tme   <= i_pb_wdat[21];
                r_cks   <= i_pb_wdat[18:16];
                if (!i_pb_wdat[21]) r_cnt <= 8'h00;
            end
            if (w_whi && i_pb_wdat[31:24] == 8'h5A) r_cnt <= i_pb_wdat[23:16];  // WTCNT
            if (w_wlo && i_pb_wdat[15:0] == 16'hA500) begin           // clear WOVF
                if (r_rdwovf) r_wovf <= w_ovfl && r_wtit;
                r_rdwovf <= 1'b0;
            end
            if (w_wlo && i_pb_wdat[15:8] == 8'h5A) begin              // RSTE, RSTS
                r_rste <= i_pb_wdat[6];
                r_rsts <= i_pb_wdat[5];
            end
        end
    end

    wire unused = &{1'b0, i_pb_adr[1:0], i_pb_wdat[20:19], i_pb_wdat[4:0], i_pb_wdat[7]};
endmodule
`default_nettype wire
