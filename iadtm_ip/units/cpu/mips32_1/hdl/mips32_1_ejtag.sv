//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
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
//
//      The probe (FEAT-086 11c): mips32_1_ejtag_tap, below, is the TAP on TCK. Here, on
//      the CPU clock, are its processor accesses. In debug mode with ProbEn, a transfer
//      either AHB master starts in dmseg (0xFF20_0000-0xFF2F_FFFF; for loads and stores
//      only with Debug.LSNM = 0) is taken here, not passed to the bus: the core holds it
//      off the external bus (o_*_block), and in its data phase (o_*_own) this unit
//      answers HREADY and HRDATA. The access goes to the probe one at a time (data
//      before fetch when both wait): PA Address = HADDR, PRnW = HWRITE, Psz from HSIZE
//      or, for a word beat with byte strobes, HWSTRB (a triple); a big-endian sub-word
//      address is given back its own low bits. The data phase ends when the probe writes
//      PrAcc = 0, with the PAD register as the read data.
//      ProbEn, ProbTrap and EjtagBrk come from the TAP through synchronizers. After a
//      reset, until the TAP has seen it, they take their reset values here (EJTAGBOOT's
//      if the TAP holds that indication). With EJTAGBOOT a reset breaks before any fetch
//      from memory: until that EjtagBrk is taken, every fetch is answered NOP without a
//      bus access, and the break is taken at the first (DEPC = the reset vector).
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none
import mips32_1_hdl_pkg::*;

