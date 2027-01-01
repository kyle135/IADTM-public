//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_ddrtest_tb.sv
//  Module:      greek_ddrtest_tb
//  Description:
//      sw/ddrtest in all of Greek, which is reset in the middle of it RESETS times at random. The DDR model isn't reset,
//      as the Zynq's port isn't. After each reset the program has to run again, and what it says has to be true: wrong
//      words if, and only if, the reset came between a write's address and its data. At the end that is done on
//      purpose, both ways round. +RESETS=<n>. How many resets did it by themselves is printed, and isn't an error here.
//
//  Date:        2027-01-01
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module greek_ddrtest_tb;
    logic         clk = 1'b0, rst_n = 1'b0;
    wire          underflow, fault, retire;
    wire  [31:0]  pc, araddr, awaddr;
    wire  [1:0]   arid, rid, rresp, bresp;
    wire          arvalid, arready, rlast, rvalid, rready, awvalid, awready, wvalid, wready, bvalid, bready;
    wire  [3:0]   arlen;
    wire  [63:0]  rdata, wdata;
    wire  [7:0]   wstrb;
    int           m_errors, m_reads, m_writes;
    always #5 clk = !clk;

    greek #( .HEX_FILE ( "sw/greek_scene.hex" ) ) u_dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .o_pix_ce ( ), .o_hs_n ( ), .o_vs_n ( ), .o_de ( ), .o_rgb ( ), .o_left ( ), .o_right ( ), .o_sound ( ),
        .o_araddr ( araddr ), .o_arid ( arid ), .o_arlen ( arlen ), .o_arvalid ( arvalid ), .i_arready ( arready ),
        .i_rdata ( rdata ), .i_rid ( rid ), .i_rresp ( rresp ), .i_rlast ( rlast ), .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awvalid ( awvalid ), .i_awready ( awready ), .o_wdata ( wdata ), .o_wstrb ( wstrb ),
        .o_wvalid ( wvalid ), .i_wready ( wready ), .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ),
        .o_underflow ( underflow ), .o_fault ( fault ), .o_pc ( pc ), .o_retire ( retire ), .i_pads ( 32'd0 ), .i_sticks ( 32'd0 ));
    greek_ddr_model u_ddr (
        .i_clk ( clk ), .i_araddr ( araddr ), .i_arid ( arid ), .i_arlen ( arlen ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( rid ), .o_rresp ( rresp ), .o_rlast ( rlast ), .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awvalid ( awvalid ), .o_awready ( awready ), .i_wdata ( wdata ), .i_wstrb ( wstrb ),
        .i_wvalid ( wvalid ), .o_wready ( wready ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ),
        .o_errors ( m_errors ), .o_reads ( m_reads ), .o_writes ( m_writes ));

    int checks, failed, halves, resets = 10;
    function automatic void check(input bit right, input string what);
        checks++;
        if (!right) begin failed++; if (failed <= 20) $display("[FAIL] %s", what); end
    endfunction
    function automatic logic [31:0] result(input int n);
        return {u_ddr.mem['h80003 + 4 * n], u_ddr.mem['h80002 + 4 * n], u_ddr.mem['h80001 + 4 * n], u_ddr.mem['h80000 + 4 * n]};
    endfunction

    // Starts the program, lets it run for two rounds or until it finds something, and resets it after as many clocks more. half: what is left in the port
    task automatic go(input int more, input bit half, input string what);
        for (int i = 0; i < 28; i++) u_ddr.mem['h80000 + i] = 8'd0;                 // As the loader, which writes the whole file again
        @(posedge clk) rst_n <= 1'b1;
        for (int i = 0; i < 400_000 && !(result(1) >= 2 && result(0) == 32'h44445254 && result(6) == ~(result(1) ^ result(2))) && result(3) == 0 && !(half && i > 60_000); i++) @(posedge clk);
        if (!half) begin
            check(result(0) == 32'h44445254 && result(1) >= 2 && result(2) == 0 && result(6) == ~(result(1) ^ result(2)), $sformatf("%s: it runs without a wrong word; it says %08x, %0d rounds, %0d wrong", what, result(0), result(1), result(2)));
            check(!fault && !underflow, {what, ": no fault, no dot too late"});
        end
        else check(!(result(0) == 32'h44445254 && result(1) != 0 && result(2) == 0 && result(6) == ~(result(1) ^ result(2))), {what, ": half a write is left in the port, and it says that all is right"});
        repeat (more) @(posedge clk);
        rst_n <= 1'b0;
        repeat (200) @(posedge clk);                                                // The DDR's last answers come in
    endtask

    initial begin : TEST
        int f, got;
        void'($value$plusargs("RESETS=%d", resets));
        f = $fopen("build/ddrtest/ddrtest.bin", "rb");
        if (f == 0) begin $display("SIMULATION FAIL: no build/ddrtest/ddrtest.bin (make ddrtest)"); $finish; end
        got = $fread(u_ddr.mem, f); $fclose(f);
        repeat (100) @(posedge clk);
        for (int n = 0; n < resets; n++) begin
            bit half;
            half = u_ddr.aw != u_ddr.w;
            halves += int'(half);
            go($urandom_range(5000), half, $sformatf("reset %0d", n));
            if (half) begin u_ddr.aw = 0; u_ddr.w = 0; end                          // A new bitstream and a reset of all would do this
        end
        u_ddr.aw = 1; u_ddr.w = 0; u_ddr.waw = 'h3000000; go(10, 1'b1, "an address without its data");
        u_ddr.aw = 0; u_ddr.w = 1; u_ddr.wd = 64'h1234; u_ddr.ws = 8'hFF; go(10, 1'b1, "data without an address");
        $display("%0d of %0d resets at random left half a write in the port", halves, resets);
        if (failed == 0) $display("PASS: %0d checks", checks);
        else             $display("SIMULATION FAIL: %0d of %0d checks", failed, checks);
        $finish;
    end : TEST
endmodule
`default_nettype wire
