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
//
//          0x2000          DBS    {ASIDsup[30] = 1, BCN[27:24] = DBRK, BS[1:0]}
//          0x2100 + 0x100n DBAn   address
//          0x2108 + 0x100n DBMn   address mask: 1 = the bit is not compared
//          0x2110 + 0x100n DBASIDn {ASID[7:0]}
//          0x2118 + 0x100n DBCn   {ASIDuse[23], BAI[17:14], NoSB[13], NoLB[12], BLM[7:4],
//                                  TE[2], BE[0]} (TE, BE reset 0)
//          0x2120 + 0x100n DBVn   value
//
//      Data breakpoint n matches a load or store in EX (EJTAG 2.6; the 4K manual 9.2.5.2):
//          type  = load ? !NoLB : !NoSB
//          addr  = (!ASIDuse || ASID == DBASIDn) && (((VA ^ DBAn) & ~DBMn) == 0)
//                  && ((~BAI & BYTELANE) != 0)
//          novc  = (BYTELANE & ~BLM & ~BAI) == 0     (no value compare)
//          value = every lane in BYTELANE & ~BLM & ~BAI equals DBVn's
//          match = type && addr && (novc || value)
//      BYTELANE is the bus lanes the access covers, and the value the data on them, as
//      data_memory puts them on the bus (endianness included), not the register. A
//      store's value is known in EX, so every store match is decided there, as is a load
//      match without value compare. A load with value compare is decided once its read
//      returns (i_db_ld_done, data_memory's holdoff cycle, with the bus word in
//      i_db_rdata): the read has happened, but the register is not written. BS[n] is set,
//      for each match with BE or TE, when the instruction is taken by a debug exception or
//      leaves EX (i_db_commit).
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none
import mips32_1_hdl_pkg::*;

