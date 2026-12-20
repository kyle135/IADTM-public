//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2_stubs.sv
//  Module:      hit_sh2_stubs
//  Description:
//      SH7604 registers kept for software that writes and reads them, with no function
//      behind them (Saturn software sets them up but does not use the modules):
//
//      SCI (HM section 13), only with SCI_REGS = 1 (hit_sh2's SCI = 0), bytes: SMR H'FFFFFE00 (H'00), BRR FE01 (H'FF), SCR FE02
//          (H'00), TDR FE03 (H'FF) read and write; SSR FE04 reads H'84 (TDRE and TEND:
//          the transmitter is always empty, so a polling program never waits) and
//          ignores writes; RDR FE05 reads 0. No serial port and no SCI interrupts.
//      SBYCR (HM 14.2.1) H'FFFFFE91: SBY, HIZ, MSTP4-0; bit 5 reads 0; reset H'00
//          (HIT_SH2_GATE2.md VERIFY G). SLEEP never enters standby.
//      UBC (HM section 6): fifteen 16-bit registers, H'0000 at reset, every bit
//          writable, 16- or 32-bit access: BARAH/BARAL H'FFFFFF40, BAMRAH/BAMRAL FF44,
//          BBRA FF48, BARBH/BARBL FF60, BAMRBH/BAMRBL FF64, BBRB FF68, BDRBH/BDRBL
//          FF70, BDMRBH/BDMRBL FF74, BRCR FF78. The halfword after BBRA, BBRB and BRCR
//          reads 0. No breaks.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_stubs
#(  parameter bit SCI_REGS = 1'b1             // 0: hit_sh2_sci has the SCI's registers
)  (   //------------------------------------------//---------------------------------------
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
    output logic [31:0]   o_pb_rdat             // Read data, by address alone (hit_sh2.sv)
);
    logic [7:0]   r_smr, r_brr, r_scr, r_tdr, r_sbycr;
    // UBC halfword cells, by longword: 0 FF40, 1 FF44, 2 FF48, 3 FF60, 4 FF64, 5 FF68,
    // 6 FF70, 7 FF74, 8 FF78; [0] the upper halfword, [1] the lower (where it exists)
    logic [15:0]  r_ubc [9][2];

    wire  [6:0]   w_lw = i_pb_adr[8:2];
    logic [3:0]   w_ubc;                        // which UBC longword (15 = none)
    logic         w_ubc2;                       // it has a lower halfword
    always_comb begin
        w_ubc2 = 1'b1;
        unique case (w_lw)
            7'h50:   w_ubc = 4'd0;
            7'h51:   w_ubc = 4'd1;
            7'h52:   begin w_ubc = 4'd2; w_ubc2 = 1'b0; end
            7'h58:   w_ubc = 4'd3;
            7'h59:   w_ubc = 4'd4;
            7'h5A:   begin w_ubc = 4'd5; w_ubc2 = 1'b0; end
            7'h5C:   w_ubc = 4'd6;
            7'h5D:   w_ubc = 4'd7;
            7'h5E:   begin w_ubc = 4'd8; w_ubc2 = 1'b0; end
            default: w_ubc = 4'd15;
        endcase
    end

    always_comb begin
        o_pb_rdat = 32'h0;
        if (w_lw == 7'h00 && SCI_REGS)      o_pb_rdat = {r_smr, r_brr, r_scr, r_tdr};
        else if (w_lw == 7'h01 && SCI_REGS) o_pb_rdat = 32'h8400_0000; // SSR, RDR
        else if (w_lw == 7'h24) o_pb_rdat = {8'h00, r_sbycr, 16'h0};  // H'FE91
        else if (w_ubc != 4'd15)
            o_pb_rdat = {r_ubc[w_ubc][0], w_ubc2 ? r_ubc[w_ubc][1] : 16'h0};
    end

    wire          w_wr = i_ce && i_pb_req && i_pb_we;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_smr <= 8'h00; r_brr <= 8'hFF; r_scr <= 8'h00; r_tdr <= 8'hFF; r_sbycr <= 8'h00;
            for (int i = 0; i < 9; i++) begin r_ubc[i][0] <= '0; r_ubc[i][1] <= '0; end
        end else if (w_wr) begin
            if (w_lw == 7'h00) begin
                if (i_pb_be[3]) r_smr <= i_pb_wdat[31:24];
                if (i_pb_be[2]) r_brr <= i_pb_wdat[23:16];
                if (i_pb_be[1]) r_scr <= i_pb_wdat[15:8];
                if (i_pb_be[0]) r_tdr <= i_pb_wdat[7:0];
            end
            if (w_lw == 7'h24 && i_pb_be[2]) r_sbycr <= i_pb_wdat[23:16] & 8'hDF;
            if (w_ubc != 4'd15) begin
                if (i_pb_be[3]) r_ubc[w_ubc][0][15:8] <= i_pb_wdat[31:24];
                if (i_pb_be[2]) r_ubc[w_ubc][0][7:0]  <= i_pb_wdat[23:16];
                if (w_ubc2 && i_pb_be[1]) r_ubc[w_ubc][1][15:8] <= i_pb_wdat[15:8];
                if (w_ubc2 && i_pb_be[0]) r_ubc[w_ubc][1][7:0]  <= i_pb_wdat[7:0];
            end
        end
    end

    wire unused = &{1'b0, i_pb_adr[1:0]};
endmodule
`default_nettype wire
