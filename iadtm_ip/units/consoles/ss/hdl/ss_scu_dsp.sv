//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scu_dsp.sv
//  Module:      ss_scu_dsp
//  Description:
//      SCU DSP (Gate 4 step 6, doc/SS_GATE4.md): the fixed-point DSP inside the SCU,
//      with its 256-word program RAM, four 64-word data RAMs (M0-M3) and its D0 DMA.
//      Built to match sw/tools/scu_dsp_ref.py, the model written from the SCU manual
//      (section 3.3, chapter 4, the assembler appendix) instruction for instruction;
//      make scu_dsp_trace compares the two after every instruction. Where the manual
//      is silent the choices are the model's, listed in SS_GATE4.md decision I.
//
//      The SCU reaches the DSP through four registers (SCU offsets H'80-H'8C,
//      i_reg_adr = offset[3:2]): PPAF (program control: EX, LE, the program address,
//      the flags T0 S Z C V E; a read clears V and E), PPD (program RAM data, written
//      at the program address, which then counts up), PDA (data RAM address: RAM in
//      bits 7-6, address in 5-0) and PDD (data RAM data; each access counts PDA's
//      address up). PPD, PDA and PDD writes are taken only while the DSP is stopped.
//      A register cycle is i_reg_req for one clock; the read data is valid with it.
//
//      One instruction executes on each i_ce clock while EX is set. Every part of an
//      instruction (ALU, X-bus, Y-bus, D1-bus) reads the state as it was before it;
//      the ALU result is what MOV ALU,A and the D1 sources ALL and ALH carry in the
//      same instruction. A data RAM is read and written at its CT address, so each
//      RAM has one address for the instruction.
//
//      DMA (D0, the SCU's external buses): the transfer's longword cycles go out on
//      o_dma_* (the SCU shares its C-bus master port with its DMA engine) and the
//      program waits until the last one is done (T0 is 1 meanwhile), so the transfer
//      is whole within its instruction, as in the model (decision I). A write to the
//      B-bus (H'5A0_0000-H'5FB_FFFF) is two 16-bit cycles, the second 2 x the add value
//      bytes after the first. Like the SCU's DMA engine the D0 port steps only on i_ce
//      clocks; ss_cbus holds a cycle's ready until one.
//
//      ENDI pulses o_end_irq (the SCU's IST bit 5, DSP end).
//  Date:        2026-12-17
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scu_dsp
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // System clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Register port from the SCU               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_reg_req,            // Cycle (one clock)
    input  wire  [1:0]    i_reg_adr,            // Register: PPAF, PPD, PDA, PDD
    input  wire           i_reg_we,             // Write
    input  wire  [31:0]   i_reg_wdat,           // Write data
    output logic          o_reg_ready,          // Cycle done (with i_reg_req)
    output logic [31:0]   o_reg_rdat,           // Read data (with i_reg_req)
    //------------------------------------------//---------------------------------------
    // DSP DMA, through the SCU                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_dma_req,            // Cycle request
    output logic [26:0]   o_dma_adr,            // Byte address (longword aligned)
    output logic          o_dma_we,             // Write
    output logic [3:0]    o_dma_be,             // Byte enables
    output logic [31:0]   o_dma_wdat,           // Write data
    input  wire           i_dma_ready,          // Cycle done
    input  wire  [31:0]   i_dma_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_end_irq             // ENDI executed (one clock)
);
    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    logic [31:0] r_prg [256];                   // program RAM
    logic [31:0] w_mrd [4], w_mpd [4];          // data RAMs M0-M3 (g_md) at CT, at PDA
    logic [7:0]  r_pc, r_top;
    logic [11:0] r_lop;
    logic [5:0]  r_ct [4];
    logic [31:0] r_rx, r_ry, r_pl, r_acl, r_ra0, r_wa0;
    logic [15:0] r_ph, r_ach;
    logic [8:0]  r_tn0;
    logic        r_s, r_z, r_c, r_v, r_e, r_t0, r_ex;
    logic        r_jv;                          // a jump taken: lands after the next one
    logic [7:0]  r_jt;
    logic        r_lps;                         // LPS: the next instruction repeats
    logic [7:0]  r_pda;
    logic        r_eirq;
    // the D0 transfer in progress
    logic        r_dbusy, r_dreq, r_dhalf, r_dwr, r_dhold;
    logic [2:0]  r_dram;
    logic [7:0]  r_dadd;                        // longwords
    logic [8:0]  r_dcnt, r_dn;                  // longwords left; the count
    logic [31:0] r_dsra, r_dswa;                // RA0, WA0 at the start (DMAH)
    logic [7:0]  r_dpa;                         // program RAM address (to PR)

    function automatic logic [31:0] f_sx8 (input logic [7:0]  v); return {{24{v[7]}},  v}; endfunction
    function automatic logic [31:0] f_sx19(input logic [18:0] v); return {{13{v[18]}}, v}; endfunction
    function automatic logic [31:0] f_sx25(input logic [24:0] v); return {{7{v[24]}},  v}; endfunction
    function automatic logic [8:0]  f_cnt (input logic [7:0]  v); return (v == 8'd0) ? 9'd256 : {1'b0, v}; endfunction
    function automatic logic [7:0]  f_add (input logic [2:0]  a);
        return (a == 3'd0) ? 8'd0 : 8'd1 << (a - 3'd1);    // 0, 1, 2, 4 .. 64
    endfunction

    wire  [31:0] w_ins = r_prg[r_pc];

    // conditions: bit 5 the sense, bits 3-0 the flags T0, C, S, Z
    // (bit 4 is not used)
    /* verilator lint_off UNUSEDSIGNAL */
    function automatic logic f_cond(input logic [5:0] c, input logic [3:0] f);
        return c[5] ? ((f & c[3:0]) != 4'd0) : ((f & c[3:0]) == 4'd0);
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */
    wire  [3:0]  w_flags = {r_t0, r_c, r_s, r_z};

    //-----------------------------------------------------------------------------------
    // The ALU, from the state before the instruction
    //-----------------------------------------------------------------------------------
    logic [47:0] a_r;                           // ACH:ACL after the operation
    logic        a_upd, a_s, a_z, a_c, a_v;     // flags written; V set
    always_comb begin
        logic [32:0] r33;
        logic [48:0] r49;
        logic [31:0] r32;
        logic [47:0] ac, p;
        ac = {r_ach, r_acl}; p = {r_ph, r_pl};
        r33 = '0; r49 = '0; r32 = '0;
        a_r = ac; a_upd = 1'b1; a_c = 1'b0; a_v = 1'b0;
        case (w_ins[29:26])
            4'h1: r32 = r_acl & r_pl;
            4'h2: r32 = r_acl | r_pl;
            4'h3: r32 = r_acl ^ r_pl;
            4'h4: begin
                r33 = {1'b0, r_acl} + {1'b0, r_pl}; r32 = r33[31:0]; a_c = r33[32];
                a_v = (r_acl[31] == r_pl[31]) && (r32[31] != r_acl[31]);
            end
            4'h5: begin
                r33 = {1'b0, r_acl} - {1'b0, r_pl}; r32 = r33[31:0]; a_c = r33[32];
                a_v = (r_acl[31] != r_pl[31]) && (r32[31] != r_acl[31]);
            end
            4'h6: begin
                r49 = {1'b0, ac} + {1'b0, p}; a_c = r49[48];
                a_v = (ac[47] == p[47]) && (r49[47] != ac[47]);
            end
            4'h8: begin r32 = {r_acl[31], r_acl[31:1]};  a_c = r_acl[0];  end   // SR
            4'h9: begin r32 = {r_acl[0], r_acl[31:1]};   a_c = r_acl[0];  end   // RR
            4'hA: begin r32 = {r_acl[30:0], 1'b0};       a_c = r_acl[31]; end   // SL
            4'hB: begin r32 = {r_acl[30:0], r_acl[31]};  a_c = r_acl[31]; end   // RL
            4'hF: begin r32 = {r_acl[23:0], r_acl[31:24]}; a_c = r_acl[24]; end // RL8
            default: a_upd = 1'b0;                                           // NOP
        endcase
        if (w_ins[29:26] == 4'h6) begin
            a_r = r49[47:0]; a_s = r49[47]; a_z = (r49[47:0] == 48'd0);
        end else begin
            if (a_upd) a_r = {r_ach, r32};
            a_s = r32[31]; a_z = (r32 == 32'd0);
        end
    end
    wire signed [63:0] w_mul = $signed(r_rx) * $signed(r_ry);

    //-----------------------------------------------------------------------------------
    // One instruction: the state after it (x_*), from the state before
    //-----------------------------------------------------------------------------------
    logic [7:0]  x_pc, x_top, x_jt;
    logic [11:0] x_lop;
    logic [5:0]  x_ct [4];
    logic [31:0] x_rx, x_ry, x_pl, x_acl, x_ra0, x_wa0;
    logic [15:0] x_ph, x_ach;
    logic        x_s, x_z, x_c, x_vset, x_eset, x_ex, x_jv, x_lps;
    logic [3:0]  x_mwe;                         // a data RAM written, at its old CT
    logic [31:0] x_mwd [4];
    logic        x_dma;                         // a D0 transfer starts
    logic [8:0]  x_dcnt;
    always_comb begin
        logic [3:0]  inc, cset;
        logic [5:0]  cval [4];
        logic        d1;
        logic [31:0] d1v, mv;
        logic [2:0]  xs, ys;
        logic [3:0]  dd;
        x_pc = r_pc; x_top = r_top; x_lop = r_lop; x_rx = r_rx; x_ry = r_ry;
        x_ph = r_ph; x_pl = r_pl; x_ach = r_ach; x_acl = r_acl; x_ra0 = r_ra0; x_wa0 = r_wa0;
        x_s = r_s; x_z = r_z; x_c = r_c; x_vset = 1'b0; x_eset = 1'b0; x_ex = r_ex;
        x_jv = 1'b0; x_jt = r_jt; x_lps = 1'b0; x_mwe = '0; x_dma = 1'b0; x_dcnt = '0;
        inc = '0; cset = '0; d1 = 1'b0; d1v = '0; mv = '0;
        for (int n = 0; n < 4; n++) begin x_ct[n] = r_ct[n]; x_mwd[n] = '0; cval[n] = '0; end
        xs = w_ins[22:20]; ys = w_ins[16:14]; dd = w_ins[11:8];
        // LPS: repeat while LOP is not 0, counting it down
        if (r_lps && r_lop != 12'd0) begin x_lop = r_lop - 12'd1; x_lps = 1'b1; end
        else x_pc = r_pc + 8'd1;
        case (w_ins[31:30])
            2'b00: begin                                    // arithmetic
                if (a_upd) begin
                    x_s = a_s; x_z = a_z; x_c = a_c; x_vset = a_v;
                end
                if (w_ins[25]) begin x_rx = w_mrd[xs[1:0]]; inc[xs[1:0]] |= xs[2]; end
                if (w_ins[24:23] == 2'd2) begin
                    x_ph = w_mul[47:32]; x_pl = w_mul[31:0];
                end else if (w_ins[24:23] == 2'd3) begin
                    mv = w_mrd[xs[1:0]]; inc[xs[1:0]] |= xs[2];
                    x_ph = {16{mv[31]}}; x_pl = mv;
                end
                if (w_ins[19]) begin x_ry = w_mrd[ys[1:0]]; inc[ys[1:0]] |= ys[2]; end
                case (w_ins[18:17])
                    2'd1: begin x_ach = '0; x_acl = '0; end
                    2'd2: begin x_ach = a_r[47:32]; x_acl = a_r[31:0]; end
                    2'd3: begin
                        mv = w_mrd[ys[1:0]]; inc[ys[1:0]] |= ys[2];
                        x_ach = {16{mv[31]}}; x_acl = mv;
                    end
                    default: ;
                endcase
                if (w_ins[13:12] == 2'd1) begin
                    d1 = 1'b1; d1v = f_sx8(w_ins[7:0]);
                end else if (w_ins[13:12] == 2'd3) begin
                    d1 = 1'b1;
                    if (!w_ins[3]) begin d1v = w_mrd[w_ins[1:0]]; inc[w_ins[1:0]] |= w_ins[2]; end
                    else if (w_ins[3:0] == 4'd9)  d1v = a_r[31:0];       // ALL
                    else if (w_ins[3:0] == 4'd10) d1v = a_r[47:16];      // ALH
                    else d1v = '0;
                end
                if (d1) begin
                    if (!dd[3] && !dd[2]) begin
                        x_mwe[dd[1:0]] = 1'b1; x_mwd[dd[1:0]] = d1v; inc[dd[1:0]] = 1'b1;
                    end else case (dd)
                        4'd4:  x_rx  = d1v;
                        4'd5:  x_pl  = d1v;                         // PH kept
                        4'd6:  x_ra0 = d1v;
                        4'd7:  x_wa0 = d1v;
                        4'd10: x_lop = d1v[11:0];
                        4'd11: x_top = d1v[7:0];
                        4'd12, 4'd13, 4'd14, 4'd15: begin
                            cset[dd[1:0]] = 1'b1; cval[dd[1:0]] = d1v[5:0];
                        end
                        default: ;
                    endcase
                end
            end
            2'b10: begin                                    // MVI
                if (!w_ins[25] || f_cond(w_ins[24:19], w_flags)) begin
                    mv = w_ins[25] ? f_sx19(w_ins[18:0]) : f_sx25(w_ins[24:0]);
                    case (w_ins[29:26])
                        4'd0, 4'd1, 4'd2, 4'd3: begin
                            x_mwe[w_ins[27:26]] = 1'b1; x_mwd[w_ins[27:26]] = mv;
                            inc[w_ins[27:26]] = 1'b1;
                        end
                        4'd4:  x_rx  = mv;
                        4'd5:  x_pl  = mv;
                        4'd6:  x_ra0 = mv;
                        4'd7:  x_wa0 = mv;
                        4'd10: x_lop = mv[11:0];
                        4'd11: x_top = mv[7:0];
                        4'd12: begin x_top = x_pc; x_jv = 1'b1; x_jt = mv[7:0]; end  // PC
                        default: ;
                    endcase
                end
            end
            2'b11: begin
                case (w_ins[29:28])
                    2'b00: begin                            // DMA, DMAH
                        x_dma = 1'b1;
                        if (w_ins[13]) begin
                            x_dcnt = f_cnt(w_mrd[w_ins[1:0]][7:0]);
                            inc[w_ins[1:0]] |= w_ins[2];
                        end else x_dcnt = f_cnt(w_ins[7:0]);
                    end
                    2'b01: if (!w_ins[25] || f_cond(w_ins[24:19], w_flags)) begin  // JMP
                        x_jv = 1'b1; x_jt = w_ins[7:0];
                    end
                    2'b10: if (w_ins[27]) x_lps = 1'b1;     // LPS
                           else if (x_lop != 12'd0) begin   // BTM
                               x_lop = x_lop - 12'd1; x_jv = 1'b1; x_jt = r_top;
                           end
                    2'b11: begin x_ex = 1'b0; x_eset = w_ins[27]; end   // END, ENDI
                    default: ;
                endcase
            end
            default: ;                                      // 01: nothing
        endcase
        for (int n = 0; n < 4; n++) begin
            if (inc[n])  x_ct[n] = r_ct[n] + 6'd1;
            if (cset[n]) x_ct[n] = cval[n];                 // a CT written wins
        end
        if (r_jv && !x_jv) x_pc = r_jt;                     // the delayed jump lands
    end

    //-----------------------------------------------------------------------------------
    // The D0 transfer's cycles
    //-----------------------------------------------------------------------------------
    wire         w_exec  = i_ce && r_ex && !r_dbusy;
    wire  [1:0]  w_dr    = r_dram[1:0];             // its data RAM (PR: M0 to D0)
    wire  [26:0] w_wa    = {r_wa0[24:0], 2'b00};
    wire  [26:0] w_wa2   = w_wa + {18'd0, r_dadd, 1'b0};
    wire         w_bbus  = (w_wa >= 27'h5A0_0000) && (w_wa < 27'h5FC_0000);
    wire  [31:0] w_dv    = w_mrd[w_dr];
    wire         w_dstep = r_dbusy && i_ce;
    wire         w_ddone = w_dstep && r_dreq && i_dma_ready;
    wire         w_dfin  = w_dstep && !r_dreq && r_dcnt == 9'd0;
    wire         w_retire = (w_exec && !x_dma) || w_dfin;
    // The next cycle's address, enables and data. They are registered with r_dreq: the
    // DSP executes nothing during a transfer, so they are final by then, and the C-bus
    // (its address decode and the device's ready) gets a whole clock after them.
    logic [26:0] w_nadr, r_oadr;
    logic [3:0]  w_nbe,  r_obe;
    logic [31:0] w_nwdat, r_owdat;
    assign o_dma_req  = r_dreq;
    assign o_dma_we   = r_dwr;
    assign o_dma_adr  = r_oadr;
    assign o_dma_be   = r_obe;
    assign o_dma_wdat = r_owdat;
    always_comb begin
        w_nadr  = r_dwr ? w_wa : {r_ra0[24:0], 2'b00};
        w_nbe   = 4'b1111;
        w_nwdat = w_dv;
        if (r_dwr && w_bbus) begin
            if (!r_dhalf) begin
                w_nbe = 4'b1100; w_nwdat = {w_dv[31:16], 16'h0000};
            end else begin
                w_nadr = {w_wa2[26:2], 2'b00};
                if (w_wa2[1]) begin w_nbe = 4'b0011; w_nwdat = {16'h0000, w_dv[15:0]}; end
                else          begin w_nbe = 4'b1100; w_nwdat = {w_dv[15:0], 16'h0000}; end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // The register port (manual 3.3)
    //-----------------------------------------------------------------------------------
    wire         w_stop  = !r_ex && !r_dbusy;
    wire         w_rd    = i_reg_req && !i_reg_we;
    wire         w_wr    = i_reg_req &&  i_reg_we;
    wire         w_rd_af = w_rd && i_reg_adr == 2'd0;
    wire         w_pdd_r = w_rd && i_reg_adr == 2'd3;
    wire         w_pdd_w = w_wr && i_reg_adr == 2'd3 && w_stop;
    wire         w_ppd_w = w_wr && i_reg_adr == 2'd1 && w_stop;
    assign o_reg_ready = i_reg_req;
    always_comb
        case (i_reg_adr)
            2'd0:    o_reg_rdat = {8'd0, r_t0, r_s, r_z, r_c, r_v, r_e, 1'b0, r_ex, 8'd0, r_pc};
            2'd3:    o_reg_rdat = w_mpd[r_pda[7:6]];
            default: o_reg_rdat = 32'd0;                    // PPD, PDA: write only
        endcase

    //-----------------------------------------------------------------------------------
    // The memories: one write a clock in each
    //-----------------------------------------------------------------------------------
    logic [3:0]  m_we;
    logic [5:0]  m_wa [4];
    logic [31:0] m_wd [4];
    logic        p_we;
    logic [7:0]  p_wa;
    logic [31:0] p_wd;
    always_comb begin
        for (int n = 0; n < 4; n++) begin
            m_we[n] = w_exec && x_mwe[n]; m_wa[n] = r_ct[n]; m_wd[n] = x_mwd[n];
        end
        p_we = 1'b0; p_wa = r_dpa; p_wd = i_dma_rdat;
        if (w_ddone && !r_dwr) begin                        // a longword read
            if (r_dram == 3'd4) p_we = 1'b1;
            else begin m_we[w_dr] = 1'b1; m_wd[w_dr] = i_dma_rdat; end
        end
        if (w_pdd_w) begin
            m_we[r_pda[7:6]] = 1'b1; m_wa[r_pda[7:6]] = r_pda[5:0];
            m_wd[r_pda[7:6]] = i_reg_wdat;
        end
        if (w_ppd_w) begin p_we = 1'b1; p_wa = r_pc; p_wd = i_reg_wdat; end
    end
    always_ff @(posedge i_clk) begin
        if (p_we) r_prg[p_wa] <= p_wd;
    end

    // Each data RAM is an array of its own: as one array [4][64], Vivado 2024.2 built all
    // four from registers.
    for (genvar n = 0; n < 4; n++) begin : g_md
        logic [31:0] r_m [64];
        always_ff @(posedge i_clk) if (m_we[n]) r_m[m_wa[n]] <= m_wd[n];
        assign w_mrd[n] = r_m[r_ct[n]];
        assign w_mpd[n] = r_m[r_pda[5:0]];
    end

    //-----------------------------------------------------------------------------------
    // The registers
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_pc <= '0; r_top <= '0; r_lop <= '0; r_rx <= '0; r_ry <= '0;
            r_ph <= '0; r_pl <= '0; r_ach <= '0; r_acl <= '0; r_ra0 <= '0; r_wa0 <= '0;
            r_tn0 <= '0; r_s <= 1'b0; r_z <= 1'b0; r_c <= 1'b0; r_v <= 1'b0; r_e <= 1'b0;
            r_t0 <= 1'b0; r_ex <= 1'b0; r_jv <= 1'b0; r_jt <= '0; r_lps <= 1'b0;
            r_pda <= '0; r_eirq <= 1'b0;
            for (int n = 0; n < 4; n++) r_ct[n] <= '0;
            r_dbusy <= 1'b0; r_dreq <= 1'b0; r_dhalf <= 1'b0; r_dwr <= 1'b0;
            r_dhold <= 1'b0; r_dram <= '0; r_dadd <= '0; r_dcnt <= '0; r_dn <= '0;
            r_dsra <= '0; r_dswa <= '0; r_dpa <= '0;
            r_oadr <= '0; r_obe <= '0; r_owdat <= '0;
        end else begin
            r_eirq <= w_exec && x_eset;
            if (w_exec) begin
                r_pc <= x_pc; r_top <= x_top; r_lop <= x_lop; r_rx <= x_rx; r_ry <= x_ry;
                r_ph <= x_ph; r_pl <= x_pl; r_ach <= x_ach; r_acl <= x_acl;
                r_ra0 <= x_ra0; r_wa0 <= x_wa0; r_s <= x_s; r_z <= x_z; r_c <= x_c;
                r_ex <= x_ex; r_jv <= x_jv; r_jt <= x_jt; r_lps <= x_lps;
                for (int n = 0; n < 4; n++) r_ct[n] <= x_ct[n];
                if (x_dma) begin
                    r_dbusy <= 1'b1; r_t0 <= 1'b1;
                    r_dwr   <= w_ins[12];
                    r_dhold <= w_ins[14];
                    r_dram  <= w_ins[10:8];
                    r_dadd  <= w_ins[12] ? f_add(w_ins[17:15])
                                         : {7'd0, w_ins[17:15] != 3'd0};  // reads: 0 or 1
                    r_dcnt  <= x_dcnt; r_dn <= x_dcnt;
                    r_dsra  <= r_ra0;  r_dswa <= r_wa0;
                    r_dpa   <= '0;     r_dhalf <= 1'b0;
                end
            end
            if (w_dstep) begin
                if (r_dreq) begin
                    if (i_dma_ready) begin
                        r_dreq <= 1'b0;
                        if (!r_dwr) begin
                            if (r_dram == 3'd4) r_dpa <= r_dpa + 8'd1;
                            else r_ct[w_dr] <= r_ct[w_dr] + 6'd1;
                            r_ra0  <= r_ra0 + {24'd0, r_dadd};
                            r_dcnt <= r_dcnt - 9'd1;
                        end else if (w_bbus && !r_dhalf) begin
                            r_dhalf <= 1'b1;
                        end else begin
                            r_dhalf <= 1'b0;
                            r_ct[w_dr] <= r_ct[w_dr] + 6'd1;
                            r_wa0  <= r_wa0 + {24'd0, r_dadd};
                            r_dcnt <= r_dcnt - 9'd1;
                        end
                    end
                end else if (r_dcnt == 9'd0) begin                   // the end
                    r_dbusy <= 1'b0; r_t0 <= 1'b0;
                    r_tn0   <= r_dhold ? r_dn : 9'd0;
                    if (r_dhold) begin r_ra0 <= r_dsra; r_wa0 <= r_dswa; end
                end else begin
                    r_dreq <= 1'b1;
                    r_oadr <= w_nadr; r_obe <= w_nbe; r_owdat <= w_nwdat;
                end
            end
            // the CPU's side (after the instruction: a write of EX wins)
            if (w_rd_af) begin r_v <= 1'b0; r_e <= 1'b0; end
            if (w_exec && x_vset) r_v <= 1'b1;
            if (w_exec && x_eset) r_e <= 1'b1;
            if (w_pdd_r || w_pdd_w) r_pda[5:0] <= r_pda[5:0] + 6'd1;
            if (w_ppd_w) r_pc <= r_pc + 8'd1;
            if (w_wr) case (i_reg_adr)
                2'd0: begin
                    if (i_reg_wdat[15] && !r_ex) begin r_pc <= i_reg_wdat[7:0]; r_jv <= 1'b0; end
                    r_ex <= i_reg_wdat[16];
                end
                2'd2: if (w_stop) r_pda <= i_reg_wdat[7:0];
                default: ;
            endcase
        end
    end
    assign o_end_irq = r_eirq;

    wire unused = &{1'b0, w_retire, r_tn0, w_mul[63:48], w_wa2[0]};
endmodule
`default_nettype wire
