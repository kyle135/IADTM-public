//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        pcie_only_tb.sv
//  Module:      pcie_only_tb
//  Description:
//      pcie_only_top with the board bench's stand-in for Xilinx's core, which plays the
//      root port: enumerate, then write and read the memory through each BAR with random
//      lengths and byte enables, and read the endpoint's status over JTAG USER1. It
//      checks the top and the TLP engine; the hard block itself is not in it.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module pcie_only_tb;
    logic clk100 = 1'b0, ref_clk = 1'b0, rst_n = 1'b0;
    initial forever #5.0 clk100 = ~clk100;
    initial begin #1.7; forever #5.0 ref_clk = ~ref_clk; end
    wire [7:0] led;
    wire txp, txn;
    pcie_only_top dut
    (   .i_clk_100 ( clk100 ), .i_rst_n ( rst_n ), .o_led ( led ), .i_pcie_clk_p ( ref_clk ),
        .i_pcie_clk_n ( ~ref_clk ), .i_pcie_rxp ( 1'b0 ), .i_pcie_rxn ( 1'b1 ),
        .o_pcie_txp ( txp ), .o_pcie_txn ( txn ));

    localparam logic [63:0] BASE [3] = '{64'hF000_0000, 64'hF010_0000, 64'h4_0000_0000};
    int errors = 0, checks = 0;
    logic [7:0] shadow [4096];
    function automatic void check(input bit ok, input string msg);
        checks++;
        if (!ok) begin errors++; $display("[FAIL] %s", msg); end
    endfunction

    initial begin
        logic [31:0] d [$], r [$];
        logic [1759:0] v;
        bit ok;
        int bar, ndw, off;
        logic [3:0] fbe, lbe;
        #200 rst_n = 1'b1;
        wait (!dut.u_pcie.u_ep.trn_lnk_up_n);
        check(dut.u_pcie.u_ep.cfg_rd(0) == 32'h0007_10EE, "vendor and device");
        dut.u_pcie.u_ep.cfg_wr(8'd3, 5'd0, 4, BASE[0][31:0]);
        dut.u_pcie.u_ep.cfg_wr(8'd3, 5'd0, 5, BASE[1][31:0]);
        dut.u_pcie.u_ep.cfg_wr(8'd3, 5'd0, 6, BASE[2][31:0]);
        dut.u_pcie.u_ep.cfg_wr(8'd3, 5'd0, 7, BASE[2][63:32]);
        dut.u_pcie.u_ep.cfg_wr(8'd3, 5'd0, 1, 32'h0000_0006);
        #2000;
        check(led[5:1] == 5'h1F && led[7:6] == 2'b00, $sformatf("LEDs %b after enumeration", led));
        // Fill, then random writes and reads.
        for (int a = 0; a < 4096; a += 128) begin
            d = {};
            for (int n = 0; n < 32; n++) begin
                d.push_back($urandom);
                for (int b = 0; b < 4; b++) shadow[a + 4*n + b] = d[n][8*b +: 8];
            end
            dut.u_pcie.u_ep.mem_wr(BASE[a[8:7] % 3] + a, d, 4'hF, 4'hF);
        end
        for (int t = 0; t < 600; t++) begin
            bar = $urandom_range(2); ndw = $urandom_range(8, 1);
            off = $urandom_range(1023 - ndw) * 4;
            if (t == 300) dut.u_pcie.u_ep.THROTTLE = 40;
            if ($urandom_range(1) == 0) begin
                fbe = (ndw == 1) ? 4'($urandom) : 4'hF << $urandom_range(3);
                lbe = (ndw == 1) ? 4'h0 : 4'hF >> $urandom_range(3);
                d = {};
                for (int n = 0; n < ndw; n++) begin
                    logic [3:0] be;
                    d.push_back($urandom);
                    be = (n == 0) ? fbe : (n == ndw - 1) ? lbe : 4'hF;
                    for (int b = 0; b < 4; b++) if (be[b]) shadow[off + 4*n + b] = d[n][8*b +: 8];
                end
                dut.u_pcie.u_ep.mem_wr(BASE[bar] + off, d, fbe, lbe);
            end
            else begin
                dut.u_pcie.u_ep.mem_rd(BASE[bar] + off, ndw, 4'hF, (ndw == 1) ? 4'h0 : 4'hF, r, ok);
                check(ok && r.size() == ndw, "completion");
                for (int n = 0; n < r.size(); n++)
                    check(r[n] == {shadow[off+4*n+3], shadow[off+4*n+2], shadow[off+4*n+1], shadow[off+4*n]},
                          $sformatf("BAR %0d offset %h: %h", bar, off + 4*n, r[n]));
            end
        end
        check(led[7:1] == 7'h7F, $sformatf("LEDs %b after traffic", led));
        // USER1
        bscan_sim_pkg::sel = 1; bscan_sim_pkg::capture = 1; #40 bscan_sim_pkg::drck = 1; #40 bscan_sim_pkg::drck = 0;
        bscan_sim_pkg::capture = 0; bscan_sim_pkg::shift = 1;
        for (int n = 0; n < 1760; n++) begin
            #40 v[n] = bscan_sim_pkg::tdo; bscan_sim_pkg::drck = 1; #40 bscan_sim_pkg::drck = 0;
        end
        check(v[512 +: 32] == "PCIE" && v[1656 +: 8] == 8'hE5 && v[1664+72 +: 8] == 8'hC2, "USER1 signatures");
        check(v[1536 +: 2] == 2'b11 && v[1544 +: 8] == 8'd3, "USER1 link and bus number");
        check(dut.u_pcie.u_ep.errors == 0, "PCIe model errors");
        if (errors == 0) $display("SIMULATION PASS: pcie_only_top, %0d checks", checks);
        else $display("SIMULATION FAIL: %0d of %0d checks", errors, checks);
        $finish;
    end
    initial begin #50ms $display("[TIMEOUT]"); $finish; end
endmodule
