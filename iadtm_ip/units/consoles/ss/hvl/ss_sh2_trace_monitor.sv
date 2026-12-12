//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_sh2_trace_monitor.sv
//  Module:      ss_sh2_trace_monitor
//  Description:
//      Writes hit_sh2's event trace in the format sw/tools/sh2_ref.py writes and
//      compares (I, R, S and X records; see that file's header). Connected to the
//      core's write ports and trace strobes by the bench. Within one clock it prints
//      the general register write, then SR, GBR, VBR, MACH, MACL and PR, the order the
//      core keeps for instructions that write several registers.
//
//      Plusargs: +TRACE=<file> (default sh2_rtl.trace)
//  Date:        2026-12-12
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_sh2_trace_monitor (
    input  wire          i_clk,
    input  wire          i_rst_n,
    input  wire          i_adv,           // the core's state advances this clock
    input  wire  [31:0]  i_pc,            // address of the instruction in progress
    input  wire  [15:0]  i_ir,            // its opcode
    input  wire          i_tr_i,          // an instruction executes
    input  wire          i_tr_ifault,     // its fetch faulted
    input  wire          i_gpr_we,
    input  wire  [3:0]   i_gpr_wi,
    input  wire  [31:0]  i_gpr_wd,
    input  wire  [5:0]   i_ctl_we,        // SR, GBR, VBR, MACH, MACL, PR (bit 5 = SR)
    input  wire  [31:0]  i_sr_wd,
    input  wire  [31:0]  i_gbr_wd,
    input  wire  [31:0]  i_vbr_wd,
    input  wire  [31:0]  i_mach_wd,
    input  wire  [31:0]  i_macl_wd,
    input  wire  [31:0]  i_pr_wd,
    input  wire          i_tr_s,          // a store completes
    input  wire          i_bus_ready,
    input  wire  [26:0]  i_bus_adr,
    input  wire  [3:0]   i_bus_be,
    input  wire  [31:0]  i_bus_wdat,
    input  wire          i_tr_x,          // an exception is taken
    input  wire  [7:0]   i_xvec,
    input  wire  [31:0]  i_xpc,
    input  wire  [31:0]  i_sr,
    input  wire          i_xint,
    input  wire          i_xnmi,
    input  wire  [3:0]   i_xlvl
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

    always @(posedge i_clk) begin
        if (i_rst_n && i_adv) begin
            if (i_tr_i) begin
                if (i_tr_ifault) $fdisplay(fd, "I %08x ----", i_pc);
                else             $fdisplay(fd, "I %08x %04x", i_pc, i_ir);
            end
            if (i_gpr_we)    $fdisplay(fd, "R %0d %08x %08x", i_gpr_wi, i_gpr_wd, i_pc);
            if (i_ctl_we[5]) $fdisplay(fd, "R sr %08x %08x", i_sr_wd & 32'h3F3, i_pc);
            if (i_ctl_we[4]) $fdisplay(fd, "R gbr %08x %08x", i_gbr_wd, i_pc);
            if (i_ctl_we[3]) $fdisplay(fd, "R vbr %08x %08x", i_vbr_wd, i_pc);
            if (i_ctl_we[2]) $fdisplay(fd, "R mach %08x %08x", i_mach_wd, i_pc);
            if (i_ctl_we[1]) $fdisplay(fd, "R macl %08x %08x", i_macl_wd, i_pc);
            if (i_ctl_we[0]) $fdisplay(fd, "R pr %08x %08x", i_pr_wd, i_pc);
            if (i_tr_s && i_bus_ready)
                $fdisplay(fd, "S %08x %x %08x %08x", {5'b0, i_bus_adr[26:2], 2'b00},
                          i_bus_be, lanes(i_bus_be, i_bus_wdat), i_pc);
            if (i_tr_x) begin
                if (i_xnmi)      $fdisplay(fd, "X %0d %08x %08x nmi", i_xvec, i_xpc, i_sr);
                else if (i_xint) $fdisplay(fd, "X %0d %08x %08x irl%0d", i_xvec, i_xpc, i_sr,
                                           i_xlvl);
                else             $fdisplay(fd, "X %0d %08x %08x", i_xvec, i_xpc, i_sr);
            end
        end
    end

    final $fclose(fd);
endmodule
`default_nettype wire
