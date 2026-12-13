//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_sh2_trace_monitor.sv
//  Module:      ss_sh2_trace_monitor
//  Description:
//      Writes hit_sh2's event trace in the format sw/tools/sh2_ref.py writes and
//      compares (I, R, S, X, V and D records; see that file's header). Connected by the bench
//      to the core's trace ports, each of which is an event in the clock it is high.
//
//      Register writes come from two pipeline stages. Within one clock the monitor
//      prints the MA stage's (general register port 1, then SR, GBR, VBR, MACH, MACL,
//      PR, then general register port 2), then the EX stage's (general register, then
//      the control registers in the same order). An instruction's MA is never later
//      than the next instruction's EX, so the R records come out in program order;
//      the core puts each instruction's writes on the ports that give the order
//      sh2_ref.py writes them in (units/cpu/hit_sh2/doc/HIT_SH2_PIPELINE.md). With
//      i_m_lh the MA stage's MACL is printed before its MACH (the SH-1's MAC.W with
//      S = 1, which sets MACH bit 0 after writing MACL).
//
//      I, S, X and V records are separate streams in the comparison, so their order
//      against the R records within a clock does not matter. A V record is an on-chip
//      register read: address, size in bytes, the value read (zero-extended). A D
//      record is a write the DMAC makes: channel, address, size in bytes, value; the
//      comparison takes each channel's D records as a stream of its own. An X record
//      for a DMA address error carries the tag dmaae.
//
//      Plusargs: +TRACE=<file> (default sh2_rtl.trace)
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_sh2_trace_monitor (
    input  wire          i_clk,
    input  wire          i_rst_n,
    // I: an instruction executes (or its fetch faulted)
    input  wire          i_i,
    input  wire          i_i_fault,
    input  wire  [31:0]  i_i_pc,
    input  wire  [15:0]  i_i_ir,
    // MA-stage register writes
    input  wire  [31:0]  i_m_pc,          // the writing instruction (for messages)
    input  wire          i_m_g1_we,
    input  wire  [3:0]   i_m_g1_wi,
    input  wire  [31:0]  i_m_g1_wd,
    input  wire  [5:0]   i_m_ctl_we,      // SR, GBR, VBR, MACH, MACL, PR (bit 5 = SR)
    input  wire  [31:0]  i_m_ctl_wd [6],  // indexed as the bits: [5] = SR ... [0] = PR
    input  wire          i_m_lh,          // MACL before MACH
    input  wire          i_m_g2_we,
    input  wire  [3:0]   i_m_g2_wi,
    input  wire  [31:0]  i_m_g2_wd,
    // EX-stage register writes
    input  wire  [31:0]  i_e_pc,
    input  wire          i_e_g_we,
    input  wire  [3:0]   i_e_g_wi,
    input  wire  [31:0]  i_e_g_wd,
    input  wire  [5:0]   i_e_ctl_we,
    input  wire  [31:0]  i_e_ctl_wd [6],
    // S: a store completes on the bus
    input  wire          i_s,
    input  wire  [31:0]  i_s_pc,
    input  wire  [26:0]  i_bus_adr,
    input  wire  [3:0]   i_bus_be,
    input  wire  [31:0]  i_bus_wdat,
    // X: an exception is taken (i_sr = the SR pushed)
    input  wire          i_x,
    input  wire  [7:0]   i_xvec,
    input  wire  [31:0]  i_xpc,
    input  wire  [31:0]  i_sr,
    input  wire          i_xint,
    input  wire          i_xnmi,
    input  wire  [3:0]   i_xlvl,
    input  wire          i_xmod,                // an on-chip module's interrupt
    input  wire  [3:0]   i_xsrc,                // ... which (hit_sh2_intc's numbering)
    // V: an on-chip register read (sh2_ref.py replays the time-dependent ones)
    input  wire          i_v,
    input  wire  [31:0]  i_v_adr,
    input  wire  [1:0]   i_v_sz,                // 0 byte, 1 word, 2 longword
    input  wire  [31:0]  i_v_val,
    input  wire          i_xdma,                // a DMA address error (vector 10)
    // D: a write the DMAC makes
    input  wire          i_d,
    input  wire          i_d_ch,
    input  wire  [31:0]  i_d_adr,
    input  wire  [1:0]   i_d_sz,                // 0 byte, 1 word, 2 longword
    input  wire  [31:0]  i_d_val
);
    int    fd;
    string path;

    initial begin
        if (!$value$plusargs("TRACE=%s", path)) path = "sh2_rtl.trace";
        fd = $fopen(path, "w");
        if (fd == 0) $fatal(1, "ss_sh2_trace_monitor: cannot open %s", path);
    end

    function automatic logic [31:0] lanes(input logic [3:0] be, input logic [31:0] d);
        return d & {{8{be[3]}}, {8{be[2]}}, {8{be[1]}}, {8{be[0]}}};
    endfunction

    // sh2_ref.py's names for the on-chip interrupt sources, by hit_sh2_intc's number
    function automatic string msrc(input logic [3:0] n);
        case (n)
            4'd0:    return "divu";
            4'd1:    return "dmac0";
            4'd2:    return "dmac1";
            4'd3:    return "wdt-iti";
            4'd4:    return "bsc-cmi";
            4'd5:    return "sci-eri";
            4'd6:    return "sci-rxi";
            4'd7:    return "sci-txi";
            4'd8:    return "sci-tei";
            4'd9:    return "frt-ici";
            4'd10:   return "frt-oci";
            default: return "frt-ovi";
        endcase
    endfunction

    task automatic ctl(input logic [5:0] we, input logic [31:0] wd [6],
                       input logic lh, input logic [31:0] pc);
        if (we[5]) $fdisplay(fd, "R sr %08x %08x", wd[5] & 32'h3F3, pc);
        if (we[4]) $fdisplay(fd, "R gbr %08x %08x", wd[4], pc);
        if (we[3]) $fdisplay(fd, "R vbr %08x %08x", wd[3], pc);
        if (lh) begin
            if (we[1]) $fdisplay(fd, "R macl %08x %08x", wd[1], pc);
            if (we[2]) $fdisplay(fd, "R mach %08x %08x", wd[2], pc);
        end else begin
            if (we[2]) $fdisplay(fd, "R mach %08x %08x", wd[2], pc);
            if (we[1]) $fdisplay(fd, "R macl %08x %08x", wd[1], pc);
        end
        if (we[0]) $fdisplay(fd, "R pr %08x %08x", wd[0], pc);
    endtask

    always @(posedge i_clk) begin
        if (i_rst_n) begin
            if (i_i) begin
                if (i_i_fault) $fdisplay(fd, "I %08x ----", i_i_pc);
                else           $fdisplay(fd, "I %08x %04x", i_i_pc, i_i_ir);
            end
            if (i_m_g1_we) $fdisplay(fd, "R %0d %08x %08x", i_m_g1_wi, i_m_g1_wd, i_m_pc);
            ctl(i_m_ctl_we, i_m_ctl_wd, i_m_lh, i_m_pc);
            if (i_m_g2_we) $fdisplay(fd, "R %0d %08x %08x", i_m_g2_wi, i_m_g2_wd, i_m_pc);
            if (i_e_g_we)  $fdisplay(fd, "R %0d %08x %08x", i_e_g_wi, i_e_g_wd, i_e_pc);
            ctl(i_e_ctl_we, i_e_ctl_wd, 1'b0, i_e_pc);
            if (i_s)
                $fdisplay(fd, "S %08x %x %08x %08x", {5'b0, i_bus_adr[26:2], 2'b00},
                          i_bus_be, lanes(i_bus_be, i_bus_wdat), i_s_pc);
            if (i_v)
                $fdisplay(fd, "V %08x %0d %08x", i_v_adr, 1 << i_v_sz, i_v_val);
            if (i_d)
                $fdisplay(fd, "D %0d %08x %0d %08x", i_d_ch, i_d_adr, 1 << i_d_sz, i_d_val);
            if (i_x) begin
                if (i_xnmi)      $fdisplay(fd, "X %0d %08x %08x nmi", i_xvec, i_xpc, i_sr);
                else if (i_xmod) $fdisplay(fd, "X %0d %08x %08x %s", i_xvec, i_xpc, i_sr,
                                           msrc(i_xsrc));
                else if (i_xdma) $fdisplay(fd, "X %0d %08x %08x dmaae", i_xvec, i_xpc, i_sr);
                else if (i_xint) $fdisplay(fd, "X %0d %08x %08x irl%0d", i_xvec, i_xpc, i_sr,
                                           i_xlvl);
                else             $fdisplay(fd, "X %0d %08x %08x", i_xvec, i_xpc, i_sr);
            end
        end
    end

    final $fclose(fd);
endmodule
`default_nettype wire
