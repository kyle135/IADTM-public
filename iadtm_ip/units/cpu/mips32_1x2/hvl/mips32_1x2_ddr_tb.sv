//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        mips32_1x2_ddr_tb.sv
// Module:      mips32_1x2_ddr_tb
// Description: DDR through kseg0 and kseg1 (BUG-094). Both cores run mips32_1x2_ddr_boot.S from
//              the boot ROM and share the caches. One memory, with wait states, stands behind both i_* and d_*, so
//              loads, stores and fetches must agree on the address.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module mips32_1x2_ddr_tb;

    localparam int WAITS = 3;

    bit cpu_clk = 1'b0, cpu_rst_n = 1'b0;
    always #5 cpu_clk = ~cpu_clk;

    // Port 0 = i_*, port 1 = d_*
    wire  [1:0]  w_sel, w_write;
    wire  [1:0]  w_trans [2];
    wire  [2:0]  w_size  [2];
    wire  [31:0] w_addr  [2];
    wire  [31:0] w_wdata [2];
    logic [31:0] r_rdata [2];
    logic [1:0]  r_ready = 2'b11;
    wire         p_HSEL, p_HWRITE;
    wire  [1:0]  p_HTRANS;
    wire  [31:0] p_HADDR, p_HWDATA;

    mips32_1x2 #( .BOOT_ROM_HEX_FILE ( "hvl/mips32_1x2_ddr_boot.hex" ) ) u_dut (
        .cpu_clk ( cpu_clk ), .cpu_rst_n ( cpu_rst_n ), .core_enable ( 2'b11 ),
        .i_HSEL ( w_sel[0] ), .i_HWRITE ( w_write[0] ), .i_HTRANS ( w_trans[0] ), .i_HSIZE ( w_size[0] ),
        .i_HPROT (), .i_HADDR ( w_addr[0] ), .i_HWDATA ( w_wdata[0] ),
        .i_HRDATA ( r_rdata[0] ), .i_HREADY ( r_ready[0] ),
        .d_HSEL ( w_sel[1] ), .d_HWRITE ( w_write[1] ), .d_HTRANS ( w_trans[1] ), .d_HSIZE ( w_size[1] ),
        .d_HADDR ( w_addr[1] ), .d_HWDATA ( w_wdata[1] ), .d_HRDATA ( r_rdata[1] ), .d_HREADY ( r_ready[1] ),
        .p_HSEL ( p_HSEL ), .p_HWRITE ( p_HWRITE ), .p_HTRANS ( p_HTRANS ), .p_HSIZE (),
        .p_HADDR ( p_HADDR ), .p_HWDATA ( p_HWDATA ), .p_HRDATA ( 32'h0 ), .p_HREADY ( 1'b1 ),
        .hw_irq ( '0 ), .nmi ( '0 ), .soft_reset ( '0 ), .dint ( '0 ),
        .ej_tck ( 1'b0 ), .ej_tms ( 1'b0 ), .ej_tdi ( 1'b0 ), .ej_trst_n ( 1'b0 ),
        .ej_tdo (), .ej_tdo_oe (), .ej_prrst (), .ej_perrst ()
    );

    // Memory by word address; a word never written reads as a marker
    logic [31:0] mem [logic [29:0]];
    int          outside = 0;                   // Accesses past the 256 MB window
    int          fetches = 0;
    int          cnt  [2];
    logic        wr   [2];
    logic [31:0] adr  [2];
    logic [2:0]  siz  [2];

    always @(posedge cpu_clk) begin
        for (int p = 0; p < 2; p++) begin
            if (!r_ready[p]) begin
                if (cnt[p] != 0) cnt[p]--;
                else begin
                    automatic logic [29:0] w    = adr[p][31:2];
                    automatic logic [31:0] word = mem.exists(w) ? mem[w] : 32'hBAD0_BAD0;
                    if (wr[p]) begin
                        for (int b = 0; b < 4; b++)
                            if (b >= int'(adr[p][1:0]) && b < int'(adr[p][1:0]) + (1 << siz[p]))
                                word[8*b +: 8] = w_wdata[p][8*b +: 8];
                        mem[w] = word;
                    end
                    r_rdata[p] <= word;
                    r_ready[p] <= 1'b1;
                end
            end else if (cpu_rst_n && w_sel[p] && w_trans[p][1]) begin
                wr[p] = w_write[p]; adr[p] = w_addr[p]; siz[p] = w_size[p]; cnt[p] = WAITS;
                r_ready[p] <= 1'b0;
                if (w_addr[p][31:28] != 4'h0) begin
                    outside++;
                    $display("[FAIL] port %0d access outside the DDR window: 0x%08h", p, w_addr[p]);
                end
                if (p == 0) fetches++;
            end
        end
    end

    // Results on the peripheral port
    logic        pend = 1'b0;
    logic [31:0] paddr;
    logic [31:0] result [5];
    int          n_result = 0;
    logic [31:0] core1_mismatches;
    bit          core1_done = 1'b0;
    always @(posedge cpu_clk) begin
        if (pend && paddr == 32'h1000_0000 + 32'(4 * n_result) && n_result < 5) begin
            result[n_result] = p_HWDATA;
            n_result++;
        end
        if (pend && paddr == 32'h1000_0100) begin
            core1_mismatches = p_HWDATA;
            core1_done = 1'b1;
        end
        pend  = p_HSEL && p_HTRANS[1] && p_HWRITE;
        paddr = p_HADDR;
    end

    int pass_count = 0, fail_count = 0;
    task automatic check(input string lbl, input logic [31:0] got, input logic [31:0] want);
        if (got === want) begin pass_count++; $display("[PASS] %s 0x%08h", lbl, got); end
        else begin fail_count++; $display("[FAIL] %s 0x%08h, expected 0x%08h", lbl, got, want); end
    endtask

    initial begin
        repeat (10) @(posedge cpu_clk);
        cpu_rst_n = 1'b1;
        for (int i = 0; i < 200000 && !(n_result == 5 && core1_done); i++) @(posedge cpu_clk);
        check("results", n_result, 5);
        check("kseg0 stores read through kseg1: mismatches", result[0], 32'd0);
        check("byte and halfword stores through kseg1",      result[1], 32'h5566_AA44);
        check("last word of the window",                     result[2], 32'h0DD2_0000);
        check("routine fetched through kseg0",               result[3], 32'hF37C_4ED0);
        check("routine fetched through kseg1",               result[4], 32'hF37C_4ED0);
        check("core 1 finished",                      32'(core1_done), 32'd1);
        check("core 1 mismatches",                    core1_mismatches, 32'd0);
        check("memory word 0 is physical 0",      mem.exists(30'h0) ? mem[30'h0] : 'x, 32'hC0DE_0000);
        check("memory word 63",                   mem.exists(30'h3F) ? mem[30'h3F] : 'x, 32'hC0DE_042F);
        check("last memory word",                 mem.exists(30'h3FF_FFFF) ? mem[30'h3FF_FFFF] : 'x, 32'h0DD2_0000);
        check("fetches reached the memory",       32'(fetches != 0), 32'd1);
        check("accesses outside the window",      outside, 0);
        $display("[mips32_1x2_ddr_tb] %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "[mips32_1x2_ddr_tb] SIMULATION FAIL");
        $display("[mips32_1x2_ddr_tb] PASS");
        $finish;
    end

endmodule
`default_nettype wire
