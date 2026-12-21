//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        dcache_core_tb.sv
//  Module:      dcache_core_tb
//  Description:
//      Differential check of dcache_4kb behind a real mips32_1 core (FEAT-015 step 4).
//      Four copies of one environment run the same straight-line program: D-cache on
//      and off (dcache_4kb ENABLE = 1 / 0, the second being wires), each with 0 and 2
//      downstream wait states. Every copy must end with the same registers and the same
//      memory. The program covers word, half and byte loads and stores to cached lines,
//      LWL/LWR/SWL/SWR, a kseg1 (uncached) alias of a cached line, LL/SC, CACHE D-cache
//      Hit Invalidate and a conflict eviction, and stores every loaded value plus a
//      running sum. The cached copies must also have served loads from the cache (the
//      core leaves reset after the cache's reset sweep).
//
//      +MUT_NO_MERGE (mutant, must FAIL): store hits do not update the cached line.
//
//      The program has no branches (BUG-032 limits where jumps can sit); it ends in two
//      lines that jump to each other.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module dcache_core_env #(
    parameter bit DCACHE_EN = 1'b1,
    parameter int WAITS     = 0
) (
    output int hits
);
    logic clk = 1'b0, rst_n = 1'b0, cache_rst_n = 1'b0;
    always #5 clk = ~clk;

    logic        c_HSEL, c_HWRITE;          // Core instruction port
    logic [1:0]  c_HTRANS;
    logic [2:0]  c_HSIZE;
    logic [3:0]  c_HPROT;
    logic [31:0] c_HADDR, c_HWDATA, c_HRDATA;
    logic        c_HREADY;
    logic        d_HSEL, d_HWRITE;          // Core data port
    logic [1:0]  d_HTRANS;
    logic [2:0]  d_HSIZE;
    logic [3:0]  d_HPROT;
    logic [31:0] d_HADDR, d_HWDATA, d_HRDATA;
    logic        d_HREADY;
    logic [31:0] m_HADDR, m_HWDATA, m_HRDATA;  // D-cache to memory
    logic        m_HWRITE, m_HREADY;
    logic [1:0]  m_HTRANS;
    logic [2:0]  m_HSIZE;
    logic [3:0]  m_HPROT;
    logic        dinv;

    mips32_1 #(.A(32), .D(32), .O(5)) u_core (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(c_HSEL), .i_HWRITE(c_HWRITE), .i_HTRANS(c_HTRANS), .i_HSIZE(c_HSIZE),
        .i_HPROT(c_HPROT), .i_HADDR(c_HADDR), .i_HWDATA(c_HWDATA), .i_HRDATA(c_HRDATA),
        .i_HREADY(c_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(d_HREADY), .d_HRESP(1'b0), .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(6'b0), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .i_cop2_rdat(32'h0), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),   // no CP2
        .o_icache_invalidate(), .o_dcache_invalidate(dinv),
        .i_iline_hit(1'b0), .i_iline_data('0),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    dcache_4kb #(.ENABLE(DCACHE_EN)) u_dcache (
        .clk(clk), .rst_n(cache_rst_n), .i_invalidate(dinv), .i_snoop(1'b0), .i_snoop_addr(32'h0),
        .i_HSEL(d_HSEL), .i_HADDR(d_HADDR), .i_HWRITE(d_HWRITE), .i_HSIZE(d_HSIZE),
        .i_HTRANS(d_HTRANS), .i_HPROT(d_HPROT), .i_HWDATA(d_HWDATA),
        .i_HRDATA(d_HRDATA), .i_HREADY(d_HREADY),
        .o_HADDR(m_HADDR), .o_HWRITE(m_HWRITE), .o_HSIZE(m_HSIZE), .o_HTRANS(m_HTRANS),
        .o_HPROT(m_HPROT), .o_HWDATA(m_HWDATA), .o_HRDATA(m_HRDATA), .o_HREADY(m_HREADY));

    generate if (DCACHE_EN) begin : g_count
        always @(posedge clk)
            if (u_dcache.g_cache.state_r == 3'd1 && u_dcache.g_cache.tag_hit_c) hits <= hits + 1;
        initial if ($test$plusargs("MUT_NO_MERGE")) force u_dcache.g_cache.st_update_c = 1'b0;
    end endgenerate

    //-------------------------------------------------------------------------------
    // Memory: RAM at physical 0 (8 KB), ROM at 1FC0_0000. Both ports read it with zero
    // wait states on the instruction side and WAITS on the data side; data writes are
    // HSIZE-aware, as on the board (word writes are aligned down).
    //-------------------------------------------------------------------------------
    logic [31:0] ram [0:2047];
    logic [31:0] rom [0:63];
    function automatic logic [31:0] rd(input logic [31:0] a);
        rd = (a[31:28] == 4'h0) ? ram[a[12:2]] : rom[a[7:2]];
    endfunction

    logic        i_dp = 1'b0;
    logic [31:0] i_dp_addr = '0;
    assign c_HREADY = 1'b1;
    assign c_HRDATA = rd(i_dp_addr);
    always @(posedge clk) begin
        i_dp <= c_HTRANS[1];
        if (c_HTRANS[1]) i_dp_addr <= c_HADDR;
    end

    logic        m_dp = 1'b0, m_wr = 1'b0;
    logic [31:0] m_addr = '0;
    logic [2:0]  m_size = 3'b010;
    int          m_wait = 0;
    assign m_HREADY = !(m_dp && m_wait != 0);
    assign m_HRDATA = rd(m_addr);
    always @(posedge clk) begin
        if (m_dp && m_wait != 0) begin
            m_wait <= m_wait - 1;
        end else begin
            if (m_dp && m_wr && m_addr[31:28] == 4'h0) begin
                case (m_size)
                    3'b000:  ram[m_addr[12:2]][8*m_addr[1:0] +: 8] = m_HWDATA[8*m_addr[1:0] +: 8];
                    3'b001:  ram[m_addr[12:2]][16*m_addr[1] +: 16] = m_HWDATA[16*m_addr[1] +: 16];
                    default: ram[m_addr[12:2]]                     = m_HWDATA;
                endcase
            end
            m_dp <= 1'b0;
            if (m_HTRANS[1]) begin
                m_dp   <= 1'b1;
                m_addr <= m_HADDR;
                m_wr   <= m_HWRITE;
                m_size <= m_HSIZE;
                m_wait <= WAITS;
            end
        end
    end

    initial begin
        hits = 0;
        // Code area (below 0x400) zero, so the program falls through NOPs to its end loop;
        // data area filled with a pattern
        foreach (ram[i]) ram[i] = (i < 256) ? 32'h0 : 32'h9E37_79B1 * (i + 1);
        foreach (rom[i]) rom[i] = 32'h0000_0000;
        rom[3] = 32'h3C1A_8000;          // lui   k0, 0x8000
        rom[4] = 32'h0340_0008;          // jr    k0
        rom[5] = 32'h0000_0000;          //  nop
        // Program at 0x8000_0000 (data at 0x8000_0400, results at 0x8000_0600)
        ram[  0] = 32'h3C08_8000;  // lui   t0, 0x8000
        ram[  1] = 32'h3508_0400;  // ori   t0, t0, 0x0400
        ram[  2] = 32'h3C09_A000;  // lui   t1, 0xA000
        ram[  3] = 32'h3529_0400;  // ori   t1, t1, 0x0400
        ram[  4] = 32'h3C0A_8000;  // lui   t2, 0x8000
        ram[  5] = 32'h354A_0600;  // ori   t2, t2, 0x0600
        ram[  6] = 32'h8D0B_0000;  // lw    t3, 0x0(t0)
        ram[  7] = 32'hAD4B_0000;  // sw    t3, 0x0(t2)
        ram[  8] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[  9] = 32'h8D0B_0004;  // lw    t3, 0x4(t0)
        ram[ 10] = 32'hAD4B_0004;  // sw    t3, 0x4(t2)
        ram[ 11] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 12] = 32'h8D0B_0008;  // lw    t3, 0x8(t0)
        ram[ 13] = 32'hAD4B_0008;  // sw    t3, 0x8(t2)
        ram[ 14] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 15] = 32'h8D0B_000C;  // lw    t3, 0xC(t0)
        ram[ 16] = 32'hAD4B_000C;  // sw    t3, 0xC(t2)
        ram[ 17] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 18] = 32'h8D0B_0010;  // lw    t3, 0x10(t0)
        ram[ 19] = 32'hAD4B_0010;  // sw    t3, 0x10(t2)
        ram[ 20] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 21] = 32'h8D0B_0000;  // lw    t3, 0x0(t0)
        ram[ 22] = 32'hAD4B_0014;  // sw    t3, 0x14(t2)
        ram[ 23] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 24] = 32'h810B_0001;  // lb    t3, 0x1(t0)
        ram[ 25] = 32'hAD4B_0018;  // sw    t3, 0x18(t2)
        ram[ 26] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 27] = 32'h910B_0003;  // lbu   t3, 0x3(t0)
        ram[ 28] = 32'hAD4B_001C;  // sw    t3, 0x1C(t2)
        ram[ 29] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 30] = 32'h850B_0002;  // lh    t3, 0x2(t0)
        ram[ 31] = 32'hAD4B_0020;  // sw    t3, 0x20(t2)
        ram[ 32] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 33] = 32'h950B_0006;  // lhu   t3, 0x6(t0)
        ram[ 34] = 32'hAD4B_0024;  // sw    t3, 0x24(t2)
        ram[ 35] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 36] = 32'h340C_00A5;  // ori   t4, zero, 0x00A5
        ram[ 37] = 32'hA10C_0005;  // sb    t4, 0x5(t0)
        ram[ 38] = 32'h340C_BEEF;  // ori   t4, zero, 0xBEEF
        ram[ 39] = 32'hA50C_000A;  // sh    t4, 0xA(t0)
        ram[ 40] = 32'h3C0C_1234;  // lui   t4, 0x1234
        ram[ 41] = 32'h358C_5678;  // ori   t4, t4, 0x5678
        ram[ 42] = 32'hAD0C_000C;  // sw    t4, 0xC(t0)
        ram[ 43] = 32'h8D0B_0000;  // lw    t3, 0x0(t0)
        ram[ 44] = 32'hAD4B_0028;  // sw    t3, 0x28(t2)
        ram[ 45] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 46] = 32'h8D0B_0004;  // lw    t3, 0x4(t0)
        ram[ 47] = 32'hAD4B_002C;  // sw    t3, 0x2C(t2)
        ram[ 48] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 49] = 32'h8D0B_0008;  // lw    t3, 0x8(t0)
        ram[ 50] = 32'hAD4B_0030;  // sw    t3, 0x30(t2)
        ram[ 51] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 52] = 32'h8D0B_000C;  // lw    t3, 0xC(t0)
        ram[ 53] = 32'hAD4B_0034;  // sw    t3, 0x34(t2)
        ram[ 54] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 55] = 32'h8D0B_0020;  // lw    t3, 0x20(t0)
        ram[ 56] = 32'hAD4B_0038;  // sw    t3, 0x38(t2)
        ram[ 57] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 58] = 32'h890B_0023;  // lwl   t3, 0x23(t0)
        ram[ 59] = 32'h990B_0020;  // lwr   t3, 0x20(t0)
        ram[ 60] = 32'hAD4B_003C;  // sw    t3, 0x3C(t2)
        ram[ 61] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 62] = 32'h3C0C_CAFE;  // lui   t4, 0xCAFE
        ram[ 63] = 32'h358C_F00D;  // ori   t4, t4, 0xF00D
        ram[ 64] = 32'hA90C_0021;  // swl   t4, 0x21(t0)
        ram[ 65] = 32'hB90C_0026;  // swr   t4, 0x26(t0)
        ram[ 66] = 32'h8D0B_0020;  // lw    t3, 0x20(t0)
        ram[ 67] = 32'hAD4B_0040;  // sw    t3, 0x40(t2)
        ram[ 68] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 69] = 32'h8D0B_0024;  // lw    t3, 0x24(t0)
        ram[ 70] = 32'hAD4B_0044;  // sw    t3, 0x44(t2)
        ram[ 71] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 72] = 32'h8D0B_0030;  // lw    t3, 0x30(t0)
        ram[ 73] = 32'hAD4B_0048;  // sw    t3, 0x48(t2)
        ram[ 74] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 75] = 32'h3C0C_0BAD;  // lui   t4, 0x0BAD
        ram[ 76] = 32'h358C_F00D;  // ori   t4, t4, 0xF00D
        ram[ 77] = 32'hAD2C_0030;  // sw    t4, 0x30(t1)
        ram[ 78] = 32'h8D0B_0030;  // lw    t3, 0x30(t0)
        ram[ 79] = 32'hAD4B_004C;  // sw    t3, 0x4C(t2)
        ram[ 80] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 81] = 32'h8D2B_0034;  // lw    t3, 0x34(t1)
        ram[ 82] = 32'hAD4B_0050;  // sw    t3, 0x50(t2)
        ram[ 83] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 84] = 32'hC10B_0040;  // ll    t3, 0x40(t0)
        ram[ 85] = 32'h256B_0001;  // addiu t3, t3, 1
        ram[ 86] = 32'hE10B_0040;  // sc    t3, 0x40(t0)
        ram[ 87] = 32'hAD4B_0054;  // sw    t3, 0x54(t2)
        ram[ 88] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 89] = 32'h8D0B_0040;  // lw    t3, 0x40(t0)
        ram[ 90] = 32'hAD4B_0058;  // sw    t3, 0x58(t2)
        ram[ 91] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 92] = 32'h8D0B_0050;  // lw    t3, 0x50(t0)
        ram[ 93] = 32'hAD4B_005C;  // sw    t3, 0x5C(t2)
        ram[ 94] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 95] = 32'hBD11_0050;  // cache 0x11, 0x50(t0)
        ram[ 96] = 32'h8D0B_0050;  // lw    t3, 0x50(t0)
        ram[ 97] = 32'hAD4B_0060;  // sw    t3, 0x60(t2)
        ram[ 98] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[ 99] = 32'h3C0D_8000;  // lui   t5, 0x8000
        ram[100] = 32'h35AD_1400;  // ori   t5, t5, 0x1400
        ram[101] = 32'h8DAB_0000;  // lw    t3, 0x0(t5)
        ram[102] = 32'hAD4B_0064;  // sw    t3, 0x64(t2)
        ram[103] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[104] = 32'h8D0B_0000;  // lw    t3, 0x0(t0)
        ram[105] = 32'hAD4B_0068;  // sw    t3, 0x68(t2)
        ram[106] = 32'h020B_8021;  // addu  s0, s0, t3
        ram[107] = 32'hAD50_006C;  // sw    s0, 0x6C(t2)
        ram[108] = 32'h0210_8021;  // addu  s0, s0, s0
        // End: two lines that jump to each other
        ram[112] = 32'h0800_0080;        // j     0x8000_0200
        ram[113] = 32'h0000_0000;        //  nop
        ram[128] = 32'h0800_0070;        // j     0x8000_01C0
        ram[129] = 32'h0000_0000;        //  nop
        // The core starts after the cache's 256-cycle reset sweep, so its loads can hit
        repeat (5) @(posedge clk);
        cache_rst_n <= 1'b1;
        repeat (300) @(posedge clk);
        rst_n <= 1'b1;
    end