module mips32_1_ejtag #(
    parameter int IBRK       = 4,      // instruction breakpoints: 0, 2 or 4
    parameter int DBRK       = 2,      // data breakpoints: 0, 1 or 2
    parameter bit BIG_ENDIAN = 1'b0,   // DCR.ENM
    parameter logic [31:0] IDCODE  = 32'h0000_0001,  // TAP IDCODE (bit 0 is forced 1)
    parameter logic [31:0] IMPCODE = 32'h4040_4000   // TAP IMPCODE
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
    output wire         o_db_brk,       // a data breakpoint with BE matches: take DDBL/DDBS

    // The TAP (EJ_TCK, EJ_TMS, EJ_TDI, EJ_TRST_N, EJ_TDO and its enable)
    input  wire         i_tck,
    input  wire         i_tms,
    input  wire         i_tdi,
    input  wire         i_trst_n,
    output wire         o_tdo,
    output wire         o_tdo_oe,
    output wire         o_prrst,        // ECR.PrRst (TCK domain)
    output wire         o_perrst,       // ECR.PerRst (TCK domain)
    // CPU state for the probe
    input  wire         i_dm,           // Debug.DM
    input  wire         i_lsnm,         // Debug.LSNM
    input  wire         i_doze,         // WAIT
    output wire         o_proben,       // ProbEn as the CPU sees it (DCR.PE)
    output wire         o_probtrap,     // ProbTrap: the debug vector is 0xFF20_0200
    output wire         o_brk,          // EjtagBrk: take a debug interrupt (Debug.DINT)
    input  wire         i_brk_taken,    // the debug interrupt is taken
    output wire         o_fetch_once,   // EJTAGBOOT: fetches are answered NOP here (use once)
    // Fetch master: its address phase, and the data phase answered here
    input  wire         i_im_hsel,
    input  wire [1:0]   i_im_htrans,
    input  wire [31:0]  i_im_haddr,
    input  wire         i_im_hready,    // the external bus's HREADY
    output wire         o_im_block,     // keep this address phase off the external bus
    output wire         o_im_own,       // the data phase is answered here
    output wire         o_im_hready,
    // Data master
    input  wire         i_dm_hsel,
    input  wire [1:0]   i_dm_htrans,
    input  wire [31:0]  i_dm_haddr,
    input  wire         i_dm_hwrite,
    input  wire [2:0]   i_dm_hsize,
    input  wire [31:0]  i_dm_hwdata,
    input  wire [3:0]   i_dm_hwstrb,
    input  wire         i_dm_hready,
    output wire         o_dm_block,
    output wire         o_dm_own,
    output wire         o_dm_hready,
    output wire [31:0]  o_pa_rdata      // HRDATA for a data phase answered here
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
                         r_inte, r_nmie, i_nmi_pend, r_sre, o_proben};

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

    // Procedural loops rather than generate loops: sv2v turns a genvar into a
    // localparam inside the loop, which XST 14.7 (the ML505 build) rejects.
    // Breakpoint n's registers are at offset 0x1100 + 0x100n: offset[19:8] = 0x011 + n
    always_comb
        for (int n = 0; n < NI; n++)
            w_ib_match[n] = (IBRK > n)
                            && (!r_ibc_asid[n] || (r_ibasid[n] == i_asid))
                            && (((i_ib_pc ^ r_iba[n]) & ~r_ibm[n]) == 32'd0);
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            for (int n = 0; n < NI; n++) begin
                r_iba[n]      <= 32'd0;
                r_ibm[n]      <= 32'd0;
                r_ibasid[n]   <= 8'd0;
                r_ibc_asid[n] <= 1'b0;
                r_ibc_te[n]   <= 1'b0;
                r_ibc_be[n]   <= 1'b0;
            end
        end else begin
            for (int n = 0; n < NI; n++)
                if (i_dr_wr && (IBRK > n) && (i_dr_addr[19:8] == 12'(12'h011 + n))) begin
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
    // Breakpoint n's registers are at offset 0x2100 + 0x100n: offset[19:8] = 0x021 + n
    always_comb
        for (int n = 0; n < ND; n++) begin : DB_MATCH
            logic       l_type, l_addr, l_novc, l_value;
            logic [3:0] l_cmp, l_veq;
            l_type = (i_db_load && !r_dbc_nolb[n]) || (i_db_store && !r_dbc_nosb[n]);
            l_addr = (!r_dbc_asid[n] || (r_dbasid[n] == i_asid))
                     && (((i_db_va ^ r_dba[n]) & ~r_dbm[n]) == 32'd0)
                     && ((~r_dbc_bai[n] & w_lanes) != 4'd0);
            l_cmp  = w_lanes & ~r_dbc_blm[n] & ~r_dbc_bai[n];          // lanes compared
            l_novc = (l_cmp == 4'd0);
            for (int b = 0; b < 4; b++)
                l_veq[b] = (w_dval[8*b +: 8] == r_dbv[n][8*b +: 8]);
            // A load's value is there only once its read returns
            l_value = ((l_cmp & ~l_veq) == 4'd0) && (i_db_store || i_db_ld_done);
            w_db_match[n] = (DBRK > n) && l_type && l_addr && (l_novc || l_value);
        end
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            for (int n = 0; n < ND; n++) begin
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
            end
        end else begin
            for (int n = 0; n < ND; n++)
                if (i_dr_wr && (DBRK > n) && (i_dr_addr[19:8] == 12'(12'h021 + n))) begin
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
    // The probe: TAP, ECR state and processor accesses
    //-----------------------------------------------------------------------------------
    logic        r_pa_valid, r_pa_rnw, r_pa_wd;
    logic [1:0]  r_pa_tag;
    logic [31:0] r_pa_addr, r_pa_wdata;
    logic [1:0]  r_pa_psz;
    logic        r_rst_pend;            // a reset the TAP has not acknowledged yet
    logic        r_brk_clr;             // EjtagBrk taken: the TAP is to clear it
    wire  [1:0]  t_ack_tag;
    wire         t_rst_ack, t_proben, t_probtrap, t_brk, t_boot;
    wire  [31:0] t_pad;
    mips32_1_ejtag_tap #(.IDCODE(IDCODE), .IMPCODE(IMPCODE)) u_tap (
        .i_tck(i_tck), .i_tms(i_tms), .i_tdi(i_tdi), .i_trst_n(i_trst_n),
        .o_tdo(o_tdo), .o_tdo_oe(o_tdo_oe),
        .i_pa_valid(r_pa_valid), .i_pa_tag(r_pa_tag), .i_pa_addr(r_pa_addr), .i_pa_wdata(r_pa_wdata),
        .i_pa_rnw(r_pa_rnw), .i_pa_psz(r_pa_psz), .o_pa_ack_tag(t_ack_tag), .o_pad(t_pad),
        .i_cpu_rst(r_rst_pend), .o_rst_ack(t_rst_ack), .i_dm(i_dm), .i_doze(i_doze),
        .i_brk_clr(r_brk_clr), .o_proben(t_proben), .o_probtrap(t_probtrap),
        .o_brk(t_brk), .o_boot(t_boot), .o_prrst(o_prrst), .o_perrst(o_perrst));

    // Synchronizers from TCK. They have no reset, so they run through a CPU reset and
    // hold the TAP's values as it ends (EJTAGBOOT must be known at the first fetch).
    logic [1:0] y_ack0, y_ack1, y_rack, y_pe, y_pt, y_brk, y_boot;
    always_ff @(posedge i_clk) begin
        y_ack0 <= {y_ack0[0], t_ack_tag[0]};   // a Gray code: one bit changes at a time
        y_ack1 <= {y_ack1[0], t_ack_tag[1]};
        y_rack <= {y_rack[0], t_rst_ack};
        y_pe   <= {y_pe[0],   t_proben};
        y_pt   <= {y_pt[0],   t_probtrap};
        y_brk  <= {y_brk[0],  t_brk};
        y_boot <= {y_boot[0], t_boot};
    end
    wire [1:0] w_ack_tag = {y_ack1[1], y_ack0[1]};
    wire       w_boot    = y_boot[1];
    function automatic logic [1:0] gray_inc(input logic [1:0] g);
        case (g) 2'b00: return 2'b01; 2'b01: return 2'b11; 2'b11: return 2'b10; default: return 2'b00; endcase
    endfunction
    function automatic logic [1:0] gray_dec(input logic [1:0] g);
        case (g) 2'b01: return 2'b00; 2'b11: return 2'b01; 2'b10: return 2'b11; default: return 2'b10; endcase
    endfunction

    // Reset handshake: until the TAP has applied a reset, ProbEn, ProbTrap and EjtagBrk
    // are their reset values here
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)      r_rst_pend <= 1'b1;
        else if (i_srst)   r_rst_pend <= 1'b1;
        else if (y_rack[1]) r_rst_pend <= 1'b0;
    assign o_proben   = r_rst_pend ? w_boot : y_pe[1];
    assign o_probtrap = r_rst_pend ? w_boot : y_pt[1];

    // EjtagBrk. With EJTAGBOOT, a reset leaves one pending (r_boot_brk) whatever the TAP
    // shows; until it is taken every fetch is answered NOP here.
    logic r_out_of_rst, r_boot_brk;
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) r_out_of_rst <= 1'b0;
        else          r_out_of_rst <= 1'b1;
    wire w_boot_brk = r_boot_brk || (!r_out_of_rst && w_boot);
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) r_boot_brk <= 1'b0;
        else if (!r_out_of_rst || i_srst) r_boot_brk <= w_boot;
        else if (i_brk_taken)             r_boot_brk <= 1'b0;
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)        r_brk_clr <= 1'b0;
        else if (i_brk_taken) r_brk_clr <= 1'b1;
        else if (!y_brk[1] && !r_rst_pend) r_brk_clr <= 1'b0;
    assign o_brk = w_boot_brk || (!r_rst_pend && y_brk[1] && !r_brk_clr);
    assign o_fetch_once = w_boot_brk;

    // dmseg decode on each master's address phase
    function automatic logic in_dmseg(input logic [31:0] a);
        return a[31:20] == 12'hFF2;
    endfunction
    wire w_dmseg_on = i_dm && o_proben;
    wire w_im_hit   = i_im_hsel && i_im_htrans[1] && ((w_dmseg_on && in_dmseg(i_im_haddr)) || w_boot_brk);
    wire w_dm_hit   = i_dm_hsel && i_dm_htrans[1] && w_dmseg_on && !i_lsnm && in_dmseg(i_dm_haddr);

    // Data phases answered here: own, and the access it waits for
    typedef enum logic [1:0] {PA_IDLE, PA_REQ, PA_DONE} pa_t;
    pa_t         r_pa;
    logic        r_im_own, r_dm_own, r_im_nop, r_who_d;
    logic [31:0] r_im_addr, r_dm_addr, r_pa_rd;
    logic        r_dm_write;
    logic [2:0]  r_dm_size;
    // A fetch still owned when debug mode ends is one past DERET, already flushed: it
    // completes here, unserved, and its request is withdrawn (a probe gives DERET as the
    // last instruction and serves nothing after it)
    wire         w_im_drop = r_im_own && !r_im_nop && !i_dm;
    // In step with the TAP: its ack tag is ours, or the one before ours after a withdrawal
    wire         w_pa_sync = (w_ack_tag == r_pa_tag) || (r_pa_wd && (w_ack_tag == gray_dec(r_pa_tag)));
    wire         w_im_done = r_im_own && (r_im_nop || w_im_drop || ((r_pa == PA_DONE) && !r_who_d));
    wire         w_dm_done = r_dm_own && (r_pa == PA_DONE) && r_who_d;
    wire         w_im_rdy  = r_im_own ? w_im_done : i_im_hready;
    wire         w_dm_rdy  = r_dm_own ? w_dm_done : i_dm_hready;
    assign o_im_own    = r_im_own;
    assign o_dm_own    = r_dm_own;
    assign o_im_hready = w_im_done;
    assign o_dm_hready = w_dm_done;
    assign o_im_block  = w_im_hit || (r_im_own && !w_im_done);
    assign o_dm_block  = w_dm_hit || (r_dm_own && !w_dm_done);
    assign o_pa_rdata  = r_pa_rd;   // a NOP fetch reads 0 (r_pa_rd is 0 then)

    // Psz and the address's own low bits (PA[1:0]) of a data access
    function automatic logic [3:0] pa_psz_lo(input logic [2:0] size, input logic [1:0] a,
                                             input logic [3:0] strb, input logic wr);
        logic [1:0] psz, lo;
        psz = 2'b10; lo = 2'b00;
        if (size == 3'b000) begin
            psz = 2'b00; lo = BIG_ENDIAN ? ~a : a;
        end else if (size == 3'b001) begin
            psz = 2'b01; lo = BIG_ENDIAN ? {~a[1], 1'b0} : {a[1], 1'b0};
        end else if (wr && (strb != 4'b1111)) begin
            // A word beat with byte strobes: SWL/SWR with WRITE_STROBES
            case (strb)
                4'b0111: begin psz = 2'b11; lo = BIG_ENDIAN ? 2'b01 : 2'b00; end
                4'b1110: begin psz = 2'b11; lo = BIG_ENDIAN ? 2'b00 : 2'b01; end
                4'b0011: begin psz = 2'b01; lo = BIG_ENDIAN ? 2'b10 : 2'b00; end
                4'b1100: begin psz = 2'b01; lo = BIG_ENDIAN ? 2'b00 : 2'b10; end
                4'b0001: begin psz = 2'b00; lo = BIG_ENDIAN ? 2'b11 : 2'b00; end
                4'b0010: begin psz = 2'b00; lo = BIG_ENDIAN ? 2'b10 : 2'b01; end
                4'b0100: begin psz = 2'b00; lo = BIG_ENDIAN ? 2'b01 : 2'b10; end
                4'b1000: begin psz = 2'b00; lo = BIG_ENDIAN ? 2'b00 : 2'b11; end
                default: ;
            endcase
        end
        return {psz, lo};
    endfunction

    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            r_im_own <= 1'b0;  r_dm_own <= 1'b0;  r_im_nop <= 1'b0;  r_who_d <= 1'b0;
            r_im_addr <= 32'd0; r_dm_addr <= 32'd0; r_dm_write <= 1'b0; r_dm_size <= 3'd0;
            r_pa <= PA_IDLE;   r_pa_valid <= 1'b0; r_pa_tag <= 2'd0; r_pa_wd <= 1'b0; r_pa_rnw <= 1'b0;  r_pa_psz <= 2'd0;
            r_pa_addr <= 32'd0; r_pa_wdata <= 32'd0; r_pa_rd <= 32'd0;
        end else begin
            // Address phases accepted (the master sees HREADY high)
            if (w_im_hit && w_im_rdy) begin
                r_im_own  <= 1'b1;
                r_im_nop  <= w_boot_brk;
                r_im_addr <= i_im_haddr;
                if (w_boot_brk) r_pa_rd <= 32'd0;
            end else if (w_im_done) r_im_own <= 1'b0;
            if (w_dm_hit && w_dm_rdy) begin
                r_dm_own   <= 1'b1;
                r_dm_addr  <= i_dm_haddr;
                r_dm_write <= i_dm_hwrite;
                r_dm_size  <= i_dm_hsize;
            end else if (w_dm_done) r_dm_own <= 1'b0;
            // One access to the probe at a time; the next waits for the TAP to drop
            // its acknowledge (four-phase)
            // Two-phase handshake with the TAP: each access takes the next tag (Gray) with
            // r_pa_valid; the probe's completion copies it to the TAP's ack tag. An access
            // withdrawn (r_pa_wd) may still be acknowledged late, so the next tag is chosen to
            // differ from both acks then possible. While idle and out of step (after a reset
            // of the core, or TRST* zeroing the TAP's) the tag follows the TAP's, which cannot
            // change with r_pa_valid low.
            case (r_pa)
                PA_IDLE:
                    if (!w_pa_sync) begin
                        if (!r_pa_wd || (w_ack_tag != gray_dec(r_pa_tag))) begin
                            r_pa_tag <= w_ack_tag;
                            r_pa_wd  <= 1'b0;
                        end
                    end else if (r_dm_own && !w_dm_done) begin
                        logic [3:0] pl;
                        pl = pa_psz_lo(r_dm_size, r_dm_addr[1:0], i_dm_hwstrb, r_dm_write);
                        r_pa_addr  <= {r_dm_addr[31:2], pl[1:0]};
                        r_pa_psz   <= pl[3:2];
                        r_pa_rnw   <= r_dm_write;
                        r_pa_wdata <= i_dm_hwdata;
                        r_pa_valid <= 1'b1;
                        r_pa_tag   <= gray_inc(r_pa_tag);
                        r_pa_wd    <= 1'b0;
                        r_who_d    <= 1'b1;
                        r_pa       <= PA_REQ;
                    end else if (r_im_own && !r_im_nop && i_dm) begin
                        r_pa_addr  <= {r_im_addr[31:2], 2'b00};
                        r_pa_psz   <= 2'b10;
                        r_pa_rnw   <= 1'b0;
                        r_pa_valid <= 1'b1;
                        r_pa_tag   <= gray_inc(r_pa_tag);
                        r_pa_wd    <= 1'b0;
                        r_who_d    <= 1'b0;
                        r_pa       <= PA_REQ;
                    end
                PA_REQ:
                    if (w_ack_tag == r_pa_tag) begin
                        r_pa_rd    <= r_pa_rnw ? 32'd0 : t_pad;
                        r_pa_valid <= 1'b0;
                        r_pa       <= PA_DONE;
                    end else if (!r_who_d && !i_dm) begin
                        r_pa_valid <= 1'b0;               // withdrawn (the fetch past DERET)
                        r_pa_wd    <= 1'b1;
                        r_pa       <= PA_IDLE;
                    end
                PA_DONE: r_pa <= PA_IDLE;
                default: r_pa <= PA_IDLE;
            endcase
        end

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

//---------------------------------------------------------------------------------------
//  Module:      mips32_1_ejtag_tap
//  Description:
//      The EJTAG 2.6 Test Access Port (FEAT-086 11c), on TCK. IEEE 1149.1 TAP controller,
//      5-bit instruction register (Capture-IR loads 00001; Test-Logic-Reset and TRST_N
//      select IDCODE), TDO changes on the falling edge of TCK and is driven only in
//      Shift-IR and Shift-DR.
//          0x01 IDCODE     0x03 IMPCODE    0x08 ADDRESS    0x09 DATA       0x0A CONTROL
//          0x0B ALL (TDI -> Address -> Data -> ECR -> TDO)  0x0C EJTAGBOOT  0x0D NORMALBOOT
//          0x0E FASTDATA (TDI -> Data -> SPrAcc -> TDO)      others BYPASS
//      EJTAG Control Register (ECR):
//          Rocc[31] Psz[30:29] Doze[22] Halt[21] PerRst[20] PRnW[19] PrAcc[18] PrRst[16]
//          ProbEn[15] ProbTrap[14] EjtagBrk[12] DM[3]
//      An Update-DR of the ECR (CONTROL or ALL) takes effect only while Rocc is 0 or is
//      written 0. PrAcc is written 0 to finish a processor access (writing 1 does
//      nothing), EjtagBrk is written 1 to request a debug exception.
//
//      Everything from the CPU clock domain passes 2-flop synchronizers here. The CPU
//      side holds i_pa_addr, i_pa_wdata, i_pa_rnw and i_pa_psz stable while an access
//      waits, and reads o_pad only after it sees the access's tag on o_pa_ack_tag, so those
//      cross unsynchronized.
//      A processor access is a two-phase handshake: i_pa_tag steps through a 2-bit Gray
//      code, one step per access, with i_pa_valid; PrAcc is i_pa_valid with i_pa_tag not
//      yet acknowledged, and the probe's completion copies i_pa_tag to o_pa_ack_tag. With
//      no return to zero, the next access is visible two TCK edges after the CPU makes it:
//      a probe streaming FASTDATA scans back to back (as OpenOCD does) finds it waiting.
//      A reset of the core leaves the ack tag; the CPU side takes it up while idle.
//      Four-phase, level:
//          CPU reset          i_cpu_rst -> o_rst_ack (Rocc, and the reset values applied)
//          EjtagBrk taken     i_brk_clr -> o_brk     falls
//      TRST_N resets the TAP and the EJTAGBOOT indication, and here also the ECR (to the
//      values after a reset without EJTAGBOOT), so simulation needs no TCK to settle it.
//---------------------------------------------------------------------------------------
module mips32_1_ejtag_tap #(
    parameter logic [31:0] IDCODE  = 32'h0000_0001,
    parameter logic [31:0] IMPCODE = 32'h4040_4000
) (
    input  wire         i_tck,
    input  wire         i_tms,
    input  wire         i_tdi,
    input  wire         i_trst_n,
    output logic        o_tdo,
    output logic        o_tdo_oe,
    // Processor access (CPU domain)
    input  wire         i_pa_valid,     // an access waits (with i_pa_tag) ...
    input  wire [1:0]   i_pa_tag,       // ... its tag, the next Gray code for each access
    input  wire [31:0]  i_pa_addr,
    input  wire [31:0]  i_pa_wdata,
    input  wire         i_pa_rnw,       // 1: the CPU writes (PRnW)
    input  wire [1:0]   i_pa_psz,
    output logic [1:0]  o_pa_ack_tag,   // the tag of the access the probe last completed
    output logic [31:0] o_pad,          // the probe's data for a CPU read
    // CPU status and control (CPU domain)
    input  wire         i_cpu_rst,      // a CPU reset is waiting to be seen here
    output logic        o_rst_ack,
    input  wire         i_dm,
    input  wire         i_doze,
    input  wire         i_brk_clr,      // the CPU took the EjtagBrk debug exception
    output logic        o_proben,
    output logic        o_probtrap,
    output logic        o_brk,          // EjtagBrk
    output logic        o_boot,         // EJTAGBOOT indication
    output logic        o_prrst,
    output logic        o_perrst
);
    localparam logic [4:0] IR_IDCODE = 5'h01, IR_IMPCODE = 5'h03, IR_ADDRESS = 5'h08,
                           IR_DATA = 5'h09, IR_CONTROL = 5'h0A, IR_ALL = 5'h0B,
                           IR_EJTAGBOOT = 5'h0C, IR_NORMALBOOT = 5'h0D, IR_FASTDATA = 5'h0E;
    typedef enum logic [3:0] {
        TLR, RTI, SEL_DR, CAP_DR, SH_DR, EX1_DR, PAU_DR, EX2_DR, UPD_DR,
        SEL_IR, CAP_IR, SH_IR, EX1_IR, PAU_IR, EX2_IR, UPD_IR
    } tap_t;
    tap_t st, st_n;
    always_comb
        case (st)
            TLR:    st_n = i_tms ? TLR    : RTI;
            RTI:    st_n = i_tms ? SEL_DR : RTI;
            SEL_DR: st_n = i_tms ? SEL_IR : CAP_DR;
            CAP_DR: st_n = i_tms ? EX1_DR : SH_DR;
            SH_DR:  st_n = i_tms ? EX1_DR : SH_DR;
            EX1_DR: st_n = i_tms ? UPD_DR : PAU_DR;
            PAU_DR: st_n = i_tms ? EX2_DR : PAU_DR;
            EX2_DR: st_n = i_tms ? UPD_DR : SH_DR;
            UPD_DR: st_n = i_tms ? SEL_DR : RTI;
            SEL_IR: st_n = i_tms ? TLR    : CAP_IR;
            CAP_IR: st_n = i_tms ? EX1_IR : SH_IR;
            SH_IR:  st_n = i_tms ? EX1_IR : SH_IR;
            EX1_IR: st_n = i_tms ? UPD_IR : PAU_IR;
            PAU_IR: st_n = i_tms ? EX2_IR : PAU_IR;
            EX2_IR: st_n = i_tms ? UPD_IR : SH_IR;
            UPD_IR: st_n = i_tms ? SEL_DR : RTI;
            default: st_n = TLR;
        endcase
    always_ff @(posedge i_tck or negedge i_trst_n)
        if (!i_trst_n) st <= TLR;
        else           st <= st_n;

    // Synchronizers from the CPU clock domain
    logic [1:0] s_val, s_tg0, s_tg1, s_rst, s_dm, s_doze, s_clr;
    always_ff @(posedge i_tck or negedge i_trst_n)
        if (!i_trst_n) {s_val, s_tg0, s_tg1, s_rst, s_dm, s_doze, s_clr} <= '0;
        else begin
            s_val  <= {s_val[0],  i_pa_valid};
            s_tg0  <= {s_tg0[0],  i_pa_tag[0]};
            s_tg1  <= {s_tg1[0],  i_pa_tag[1]};
            s_rst  <= {s_rst[0],  i_cpu_rst};
            s_dm   <= {s_dm[0],   i_dm};
            s_doze <= {s_doze[0], i_doze};
            s_clr  <= {s_clr[0],  i_brk_clr};
        end
    wire       w_rst = s_rst[1];
    wire [1:0] w_tag = {s_tg1[1], s_tg0[1]};

    // Instruction register
    logic [4:0] ir, ir_sr;
    always_ff @(posedge i_tck or negedge i_trst_n)
        if (!i_trst_n) begin
            ir    <= IR_IDCODE;
            ir_sr <= 5'b00001;
        end else case (st)
            TLR:    ir    <= IR_IDCODE;
            CAP_IR: ir_sr <= 5'b00001;
            SH_IR:  ir_sr <= {i_tdi, ir_sr[4:1]};
            UPD_IR: ir    <= ir_sr;
            default: ;
        endcase

    // ECR and the processor access data
    logic        rocc, proben, probtrap, brk, prrst, perrst, boot;
    logic [1:0]  ack_tag;
    logic [31:0] pad;
    wire         w_pracc = s_val[1] && (w_tag != ack_tag);
    wire [31:0]  w_ecr   = {rocc, i_pa_psz, 6'd0, s_doze[1], 1'b0 /* Halt */, perrst,
                            i_pa_rnw, w_pracc, 1'b0, prrst, proben, probtrap, 1'b0, brk,
                            8'd0, s_dm[1], 3'd0};
    // The fastdata area: 0xFF20_0000-0xFF20_000F
    wire         w_fast_ok = w_pracc && (i_pa_addr[31:4] == 28'hFF2_0000);
    wire [31:0]  w_data_cap = (w_pracc && i_pa_rnw) ? i_pa_wdata : pad;

    // Data register path: up to 96 bits (ALL), shifted toward bit 0
    logic [95:0] dr;
    logic        fast_ok_cap;          // FASTDATA: the access could complete at Capture-DR
    function automatic int dr_len(input logic [4:0] i);
        case (i)
            IR_IDCODE, IR_IMPCODE, IR_ADDRESS, IR_DATA, IR_CONTROL: return 32;
            IR_ALL:      return 96;
            IR_FASTDATA: return 33;
            default:     return 1;
        endcase
    endfunction
    always_ff @(posedge i_tck or negedge i_trst_n)
        if (!i_trst_n) begin
            dr          <= '0;
            fast_ok_cap <= 1'b0;
        end else case (st)
            CAP_DR: begin
                dr <= '0;
                case (ir)
                    IR_IDCODE:   dr[31:0] <= IDCODE | 32'd1;
                    IR_IMPCODE:  dr[31:0] <= IMPCODE;
                    IR_ADDRESS:  dr[31:0] <= i_pa_addr;
                    IR_DATA:     dr[31:0] <= w_data_cap;
                    IR_CONTROL:  dr[31:0] <= w_ecr;
                    IR_ALL:      dr       <= {i_pa_addr, w_data_cap, w_ecr};
                    IR_FASTDATA: begin
                        dr[32:0]    <= {w_data_cap, w_fast_ok};
                        fast_ok_cap <= w_fast_ok;
                    end
                    default: ;
                endcase
            end
            SH_DR: begin
                case (dr_len(ir))
                    32:      dr[31:0] <= {i_tdi, dr[31:1]};
                    33:      dr[32:0] <= {i_tdi, dr[32:1]};
                    96:      dr       <= {i_tdi, dr[95:1]};
                    default: dr[0]    <= i_tdi;
                endcase
            end
            default: ;
        endcase

    // An ECR write (Update-DR of CONTROL or ALL) is accepted while Rocc is 0 or written 0
    wire        w_ecr_upd = (st == UPD_DR) && ((ir == IR_CONTROL) || (ir == IR_ALL));
    wire [31:0] w_ecr_w   = dr[31:0];
    wire        w_ecr_ok  = w_ecr_upd && (!rocc || !w_ecr_w[31]);
    wire        w_fast_upd = (st == UPD_DR) && (ir == IR_FASTDATA) && fast_ok_cap && !dr[0];
    always_ff @(posedge i_tck or negedge i_trst_n)
        if (!i_trst_n) begin
            rocc <= 1'b1;  proben <= 1'b0;  probtrap <= 1'b0;  brk <= 1'b0;
            prrst <= 1'b0; perrst <= 1'b0;  ack_tag <= 2'd0;   pad <= 32'd0;
            boot <= 1'b0;
        end else begin
            // EJTAGBOOT / NORMALBOOT take effect as Update-IR is left; Test-Logic-Reset
            // clears the indication
            if (st == TLR)                                boot <= 1'b0;
            else if ((st == UPD_IR) && (ir_sr == IR_EJTAGBOOT))  boot <= 1'b1;
            else if ((st == UPD_IR) && (ir_sr == IR_NORMALBOOT)) boot <= 1'b0;
            if (s_clr[1]) brk <= 1'b0;
            if ((st == UPD_DR) && ((ir == IR_DATA) || (ir == IR_ALL)))
                pad <= (ir == IR_ALL) ? dr[63:32] : dr[31:0];
            if (w_fast_upd) begin
                if (!i_pa_rnw) pad <= dr[32:1];
                ack_tag <= w_tag;
            end
            if (w_ecr_ok) begin
                rocc     <= rocc && w_ecr_w[31];
                perrst   <= w_ecr_w[20];
                prrst    <= w_ecr_w[16];
                proben   <= w_ecr_w[15];
                probtrap <= w_ecr_w[14];
                if (w_ecr_w[12]) brk <= 1'b1;
                // A pending access finishes when PrAcc is written 0, not while Rocc is set
                if (!w_ecr_w[18] && w_pracc && !rocc) ack_tag <= w_tag;
            end
            // A CPU reset: Rocc, the reset values (EJTAGBOOT's for ProbEn, ProbTrap and
            // EjtagBrk), and any pending access dropped
            if (w_rst) begin
                rocc <= 1'b1;  perrst <= 1'b0;  prrst <= 1'b0;
                proben <= boot; probtrap <= boot; brk <= boot;
            end
        end
    always_ff @(posedge i_tck or negedge i_trst_n)
        if (!i_trst_n) o_rst_ack <= 1'b0;
        else           o_rst_ack <= w_rst;

    assign o_pa_ack_tag = ack_tag;
    assign o_pad      = pad;
    assign o_proben   = proben;
    assign o_probtrap = probtrap;
    assign o_brk      = brk;
    assign o_boot     = boot;
    assign o_prrst    = prrst;
    assign o_perrst   = perrst;

    // TDO on the falling edge
    always_ff @(negedge i_tck or negedge i_trst_n)
        if (!i_trst_n) begin
            o_tdo    <= 1'b0;
            o_tdo_oe <= 1'b0;
        end else begin
            o_tdo    <= (st == SH_IR) ? ir_sr[0] : dr[0];
            o_tdo_oe <= (st == SH_IR) || (st == SH_DR);
        end
endmodule : mips32_1_ejtag_tap
`default_nettype wire
