//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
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
//
//      Not covered: the core's own fetch line buffer, which the same pulse clears. It
//      only holds stale words if code jumps back into the line it is running from after
//      SYNCI, and BUG-032 loses such jumps today.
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

    mips32_1 #(.A(32), .D(32), .O(5)) u_core (
        .i_clk(clk), .i_rst_n(core_rst_n), .ll_invalidate(1'b0),
        .i_HSEL(c_HSEL), .i_HWRITE(c_HWRITE), .i_HTRANS(c_HTRANS), .i_HSIZE(c_HSIZE),
        .i_HPROT(c_HPROT), .i_HADDR(c_HADDR), .i_HWDATA(c_HWDATA), .i_HRDATA(c_HRDATA),
        .i_HREADY(c_HREADY),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .hw_irq(6'b0),
        .o_icache_invalidate(core_inval));

    icache_4kb u_icache (
        .clk(clk), .rst_n(cache_rst_n), .i_invalidate(core_inval && !no_invalidate),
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
        foreach (ram[i]) ram[i] = 32'h0000_0000;
        foreach (rom[i]) rom[i] = 32'h0000_0000;
        // Boot: jump to kseg0
        rom[3]   = 32'h3C08_8000;        // lui   t0, 0x8000
        rom[4]   = 32'h0100_0008;        // jr    t0
        rom[5]   = 32'h0000_0000;        //  nop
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
        if (errors == 0) $display("PASS: icache_smc_tb");
        else             $display("FAIL: icache_smc_tb (%0d errors)", errors);
        $finish;
    end
endmodule
`default_nettype wire