module mips32_1_ejtag #(
    parameter int IBRK       = 4,      // instruction breakpoints: 0, 2 or 4
    parameter int DBRK       = 2,      // data breakpoints: 0, 1 or 2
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
    output wire         o_ib_brk,       // a breakpoint with BE matches: take DIB
    // Data breakpoints
    input  wire         i_db_load,      // EX holds a load to compare (valid, not debug mode)
    input  wire         i_db_store,     // EX holds a store to compare
    input  wire [5:0]   i_db_op,        // its opcode (sets the byte lanes)
    input  wire [31:0]  i_db_va,        // its virtual address
    input  wire [31:0]  i_db_wdata,     // a store's register value (rt)
    input  wire         i_db_ld_done,   // the load's read returned: i_db_rdata is valid
    input  wire [31:0]  i_db_rdata,     // the bus word the load read
    input  wire         i_db_commit,    // it is taken by a debug exception or leaves EX
    output wire         o_db_brk        // a data breakpoint with BE matches: take DDBL/DDBS
);
    localparam int NI = (IBRK > 0) ? IBRK : 1;

    localparam int ND = (DBRK > 0) ? DBRK : 1;
    initial if (!((IBRK == 0) || (IBRK == 2) || (IBRK == 4)))
        $fatal(1, "mips32_1_ejtag: IBRK must be 0, 2 or 4 (it is %0d)", IBRK);
    initial if (!((DBRK == 0) || (DBRK == 1) || (DBRK == 2)))
        $fatal(1, "mips32_1_ejtag: DBRK must be 0, 1 or 2 (it is %0d)", DBRK);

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
    wire [31:0] w_dcr = {2'b00, BIG_ENDIAN, 11'd0, (DBRK > 0), (IBRK > 0), 11'd0,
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
    // Data breakpoints
    //-----------------------------------------------------------------------------------
    // The bus lanes an access covers and a store's data on them, as data_memory forms
    // them: a big-endian sub-word or unaligned access swizzles the low address bits.
    logic [1:0]  w_m;           // lane address
    logic [3:0]  w_lanes;       // BYTELANE
    logic [31:0] w_wlane;       // store data on its lanes
    always_comb begin
        logic [1:0] swz;
        swz = 2'b00;
        if (BIG_ENDIAN)
            case (i_db_op)
                LB_OP, LBU_OP, SB_OP, LWL_OP, LWR_OP, SWL_OP, SWR_OP: swz = 2'b11;
                LH_OP, LHU_OP, SH_OP:                                  swz = 2'b10;
                default: ;
            endcase
        w_m = i_db_va[1:0] ^ swz;
        case (i_db_op)
            LB_OP, LBU_OP, SB_OP: w_lanes = 4'b0001 << w_m;
            LH_OP, LHU_OP, SH_OP: w_lanes = w_m[1] ? 4'b1100 : 4'b0011;
            LWL_OP, SWL_OP:       w_lanes = 4'b1111 >> (2'd3 - w_m);
            LWR_OP, SWR_OP:       w_lanes = 4'b1111 << w_m;
            default:              w_lanes = 4'b1111;
        endcase
        case (i_db_op)
            SB_OP:   w_wlane = {4{i_db_wdata[7:0]}};
            SH_OP:   w_wlane = {2{i_db_wdata[15:0]}};
            SWL_OP:  w_wlane = i_db_wdata >> {(2'd3 - w_m), 3'b000};
            SWR_OP:  w_wlane = i_db_wdata << {w_m, 3'b000};
            default: w_wlane = i_db_wdata;
        endcase
    end
    wire [31:0] w_dval = i_db_store ? w_wlane : i_db_rdata;

    logic [31:0] r_dba    [ND];
    logic [31:0] r_dbm    [ND];
    logic [7:0]  r_dbasid [ND];
    logic [31:0] r_dbv    [ND];
    logic        r_dbc_asid [ND];
    logic [3:0]  r_dbc_bai  [ND];
    logic        r_dbc_nosb [ND];
    logic        r_dbc_nolb [ND];
    logic [3:0]  r_dbc_blm  [ND];
    logic        r_dbc_te   [ND];
    logic        r_dbc_be   [ND];
    logic [1:0]  r_dbs_bs;
    logic [ND-1:0] w_db_match;
    for (genvar n = 0; n < ND; n++) begin : g_db
        // Breakpoint n's registers are at offset 0x2100 + 0x100n: offset[19:8] = 0x021 + n
        wire       w_type = (i_db_load && !r_dbc_nolb[n]) || (i_db_store && !r_dbc_nosb[n]);
        wire       w_addr = (!r_dbc_asid[n] || (r_dbasid[n] == i_asid))
                            && (((i_db_va ^ r_dba[n]) & ~r_dbm[n]) == 32'd0)
                            && ((~r_dbc_bai[n] & w_lanes) != 4'd0);
        wire [3:0] w_cmp  = w_lanes & ~r_dbc_blm[n] & ~r_dbc_bai[n];   // lanes compared
        wire       w_novc = (w_cmp == 4'd0);
        logic [3:0] w_veq;
        always_comb
            for (int b = 0; b < 4; b++)
                w_veq[b] = (w_dval[8*b +: 8] == r_dbv[n][8*b +: 8]);
        // A load's value is there only once its read returns
        wire       w_value = ((w_cmp & ~w_veq) == 4'd0) && (i_db_store || i_db_ld_done);
        assign w_db_match[n] = (DBRK > n) && w_type && w_addr && (w_novc || w_value);
        always_ff @(posedge i_clk or negedge i_rst_n)
            if (!i_rst_n) begin
                r_dba[n]      <= 32'd0;
                r_dbm[n]      <= 32'd0;
                r_dbasid[n]   <= 8'd0;
                r_dbv[n]      <= 32'd0;
                r_dbc_asid[n] <= 1'b0;
                r_dbc_bai[n]  <= 4'd0;
                r_dbc_nosb[n] <= 1'b0;
                r_dbc_nolb[n] <= 1'b0;
                r_dbc_blm[n]  <= 4'd0;
                r_dbc_te[n]   <= 1'b0;
                r_dbc_be[n]   <= 1'b0;
            end else if (i_dr_wr && (DBRK > n) && (i_dr_addr[19:8] == 12'(12'h021 + n))) begin
                case (i_dr_addr[7:0])
                    8'h00: r_dba[n]    <= i_dr_wdata;
                    8'h08: r_dbm[n]    <= i_dr_wdata;
                    8'h10: r_dbasid[n] <= i_dr_wdata[7:0];
                    8'h18: begin
                        r_dbc_asid[n] <= i_dr_wdata[23];
                        r_dbc_bai[n]  <= i_dr_wdata[17:14];
                        r_dbc_nosb[n] <= i_dr_wdata[13];
                        r_dbc_nolb[n] <= i_dr_wdata[12];
                        r_dbc_blm[n]  <= i_dr_wdata[7:4];
                        r_dbc_te[n]   <= i_dr_wdata[2];
                        r_dbc_be[n]   <= i_dr_wdata[0];
                    end
                    8'h20: r_dbv[n]    <= i_dr_wdata;
                    default: ;
                endcase
            end
    end
    logic [ND-1:0] w_db_be, w_db_hit;
    always_comb
        for (int n = 0; n < ND; n++) begin
            w_db_be[n]  = w_db_match[n] && r_dbc_be[n];
            w_db_hit[n] = w_db_match[n] && (r_dbc_be[n] || r_dbc_te[n]);
        end
    assign o_db_brk = (i_db_load || i_db_store) && (|w_db_be);
    wire w_dbs_wr = i_dr_wr && (i_dr_addr == 20'h0_2000);
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) r_dbs_bs <= 2'd0;
        else          r_dbs_bs <= (w_dbs_wr ? (r_dbs_bs & i_dr_wdata[1:0]) : r_dbs_bs)
                                  | (((i_db_load || i_db_store) && i_db_commit) ? 2'(w_db_hit) : 2'd0);
    wire [31:0] w_dbs = {1'b0, 1'b1 /* ASIDsup */, 2'b00, 4'(DBRK), 22'd0,
                         r_dbs_bs & 2'((1 << DBRK) - 1)};

    //-----------------------------------------------------------------------------------
    // drseg read
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_dr_rdata = 32'd0;
        if (i_dr_rd) begin
            if (i_dr_addr == 20'h0_0000)      o_dr_rdata = w_dcr;
            else if (i_dr_addr == 20'h0_1000) o_dr_rdata = (IBRK > 0) ? w_ibs : 32'd0;
            else if (i_dr_addr == 20'h0_2000) o_dr_rdata = (DBRK > 0) ? w_dbs : 32'd0;
            else if (i_dr_addr[19:12] == 8'h02) begin
                for (int n = 0; n < ND; n++)
                    if ((DBRK > n) && (i_dr_addr[19:8] == 12'(12'h021 + n)))
                        case (i_dr_addr[7:0])
                            8'h00: o_dr_rdata = r_dba[n];
                            8'h08: o_dr_rdata = r_dbm[n];
                            8'h10: o_dr_rdata = {24'd0, r_dbasid[n]};
                            8'h18: o_dr_rdata = {8'd0, r_dbc_asid[n], 5'd0, r_dbc_bai[n],
                                                 r_dbc_nosb[n], r_dbc_nolb[n], 4'd0,
                                                 r_dbc_blm[n], 1'b0, r_dbc_te[n], 1'b0,
                                                 r_dbc_be[n]};
                            8'h20: o_dr_rdata = r_dbv[n];
                            default: ;
                        endcase
            end else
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
