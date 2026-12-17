//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1_ejtag.sv
//  Module:      mips32_1_ejtag
//  Description:
//      The probe side of EJTAG 2.6 for mips32_1 (FEAT-086; the 4KEc map's step 11).
//      mips32_1 builds it when EJTAG = 1 (and not in the R3000A mode).
//
//      drseg (0xFF30_0000-0xFF3F_FFFF, debug mode, Debug.LSNM = 0; word accesses only).
//      The core decodes the segment and passes the low 20 bits here. Offsets:
//          0x0000          DCR    {ENM[29], DB[17], IB[16], INTE[4], NMIE[3], NMIP[2],
//                                  SRE[1], PE[0]}; INTE, NMIE and SRE R/W (reset 1)
//          0x1000          IBS    {ASIDsup[30] = 1, BCN[27:24] = IBRK, BS[3:0]}
//          0x1100 + 0x100n IBAn   address
//          0x1108 + 0x100n IBMn   address mask: 1 = the bit is not compared
//          0x1110 + 0x100n IBASIDn {ASID[7:0]}
//          0x1118 + 0x100n IBCn   {ASIDuse[23], TE[2], BE[0]} (TE, BE reset 0)
//      An offset with no register reads 0 and ignores writes. A BS bit is written as 0 to
//      clear it; writing 1 leaves it.
//
//      Instruction breakpoint n matches the instruction in EX when
//          (!ASIDuse || ASID == EntryHi.ASID) && (((PC ^ IBAn) & ~IBMn) == 0)
//      PC carries the ISA mode in bit 0 (1 for MIPS16e), as the 4KEc's does. With BE
//      the match raises a debug instruction break (DIB), precise, before the instruction
//      does anything; with TE it only sets BS[n] (a triggerpoint). BS[n] is set, for each
//      matching breakpoint with BE or TE, when its instruction is taken by DIB or leaves
//      EX (ib_commit). Breakpoints are never evaluated in debug mode.
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none