endmodule

module dcache_core_tb;
    int h0, h1, h2, h3;
    dcache_core_env #(.DCACHE_EN(1'b1), .WAITS(0)) u_c0 (h0);
    dcache_core_env #(.DCACHE_EN(1'b0), .WAITS(0)) u_u0 (h1);
    dcache_core_env #(.DCACHE_EN(1'b1), .WAITS(2)) u_c2 (h2);
    dcache_core_env #(.DCACHE_EN(1'b0), .WAITS(2)) u_u2 (h3);

    int errors = 0;
    initial begin
        #80us;
        for (int r = 1; r < 32; r++) begin
            if (u_c0.u_core.u_registers.gpr[r] !== u_u0.u_core.u_registers.gpr[r] ||
                u_c2.u_core.u_registers.gpr[r] !== u_u0.u_core.u_registers.gpr[r] ||
                u_u2.u_core.u_registers.gpr[r] !== u_u0.u_core.u_registers.gpr[r]) begin
                $display("FAIL: gpr[%0d] cached %08h / %08h, uncached %08h / %08h", r,
                         u_c0.u_core.u_registers.gpr[r], u_c2.u_core.u_registers.gpr[r],
                         u_u0.u_core.u_registers.gpr[r], u_u2.u_core.u_registers.gpr[r]);
                errors++;
            end
        end
        for (int i = 0; i < 2048; i++) begin
            if (u_c0.ram[i] !== u_u0.ram[i] || u_c2.ram[i] !== u_u0.ram[i] || u_u2.ram[i] !== u_u0.ram[i]) begin
                if (errors < 20)
                    $display("FAIL: ram[0x%03h] cached %08h / %08h, uncached %08h / %08h", i * 4,
                             u_c0.ram[i], u_c2.ram[i], u_u0.ram[i], u_u2.ram[i]);
                errors++;
            end
        end
        // The program's last store is its running sum S, in result slot 27 (0x600 + 27*4),
        // after which it adds S to itself, so s0 = 2S
        if ((u_u0.ram[(32'h600 + 27 * 4) >> 2] << 1) !== u_u0.u_core.u_registers.gpr[16]) begin
            $display("FAIL: program did not finish (sum word %08h, s0 %08h)",
                     u_u0.ram[(32'h600 + 27 * 4) >> 2], u_u0.u_core.u_registers.gpr[16]);
            errors++;
        end
        if (h0 < 8 || h2 < 8) begin
            $display("FAIL: too few D-cache hits (%0d, %0d)", h0, h2);
            errors++;
        end
        $display("INFO: D-cache load hits %0d (0 waits), %0d (2 waits); s0 = %08h",
                 h0, h2, u_u0.u_core.u_registers.gpr[16]);
        if (errors == 0) $display("PASS: dcache_core_tb");
        else             $display("FAIL: dcache_core_tb (%0d differences)", errors);
        $finish;
    end
endmodule
`default_nettype wire
