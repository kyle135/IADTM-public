//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        apb_seven_segment_tb.sv
// Module:      apb_seven_segment_tb
// Description: Self-checking bench for apb_seven_segment (VER-042). CLK_HZ 4000 and
//              REFRESH_HZ 100 make each digit last 10 clocks. Checks:
//                T1 reset: VALUE and DP read 0;
//                T2 VALUE ($00) keeps bits 15:0 and DP ($04) bits 3:0 of a write;
//                   reads return them with the other bits 0;
//                T3 a write without PSEL, or in the setup phase (PENABLE low), or to
//                   another slave's select, changes nothing;
//                T4 an undefined address answers PSLVERR (read and write) and writes
//                   nothing; PREADY is always 1;
//                T5 the display scans digits 0,1,2,3 (DIG 1110,1101,1011,0111), each for
//                   10 clocks, and SEG shows each nibble's active-low segment pattern
//                   (checked against an independent table) with DP active-low;
//                T6 64 random VALUE/DP pairs, each checked over two full scans.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module apb_seven_segment_tb;

    localparam int A = 8;
    localparam int D = 32;
    localparam int O = 2;          // two selects on the bus; the DUT is index 1
    localparam int I = 1;
    localparam int CLK_HZ = 4000;
    localparam int REFRESH_HZ = 100;
    localparam int DIV = CLK_HZ / (REFRESH_HZ * 4);

    logic         clk = 1'b0;
    logic         rst_n;
    logic [A-1:0] paddr;
    logic [O-1:0] psel;
    logic         penable, pwrite;
    logic [D-1:0] pwdata;
    wire          pready, pslverr;
    wire  [D-1:0] prdata;
    wire  [3:0]   dig;
    wire  [7:0]   seg;

    int errors = 0;
    int checks = 0;

    always #5 clk = ~clk;

    apb_seven_segment #(.D(D), .A(A), .O(O), .I(I), .CLK_HZ(CLK_HZ), .REFRESH_HZ(REFRESH_HZ)) dut (
        .i_pclk(clk), .i_presetn(rst_n), .i_paddr(paddr), .i_pprot(3'b000), .i_pselx(psel),
        .i_penable(penable), .i_pwrite(pwrite), .i_pwdata(pwdata), .i_pstrb(4'hF),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr), .o_dig(dig), .o_seg(seg));

    // Active-low gfedcba for 0..F (independent of the RTL's table).
    function automatic logic [6:0] seg_of(input logic [3:0] n);
        logic [6:0] on;     // active-high segments, bit 0 = a
        case (n)
            4'h0: on = 7'h3F; 4'h1: on = 7'h06; 4'h2: on = 7'h5B; 4'h3: on = 7'h4F;
            4'h4: on = 7'h66; 4'h5: on = 7'h6D; 4'h6: on = 7'h7D; 4'h7: on = 7'h07;
            4'h8: on = 7'h7F; 4'h9: on = 7'h6F; 4'hA: on = 7'h77; 4'hB: on = 7'h7C;
            4'hC: on = 7'h39; 4'hD: on = 7'h5E; 4'hE: on = 7'h79; default: on = 7'h71;
        endcase
        return ~on;
    endfunction

    task automatic check(input string name, input logic cond);
        checks++;
        if (!cond) begin errors++; if (errors <= 20) $display("[FAIL] %s", name); end
    endtask

    // One APB transfer (setup then access); returns read data and PSLVERR.
    task automatic apb(input logic wr, input logic [A-1:0] a, input logic [D-1:0] wd,
                       input logic [O-1:0] sel, output logic [D-1:0] rd, output logic err);
        @(negedge clk);
        paddr = a; pwrite = wr; pwdata = wd; psel = sel; penable = 1'b0;
        @(negedge clk);
        penable = 1'b1;
        #1;
        check("PREADY is 1", pready === 1'b1);
        rd = prdata; err = pslverr;
        @(negedge clk);
        psel = '0; penable = 1'b0; pwrite = 1'b0;
    endtask

    logic [D-1:0] rd;
    logic         err;

    task automatic write_reg(input logic [A-1:0] a, input logic [D-1:0] wd);
        apb(1'b1, a, wd, 2'b10, rd, err);
    endtask
    task automatic read_reg(input logic [A-1:0] a, output logic [D-1:0] v);
        apb(1'b0, a, '0, 2'b10, v, err);
    endtask

    // Watch one full scan starting at the next digit 0 and check every clock.
    task automatic check_scan(input logic [15:0] v, input logic [3:0] dp, input string tag);
        logic [3:0] exp_dig;
        int bad;
        bad = 0;
        @(negedge clk);
        while (dig !== 4'b1110) @(negedge clk);
        // Back up to the first clock of digit 0: wait for it to change, then step through.
        while (dig === 4'b1110) @(negedge clk);
        while (dig !== 4'b1110) @(negedge clk);
        for (int d = 0; d < 4; d++) begin
            exp_dig = ~(4'b0001 << d);
            for (int c = 0; c < DIV; c++) begin
                if (dig !== exp_dig || seg !== {~dp[d], seg_of(v[4*d +: 4])}) bad++;
                @(negedge clk);
            end
        end
        check($sformatf("%s: scan of %h dp %b (%0d bad clocks)", tag, v, dp, bad), bad == 0);
    endtask

    initial begin
        rst_n = 1'b0; paddr = '0; psel = '0; penable = 0; pwrite = 0; pwdata = '0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // T1
        read_reg(8'h00, rd); check("T1 VALUE resets to 0", rd === 32'h0);
        read_reg(8'h04, rd); check("T1 DP resets to 0", rd === 32'h0);

        // T2
        write_reg(8'h00, 32'hDEAD_BEEF);
        read_reg(8'h00, rd); check($sformatf("T2 VALUE keeps 15:0 (%h)", rd), rd === 32'h0000_BEEF);
        write_reg(8'h04, 32'hFFFF_FFF5);
        read_reg(8'h04, rd); check($sformatf("T2 DP keeps 3:0 (%h)", rd), rd === 32'h0000_0005);

        // T3: writes that must not land
        @(negedge clk); paddr = 8'h00; pwrite = 1; pwdata = 32'h1234; psel = 2'b10; penable = 0;
        @(negedge clk); psel = '0; pwrite = 0;          // setup only, no access phase
        apb(1'b1, 8'h00, 32'h5678, 2'b00, rd, err);     // no select
        apb(1'b1, 8'h00, 32'h9ABC, 2'b01, rd, err);     // the other slave's select
        read_reg(8'h00, rd); check($sformatf("T3 VALUE unchanged (%h)", rd), rd === 32'h0000_BEEF);

        // T4: undefined address
        apb(1'b0, 8'h08, '0, 2'b10, rd, err); check("T4 read of $08 flags PSLVERR", err === 1'b1);
        apb(1'b1, 8'h3C, 32'hFFFF, 2'b10, rd, err); check("T4 write of $3C flags PSLVERR", err === 1'b1);
        apb(1'b0, 8'h00, '0, 2'b10, rd, err); check("T4 read of $00 has no PSLVERR", err === 1'b0 && rd === 32'h0000_BEEF);
        read_reg(8'h04, rd); check("T4 DP unchanged", rd === 32'h5);

        // T5: scan of every nibble value
        write_reg(8'h00, 32'h3210); write_reg(8'h04, 32'h0);
        check_scan(16'h3210, 4'b0000, "T5");
        write_reg(8'h00, 32'h7654); write_reg(8'h04, 32'hA);
        check_scan(16'h7654, 4'b1010, "T5");
        write_reg(8'h00, 32'hBA98); write_reg(8'h04, 32'h5);
        check_scan(16'hBA98, 4'b0101, "T5");
        write_reg(8'h00, 32'hFEDC); write_reg(8'h04, 32'hF);
        check_scan(16'hFEDC, 4'b1111, "T5");

        // T6: random values
        for (int n = 0; n < 64; n++) begin
            logic [15:0] v; logic [3:0] dp;
            v = $urandom(); dp = $urandom();
            write_reg(8'h00, {16'($urandom()), v});
            write_reg(8'h04, {28'($urandom()), dp});
            check_scan(v, dp, "T6");
            check_scan(v, dp, "T6");
        end

        $display("apb_seven_segment_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[apb_seven_segment_tb] SIMULATION PASS");
        else begin
            $display("[apb_seven_segment_tb] SIMULATION FAIL");
            $fatal(1, "apb_seven_segment_tb: %0d checks failed", errors);
        end
        $finish;
    end

    initial begin #50ms; $fatal(1, "apb_seven_segment_tb: timeout"); end

endmodule : apb_seven_segment_tb
`default_nettype wire