module mips32_1_ejtag #(
    parameter int IBRK       = 4,      // instruction breakpoints: 0, 2 or 4
    parameter bit BIG_ENDIAN = 1'b0    // DCR.ENM
) (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_srst,         // soft reset taken: DCR to its reset value

    // drseg access from EX (the core qualifies it: debug mode, LSNM = 0, segment hit)
    input  wire         i_dr_rd,        // load (read data used this cycle)
    input  wire         i_dr_wr,        // store commits this cycle
    input  wire [19:0]  i_dr_addr,      // offset in drseg
    input  wire [31:0]  i_dr_wdata,
    output logic [31:0] o_dr_rdata,

    // Debug Control Register
    input  wire         i_nmi_pend,     // DCR.NMIP
    input  wire         i_probe_en,     // DCR.PE (ECR.ProbEn; 0 until the TAP is built)
    output wire         o_dcr_inte,     // interrupts allowed outside debug mode
    output wire         o_dcr_nmie,     // NMI allowed outside debug mode
    output wire         o_dcr_sre,      // soft reset enable (EJ_SRstE)

    // Instruction breakpoints
    input  wire [31:0]  i_ib_pc,        // PC of the instruction in EX, ISA mode in bit 0
    input  wire [7:0]   i_asid,         // EntryHi.ASID
    input  wire         i_ib_eval,      // EX holds an instruction to compare (valid, not debug mode)
    input  wire         i_ib_commit,    // that instruction is taken by DIB or leaves EX
    output wire         o_ib_brk        // a breakpoint with BE matches: take DIB
);
    localparam int NI = (IBRK > 0) ? IBRK : 1;

    initial if (!((IBRK == 0) || (IBRK == 2) || (IBRK == 4)))
        $fatal(1, "mips32_1_ejtag: IBRK must be 0, 2 or 4 (it is %0d)", IBRK);

    //-----------------------------------------------------------------------------------
    // Debug Control Register
    //-----------------------------------------------------------------------------------
    logic r_inte, r_nmie, r_sre;
    wire  w_dcr_wr = i_dr_wr && (i_dr_addr == 20'h0_0000);
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)    {r_inte, r_nmie, r_sre} <= 3'b111;
        else if (i_srst) {r_inte, r_nmie, r_sre} <= 3'b111;
        else if (w_dcr_wr) begin
            r_inte <= i_dr_wdata[4];
            r_nmie <= i_dr_wdata[3];
            r_sre  <= i_dr_wdata[1];
        end
    assign o_dcr_inte = r_inte;
    assign o_dcr_nmie = r_nmie;
    assign o_dcr_sre  = r_sre;
    wire [31:0] w_dcr = {2'b00, BIG_ENDIAN, 11'd0, 1'b0 /* DB */, (IBRK > 0), 11'd0,
                         r_inte, r_nmie, i_nmi_pend, r_sre, i_probe_en};

    //-----------------------------------------------------------------------------------
    // Instruction breakpoints
    //-----------------------------------------------------------------------------------
    logic [31:0] r_iba    [NI];
    logic [31:0] r_ibm    [NI];
    logic [7:0]  r_ibasid [NI];
    logic        r_ibc_asid [NI];
    logic        r_ibc_te   [NI];
    logic        r_ibc_be   [NI];
    logic [3:0]  r_ibs_bs;
    logic [NI-1:0] w_ib_match;

    for (genvar n = 0; n < NI; n++) begin : g_ib
        // Breakpoint n's registers are at offset 0x1100 + 0x100n: offset[19:8] = 0x011 + n
        assign w_ib_match[n] = (IBRK > n)
                               && (!r_ibc_asid[n] || (r_ibasid[n] == i_asid))
                               && (((i_ib_pc ^ r_iba[n]) & ~r_ibm[n]) == 32'd0);
        always_ff @(posedge i_clk or negedge i_rst_n)
            if (!i_rst_n) begin
                r_iba[n]      <= 32'd0;
                r_ibm[n]      <= 32'd0;
                r_ibasid[n]   <= 8'd0;
                r_ibc_asid[n] <= 1'b0;
                r_ibc_te[n]   <= 1'b0;
                r_ibc_be[n]   <= 1'b0;
            end else if (i_dr_wr && (IBRK > n) && (i_dr_addr[19:8] == 12'(12'h011 + n))) begin
                case (i_dr_addr[7:0])
                    8'h00: r_iba[n]    <= i_dr_wdata;
                    8'h08: r_ibm[n]    <= i_dr_wdata;
                    8'h10: r_ibasid[n] <= i_dr_wdata[7:0];
                    8'h18: begin
                        r_ibc_asid[n] <= i_dr_wdata[23];
                        r_ibc_te[n]   <= i_dr_wdata[2];
                        r_ibc_be[n]   <= i_dr_wdata[0];
                    end
                    default: ;
                endcase
            end
    end

    logic [NI-1:0] w_ib_be, w_ib_hit;
    always_comb
        for (int n = 0; n < NI; n++) begin
            w_ib_be[n]  = w_ib_match[n] && r_ibc_be[n];
            w_ib_hit[n] = w_ib_match[n] && (r_ibc_be[n] || r_ibc_te[n]);
        end
    assign o_ib_brk = i_ib_eval && (|w_ib_be);

    wire w_ibs_wr = i_dr_wr && (i_dr_addr == 20'h0_1000);
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) r_ibs_bs <= 4'd0;
        else          r_ibs_bs <= (w_ibs_wr ? (r_ibs_bs & i_dr_wdata[3:0]) : r_ibs_bs)
                                  | ((i_ib_eval && i_ib_commit) ? 4'(w_ib_hit) : 4'd0);
    wire [31:0] w_ibs = {1'b0, 1'b1 /* ASIDsup */, 2'b00, 4'(IBRK), 20'd0,
                         r_ibs_bs & 4'((1 << IBRK) - 1)};

    //-----------------------------------------------------------------------------------
    // drseg read
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_dr_rdata = 32'd0;
        if (i_dr_rd) begin
            if (i_dr_addr == 20'h0_0000)      o_dr_rdata = w_dcr;
            else if (i_dr_addr == 20'h0_1000) o_dr_rdata = (IBRK > 0) ? w_ibs : 32'd0;
            else
                for (int n = 0; n < NI; n++)
                    if ((IBRK > n) && (i_dr_addr[19:8] == 12'(12'h011 + n)))
                        case (i_dr_addr[7:0])
                            8'h00: o_dr_rdata = r_iba[n];
                            8'h08: o_dr_rdata = r_ibm[n];
                            8'h10: o_dr_rdata = {24'd0, r_ibasid[n]};
                            8'h18: o_dr_rdata = {8'd0, r_ibc_asid[n], 20'd0, r_ibc_te[n], 1'b0, r_ibc_be[n]};
                            default: ;
                        endcase
        end
    end
endmodule : mips32_1_ejtag
`default_nettype wire
