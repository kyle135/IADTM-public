//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        icache_core_tb.sv
//  Module:      icache_core_tb
//  Description:
//      A real mips32_1 core fetching through icache_4kb from an AHB memory, with and
//      without wait states. The core boots from the uncached ROM at BFC0_0000, jumps to
//      kseg0 (physical 0, inside the cacheable window) and runs two lines that jump
//      to each other forever. Checks: the counters the loop keeps stay consistent, the
//      bus saw each loop line once rather than once per pass, and the same program with
//      the cache replaced by a wire-through is slower and fetches every pass.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module icache_core_env #(
    parameter int WAIT_STATES = 0,
    parameter bit USE_CACHE   = 1'b1
) (
    output logic        done,
    output int          cacheable_beats,
    output logic [31:0] r_t1,
    output logic [31:0] r_t2,
    output logic [31:0] r_t3
);
    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    // Core instruction port
    logic        c_HSEL, c_HWRITE;
    logic [1:0]  c_HTRANS;
    logic [2:0]  c_HSIZE;
    logic [3:0]  c_HPROT;
    logic [31:0] c_HADDR, c_HWDATA, c_HRDATA;
    logic        c_HREADY;
    // Core data port (unused by the program)
    logic        d_HSEL, d_HWRITE;
    logic [1:0]  d_HTRANS;
    logic [2:0]  d_HSIZE;
    logic [3:0]  d_HPROT;
    logic [31:0] d_HADDR, d_HWDATA;
    // Bus side
    logic [31:0] m_HADDR, m_HWDATA, m_HRDATA;
    logic [1:0]  m_HTRANS;
    logic        m_HWRITE, m_HREADY;
    logic [2:0]  m_HSIZE;
    logic [3:0]  m_HPROT;

    // FEAT-039 line port between the core's fetch unit and the I-cache (none without one)
    localparam bit LINE_PORT = USE_CACHE;
    logic          iline_req, iline_cacheable, iline_hit;
    logic [31:0]   iline_addr;
    logic [127:0]  iline_data;
    mips32_1 #(.A(32), .D(32), .O(5), .LINE_PORT(LINE_PORT)) u_core (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(c_HSEL), .i_HWRITE(c_HWRITE), .i_HTRANS(c_HTRANS), .i_HSIZE(c_HSIZE),
        .i_HPROT(c_HPROT), .i_HADDR(c_HADDR), .i_HWDATA(c_HWDATA), .i_HRDATA(c_HRDATA),
        .i_HREADY(c_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(32'h0), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(6'b0), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0), .o_icache_invalidate(), .o_dcache_invalidate(),
        .i_cop2_rdat(32'h0), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),   // no CP2
        .o_iline_req(iline_req), .o_iline_addr(iline_addr), .o_iline_cacheable(iline_cacheable),
        .i_iline_hit(iline_hit), .i_iline_data(iline_data),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    generate
        if (USE_CACHE) begin : g_cache
            icache_4kb u_icache (
                .clk(clk), .rst_n(rst_n), .i_invalidate(1'b0), .i_snoop(1'b0), .i_snoop_addr(32'h0),
        .i_line_req(iline_req), .i_line_addr(iline_addr), .i_line_cacheable(iline_cacheable),
        .o_line_hit(iline_hit), .o_line_data(iline_data),
                .i_HADDR(c_HADDR), .i_HWRITE(c_HWRITE), .i_HSIZE(c_HSIZE), .i_HTRANS(c_HTRANS),
                .i_HPROT(c_HPROT), .i_HWDATA(c_HWDATA), .i_HRDATA(c_HRDATA), .i_HREADY(c_HREADY),
                .o_HADDR(m_HADDR), .o_HWRITE(m_HWRITE), .o_HSIZE(m_HSIZE), .o_HTRANS(m_HTRANS),
                .o_HPROT(m_HPROT), .o_HWDATA(m_HWDATA), .o_HRDATA(m_HRDATA), .o_HREADY(m_HREADY));
        end else begin : g_wire
            assign m_HADDR  = c_HADDR;
            assign m_HWRITE = c_HWRITE;
            assign m_HSIZE  = c_HSIZE;
            assign m_HTRANS = c_HTRANS;
            assign m_HPROT  = c_HPROT;
            assign m_HWDATA = c_HWDATA;
            assign c_HRDATA = m_HRDATA;
            assign c_HREADY = m_HREADY;
            assign iline_hit  = 1'b0;
            assign iline_data = '0;
        end
    endgenerate

    //-------------------------------------------------------------------------------
    // Memory: RAM image at physical 0, ROM at 1FC0_0000
    //-------------------------------------------------------------------------------
    logic [31:0] ram [0:255];
    logic [31:0] rom [0:255];

    function automatic logic [31:0] mem_read(input logic [31:0] a);
        if (a[31:28] == 4'h0) mem_read = ram[a[9:2]];
        else                  mem_read = rom[a[9:2]];
    endfunction

    logic        dp = 1'b0;
    logic [31:0] dp_addr = '0;
    int          wait_left = 0;

    assign m_HREADY = !(dp && wait_left != 0);
    assign m_HRDATA = mem_read(dp_addr);

    always_ff @(posedge clk) begin
        if (dp && wait_left != 0) begin
            wait_left <= wait_left - 1;
        end else begin
            dp <= 1'b0;
            if (m_HTRANS[1]) begin
                dp        <= 1'b1;
                dp_addr   <= m_HADDR;
                wait_left <= WAIT_STATES;
                if (warm && m_HADDR[31:28] == 4'h0) cacheable_beats <= cacheable_beats + 1;
            end
        end
    end

    // Beats before the 256-cycle reset sweep ends are bypassed by design; count after it
    logic warm = 1'b0;
    assign r_t1 = u_core.u_registers.gpr[9];
    assign r_t2 = u_core.u_registers.gpr[10];
    assign r_t3 = u_core.u_registers.gpr[11];

    initial begin
        done = 1'b0;
        cacheable_beats = 0;
        foreach (ram[i]) ram[i] = 32'h0000_0000;
        foreach (rom[i]) rom[i] = 32'h0000_0000;
        // Boot: jump to kseg0 (the jr sits mid-line; see BUG-032)
        rom[3] = 32'h3C08_8000;          // lui t0, 0x8000
        rom[4] = 32'h0100_0008;          // jr  t0
        rom[5] = 32'h0000_0000;          //  nop
        // Two lines in kseg0 that jump to each other forever. A jump sits on the first word
        // of a line (the placement the exception bench uses): a jump in RD while the PC is
        // held for a line refill is lost (BUG-032), and so is a taken branch to a line the
        // core already buffers, which rules out a conditional loop.
        // Lines 0-1 (0x8000_0000)
        ram[0]  = 32'h2529_0001;         // addiu t1, t1, 1
        ram[4]  = 32'h0800_0040;         // j     0x8000_0100
        ram[5]  = 32'h254A_0002;         //  addiu t2, t2, 2 (delay slot)
        // Lines 16-17 (0x8000_0100)
        ram[64] = 32'h256B_0003;         // addiu t3, t3, 3
        ram[68] = 32'h0800_0000;         // j     0x8000_0000
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (600) @(posedge clk);
        warm = 1'b1;
        repeat (5400) @(posedge clk);
        done = 1'b1;
    end
endmodule

module icache_core_tb;
    logic done0, done1, done2, done3;
    int   beats0, beats1, beats2, beats3;
    logic [31:0] a1, a2, a3, b1, b2, b3, c1, c2, c3, d1, d2, d3;

    icache_core_env #(.WAIT_STATES(0), .USE_CACHE(1)) u_cached  (done0, beats0, a1, a2, a3);
    icache_core_env #(.WAIT_STATES(0), .USE_CACHE(0)) u_plain   (done1, beats1, b1, b2, b3);
    icache_core_env #(.WAIT_STATES(3), .USE_CACHE(1)) u_cached_w (done2, beats2, c1, c2, c3);
    icache_core_env #(.WAIT_STATES(3), .USE_CACHE(0)) u_plain_w  (done3, beats3, d1, d2, d3);

    int pass_cnt = 0, fail_cnt = 0;
    task automatic check(input bit ok, input string name);
        if (ok) pass_cnt++;
        else begin
            fail_cnt++;
            $display("FAIL: %s", name);
        end
    endtask

    // The counters advance together: t2 = 2 * t1 and t3 = 3 * t1, give or take the pass
    // that is in flight when the run stops.
    function automatic bit consistent(input logic [31:0] t1, input logic [31:0] t2, input logic [31:0] t3);
        consistent = (t1 > 0) &&
                     (t2 == 2 * t1 || t2 == 2 * (t1 - 1)) &&
                     (t3 == 3 * t1 || t3 == 3 * (t1 - 1));
    endfunction

    initial begin
        wait (done0 && done1 && done2 && done3);
        $display("INFO: passes t1: cached %0d / %0d with waits, plain %0d / %0d", a1, c1, b1, d1);
        $display("INFO: bus beats in the cacheable window: cached %0d / %0d with waits, plain %0d / %0d",
                 beats0, beats2, beats1, beats3);
        check(consistent(a1, a2, a3), $sformatf("cached: counters agree (%0d/%0d/%0d)", a1, a2, a3));
        check(consistent(b1, b2, b3), $sformatf("plain: counters agree (%0d/%0d/%0d)", b1, b2, b3));
        check(consistent(c1, c2, c3), $sformatf("cached with waits: counters agree (%0d/%0d/%0d)", c1, c2, c3));
        check(consistent(d1, d2, d3), $sformatf("plain with waits: counters agree (%0d/%0d/%0d)", d1, d2, d3));
        check(beats1 > 100 && beats3 > 100, $sformatf("without the cache every pass fetches (%0d, %0d beats)", beats1, beats3));
        check(beats0 <= 4, $sformatf("cached: the warm loop makes no bus fetches (%0d beats)", beats0));
        check(beats2 <= 4, $sformatf("cached with waits: no bus fetches (%0d beats)", beats2));
        check(a1 > 50, $sformatf("cached loop runs with no wait states (%0d passes)", a1));
        check(c1 > d1, $sformatf("cached loop runs faster with waits (%0d vs %0d passes)", c1, d1));
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: icache_core_tb");
        else               $fatal(1, "FAIL: icache_core_tb");
        $finish;
    end
endmodule
