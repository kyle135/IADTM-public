//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        icache_smc_tb.sv
//  Module:      icache_smc_tb
//  Description:
//      Self-modifying code through a real mips32_1 core and icache_4kb (FEAT-015). The
//      core runs a target line T once so it is cached, stores a new instruction over T,
//      runs SYNCI (or, with +CACHE_OP, CACHE Hit Invalidate I), then runs T again. The
//      new instruction must run, and T must be fetched from the bus again.
//
//      Plusargs:
//        +CACHE_OP       Use CACHE 0x10 (Hit Invalidate, I-cache) instead of SYNCI.
//        +NO_INVALIDATE  Mutant: tie the I-cache's i_invalidate low. Must FAIL.
//        +CACHEABLE_ALL  Mutant: force both MMU cacheable outputs high. Must FAIL.
//
//      Not covered: the core's own fetch line buffer, which the same pulse clears. It
//      only holds stale words if code jumps back into the line it is running from after
//      SYNCI, and BUG-032 loses such jumps today.
//
//      The boot ROM (kseg1, uncached) first clears Status.ERL, which is set at reset and
//      leaves kuseg unmapped (BUG-043), then writes one 4KEc TLB entry whose even page
//      (C=2, uncached) and odd page (C=3, cacheable) both map physical page 0, and stores
//      through both and through kseg1. HPROT[3]
//      (cacheable) is checked on every fetch (0 from kseg1, 1 from kseg0) and on those
//      stores and the kseg0 patch store (FEAT-015 step 3).
//
//      The core leaves reset after the cache's 256-cycle reset sweep, so T's first run
//      fills the cache instead of bypassing it. Jumps sit on the first word of a line
//      (BUG-032).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module icache_smc_tb;
    logic clk = 1'b0, cache_rst_n = 1'b0, core_rst_n = 1'b0;
    always #5 clk = ~clk;

    // Core instruction port
    logic        c_HSEL, c_HWRITE;
    logic [1:0]  c_HTRANS;
    logic [2:0]  c_HSIZE;
    logic [3:0]  c_HPROT;
    logic [31:0] c_HADDR, c_HWDATA, c_HRDATA;
    logic        c_HREADY;
    // Core data port
    logic        d_HSEL, d_HWRITE;
    logic [1:0]  d_HTRANS;
    logic [2:0]  d_HSIZE;
    logic [3:0]  d_HPROT;
    logic [31:0] d_HADDR, d_HWDATA, d_HRDATA;
    // Cache to memory
    logic [31:0] m_HADDR, m_HWDATA, m_HRDATA;
    logic [1:0]  m_HTRANS;
    logic        m_HWRITE, m_HREADY;
    logic [2:0]  m_HSIZE;
    logic [3:0]  m_HPROT;

    logic core_inval;
    logic no_invalidate;
    initial no_invalidate = $test$plusargs("NO_INVALIDATE");

    // FEAT-039 line port between the core's fetch unit and the I-cache
    localparam bit LINE_PORT = 1'b1;
    logic          iline_req, iline_cacheable, iline_hit;
    logic [31:0]   iline_addr;
    logic [127:0]  iline_data;
    mips32_1 #(.A(32), .D(32), .O(5), .LINE_PORT(LINE_PORT)) u_core (
        .i_clk(clk), .i_rst_n(core_rst_n), .ll_invalidate(1'b0),
        .i_HSEL(c_HSEL), .i_HWRITE(c_HWRITE), .i_HTRANS(c_HTRANS), .i_HSIZE(c_HSIZE),
        .i_HPROT(c_HPROT), .i_HADDR(c_HADDR), .i_HWDATA(c_HWDATA), .i_HRDATA(c_HRDATA),
        .i_HREADY(c_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(6'b0), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .i_cop2_rdat(32'h0), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),   // no CP2
        .o_icache_invalidate(core_inval), .o_dcache_invalidate(),
        .o_iline_req(iline_req), .o_iline_addr(iline_addr), .o_iline_cacheable(iline_cacheable),
        .i_iline_hit(iline_hit), .i_iline_data(iline_data),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    icache_4kb u_icache (
        .clk(clk), .rst_n(cache_rst_n), .i_invalidate(core_inval && !no_invalidate),
        .i_snoop(1'b0), .i_snoop_addr(32'h0),   // SYNCI/CACHE path only; snooping is in mips32_1x4_coh_tb
        .i_line_req(iline_req), .i_line_addr(iline_addr), .i_line_cacheable(iline_cacheable),
        .o_line_hit(iline_hit), .o_line_data(iline_data),
        .i_HADDR(c_HADDR), .i_HWRITE(c_HWRITE), .i_HSIZE(c_HSIZE), .i_HTRANS(c_HTRANS),
        .i_HPROT(c_HPROT), .i_HWDATA(c_HWDATA), .i_HRDATA(c_HRDATA), .i_HREADY(c_HREADY),
        .o_HADDR(m_HADDR), .o_HWRITE(m_HWRITE), .o_HSIZE(m_HSIZE), .o_HTRANS(m_HTRANS),
        .o_HPROT(m_HPROT), .o_HWDATA(m_HWDATA), .o_HRDATA(m_HRDATA), .o_HREADY(m_HREADY));

    //-------------------------------------------------------------------------------
    // Memory: RAM at physical 0 (shared by both ports), ROM at 1FC0_0000
    //-------------------------------------------------------------------------------
    logic [31:0] ram [0:255];
    logic [31:0] rom [0:255];
    function automatic logic [31:0] mem_read(input logic [31:0] a);
        if (a[31:28] == 4'h0) mem_read = ram[a[9:2]];
        else                  mem_read = rom[a[9:2]];
    endfunction

    // Instruction side: zero wait states; count NONSEQ beats that start a fill of T
    logic        i_dp = 1'b0;
    logic [31:0] i_dp_addr = '0;
    int          t_fetches = 0;
    assign m_HREADY = 1'b1;
    assign m_HRDATA = mem_read(i_dp_addr);
    always @(posedge clk) begin
        i_dp <= m_HTRANS[1];
        if (m_HTRANS[1]) i_dp_addr <= m_HADDR;
        if (m_HTRANS == 2'b10 && m_HADDR == 32'h0000_0200) t_fetches <= t_fetches + 1;
    end

    // Data side: word stores into RAM, one data phase after the address phase
    logic        d_dp_w = 1'b0;
    logic [31:0] d_dp_addr = '0;
    assign d_HRDATA = mem_read(d_dp_addr);
    always @(posedge clk) begin
        if (d_dp_w && d_dp_addr[31:28] == 4'h0) ram[d_dp_addr[9:2]] = d_HWDATA;
        d_dp_w <= d_HSEL && d_HTRANS[1] && d_HWRITE;
        if (d_HSEL && d_HTRANS[1]) d_dp_addr <= d_HADDR;
    end

    // HPROT[3] checks on the core's ports: every fetch burst's NONSEQ beat, every store beat
    int prot_errs = 0;
    bit seen_200, seen_300, seen_304, seen_308;
    always @(posedge clk) if (core_rst_n) begin
        if (c_HTRANS == 2'b10) begin
            if (c_HADDR[31:28] == 4'h1 && c_HPROT[3] !== 1'b0) begin
                $display("FAIL: kseg1 fetch %08h has HPROT[3]=1", c_HADDR); prot_errs++;
            end
            if (c_HADDR[31:28] == 4'h0 && c_HPROT[3] !== 1'b1) begin
                $display("FAIL: kseg0 fetch %08h has HPROT[3]=0", c_HADDR); prot_errs++;
            end
        end
        if (d_HSEL && d_HTRANS[1] && d_HWRITE) begin  // NONSEQ or SEQ (consecutive words)
            case (d_HADDR)
                32'h0000_0200: begin seen_200 = 1; if (d_HPROT[3] !== 1'b1) begin $display("FAIL: kseg0 store HPROT[3]=0"); prot_errs++; end end
                32'h0000_0300: begin seen_300 = 1; if (d_HPROT[3] !== 1'b0) begin $display("FAIL: mapped C=2 store HPROT[3]=1"); prot_errs++; end end
                32'h0000_0304: begin seen_304 = 1; if (d_HPROT[3] !== 1'b1) begin $display("FAIL: mapped C=3 store HPROT[3]=0"); prot_errs++; end end
                32'h0000_0308: begin seen_308 = 1; if (d_HPROT[3] !== 1'b0) begin $display("FAIL: kseg1 store HPROT[3]=1"); prot_errs++; end end
                default: ;
            endcase
        end
    end

    wire [31:0] r_t1 = u_core.u_registers.gpr[9];
    wire [31:0] r_t2 = u_core.u_registers.gpr[10];
    wire [31:0] r_s0 = u_core.u_registers.gpr[16];
    wire [31:0] r_ra = u_core.u_registers.gpr[31];

    int errors = 0;
    task automatic check(input string what, input logic [31:0] got, input logic [31:0] exp);
        if (got !== exp) begin
            $display("FAIL: %s = %08h, expected %08h", what, got, exp);
            errors++;
        end else begin
            $display("INFO: %s = %08h", what, got);
        end
    endtask

    initial begin
        if ($test$plusargs("CACHEABLE_ALL")) begin
            force u_core.if_phys_cacheable     = 1'b1;
            force u_core.memory_phys_cacheable = 1'b1;
        end
        foreach (ram[i]) ram[i] = 32'h0000_0000;
        foreach (rom[i]) rom[i] = 32'h0000_0000;
        // Boot (kseg1): TLB entry 0 maps the pair at 0x0040_0000: even page C=2
        // (uncached), odd page 0x0040_1000 C=3 (cacheable), both to physical page 0;
        // store through both and through kseg1; jump to kseg0
        rom[0]   = 32'h3C08_0040;        // lui   t0, 0x0040         (BEV)
        rom[1]   = 32'h4088_6000;        // mtc0  t0, Status         (ERL clear: kuseg mapped)
        rom[3]   = 32'h3C18_0040;        // lui   t8, 0x0040
        rom[4]   = 32'h4098_5000;        // mtc0  t8, EntryHi        (VPN2 0x0040_0, ASID 0)
        rom[5]   = 32'h3419_0017;        // ori   t9, zero, 0x0017   (PFN 0, C=2, D V G)
        rom[6]   = 32'h4099_1000;        // mtc0  t9, EntryLo0
        rom[7]   = 32'h4080_0000;        // mtc0  zero, Index
        rom[9]   = 32'h3419_001F;        // ori   t9, zero, 0x001F   (PFN 0, C=3, D V G)
        rom[10]  = 32'h4099_1800;        // mtc0  t9, EntryLo1
        rom[12]  = 32'h4200_0002;        // tlbwi                    (PageMask 0: 4 KB pages)
        rom[21]  = 32'h3C18_0040;        // lui   t8, 0x0040
        rom[22]  = 32'hAF00_0300;        // sw    zero, 0x0300(t8)   (mapped, C=2)
        rom[23]  = 32'hAF00_1304;        // sw    zero, 0x1304(t8)   (mapped, C=3)
        rom[24]  = 32'h3C19_A000;        // lui   t9, 0xA000
        rom[25]  = 32'hAF20_0308;        // sw    zero, 0x0308(t9)   (kseg1)
        rom[26]  = 32'h3C08_8000;        // lui   t0, 0x8000
        rom[28]  = 32'h0100_0008;        // jr    t0
        rom[29]  = 32'h0000_0000;        //  nop
        // 0x8000_0000: build the new words, then run T once
        ram[0]   = 32'h3C0E_8000;        // lui   t6, 0x8000
        ram[1]   = 32'h35CE_0040;        // ori   t6, t6, 0x0040     (T returns to R1)
        ram[2]   = 32'h3C0C_2529;        // lui   t4, 0x2529
        ram[3]   = 32'h358C_0100;        // ori   t4, t4, 0x0100     (addiu t1, t1, 0x100)
        ram[8]   = 32'h0800_0080;        // j     T
        ram[9]   = 32'h0000_0000;        //  nop
        // R1, 0x8000_0040: patch, synchronise, run T again
        ram[16]  = 32'h3C0D_8000;        // lui   t5, 0x8000
        ram[17]  = 32'hADAC_0200;        // sw    t4, 0x200(t5)      (patch T)
        ram[18]  = $test$plusargs("CACHE_OP")
                 ? 32'hBDB0_0200         // cache 0x10, 0x200(t5)    (Hit Invalidate I)
                 : 32'h05BF_0200;        // synci 0x200(t5)
        ram[19]  = 32'h35AE_0080;        // ori   t6, t5, 0x0080     (T returns to R2)
        ram[24]  = 32'h0800_0080;        // j     T
        ram[25]  = 32'h0000_0000;        //  nop
        // R2, 0x8000_0080 / 0x8000_00C0: flag done and spin between two lines
        ram[32]  = 32'h0800_0030;        // j     0x8000_00C0
        ram[33]  = 32'h340A_0001;        //  ori  t2, zero, 1
        ram[48]  = 32'h0800_0020;        // j     0x8000_0080
        ram[49]  = 32'h0000_0000;        //  nop
        // T, 0x8000_0200
        ram[128] = 32'h2529_0001;        // addiu t1, t1, 1          (patched to 0x100)
        ram[132] = 32'h01C0_0008;        // jr    t6
        ram[133] = 32'h0000_0000;        //  nop

        repeat (5) @(posedge clk);
        cache_rst_n <= 1'b1;
        repeat (300) @(posedge clk);     // past the reset sweep
        core_rst_n <= 1'b1;
        repeat (3000) @(posedge clk);

        check("t2 (reached end)",          r_t2, 32'h0000_0001);
        check("t1 (T old once, new once)", r_t1, 32'h0000_0101);
        check("s0 (CACHE rt untouched)",   r_s0, 32'h0000_0000);
        check("ra (SYNCI does not link)",  r_ra, 32'h0000_0000);
        if (t_fetches != 2) begin
            $display("FAIL: T line fetched from the bus %0d times, expected 2", t_fetches);
            errors++;
        end else begin
            $display("INFO: T line fetched from the bus %0d times", t_fetches);
        end
        if (!(seen_200 && seen_300 && seen_304 && seen_308)) begin
            $display("FAIL: stores seen 200=%0b 300=%0b 304=%0b 308=%0b", seen_200, seen_300, seen_304, seen_308);
            errors++;
        end
        if (prot_errs != 0) errors += prot_errs;
        else $display("INFO: HPROT[3] correct on every fetch and on the four stores");
        if (errors == 0) $display("PASS: icache_smc_tb");
        else             $display("FAIL: icache_smc_tb (%0d errors)", errors);
        $finish;
    end
endmodule
`default_nettype wire
