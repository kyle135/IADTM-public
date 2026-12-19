//---------------------------------------------------------------------------------------
// File Name: ps1_gpu_scanout_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: ps1_gpu_scanout's colour modes (make scanout_smoke)
//      VRAM is a model whose halfword at each address is a hash of the address. For
//      320 wide 24-bit (as films use), 320 wide 15-bit and 640 wide 15-bit, each with a
//      display start, every pixel of two visible lines must be the VRAM bytes the mode
//      puts there: 24-bit pixel n is bytes 3n, 3n+1, 3n+2 of the line (R, G, B), shown
//      two VGA pixels wide one VGA pixel late; 15-bit pixels are 5-bit channels widened.
//      Frame lock: a model of a game swaps two 224-line buffers (rows 32 and 256) 0.5 ms
//      (then, as late swaps, 0.5 to 8 ms) after each PS1 vblank and draws into the old one
//      0.5 ms after the swap (NTSC frames of 525.9 VGA lines, then 480i fields of 525.9
//      and 523.9), and its VRAM holds in every pixel whether its buffer is the one being
//      drawn. From a start with the two far apart, the lock must come within 240 frames;
//      then no visible pixel may come from the buffer being drawn or from outside the
//      buffer shown, all 224 lines must show, and frames must be 524-526 lines.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_gpu_scanout_tb;
    logic        clk = 1'b0, rst_n = 1'b0;
    logic [ 9:0] dx, dy;
    logic [ 7:0] mode;
    logic        bob = 1'b0, fld = 1'b0;
    logic [ 7:0] rows = 8'd240;
    logic        vblank = 1'b0;
    wire  [18:0] vaddr;
    logic [15:0] vdat;
    wire         hs, vs, de;
    wire  [ 7:0] r, g, b;

    always #20 clk = ~clk;

    function automatic logic [15:0] vram(input logic [18:0] a);
        logic [31:0] x;
        x = {13'd0, a} * 32'h9E37_79B1;
        return x[31:16] ^ x[15:0];
    endfunction
    // In the frame lock test a pixel is 1 in the buffer shown, 2 in the one being drawn
    // (the game swaps by its own clock, not the scan-out's) and 3 anywhere else
    bit          lock_test = 1'b0;
    bit          front = 1'b0;              // the buffer the game shows: rows 32 or 256
    int          since = 0;                 // clocks since the swap: the old one is whole for 0.5 ms
    always_ff @(posedge clk)
        if (!lock_test) vdat <= vram(vaddr);
        else if (vaddr[9:0] >= 10'd320 || vaddr[18:10] < 9'd32 || vaddr[18:10] >= 9'd480) vdat <= 16'd3;
        else vdat <= (((vaddr[18:10] >= 9'd256) == front) || since < 12500) ? 16'd1 : 16'd2;

    ps1_gpu_scanout dut (
        .i_vclk ( clk ), .i_vrst_n ( rst_n ),
        .i_disp_x ( dx ), .i_disp_y ( dy ), .i_mode ( mode ), .i_display_off ( 1'b0 ),
        .i_rows ( rows ), .i_vblank ( vblank ), .i_bob ( bob ), .i_field ( fld ),
        .o_vaddr ( vaddr ), .i_vdat ( vdat ), .i_vdat2 ( 16'd0 ),
        .o_lreq_stb ( ), .o_lreq_y ( ), .o_lreq_x ( ), .o_lreq_n ( ),
        .o_hsync_n ( hs ), .o_vsync_n ( vs ), .o_de ( de ), .o_r ( r ), .o_g ( g ), .o_b ( b ));

    int errors = 0;

    // The halfword at (x, y) of VRAM, wrapping as the scanout does
    function automatic logic [15:0] hw(input int x, input int y);
        return vram({9'(y), 10'(x)});
    endfunction
    function automatic logic [23:0] px15(input logic [15:0] h);
        return {h[14:10], h[14:12], h[9:5], h[9:7], h[4:0], h[4:2]};     // {B, G, R}
    endfunction
    function automatic logic [23:0] px24(input int n, input int x0, input int y);
        logic [31:0] w;
        int k;
        k = (3 * n) / 2;
        w = {hw(x0 + k + 1, y), hw(x0 + k, y)};
        return n[0] ? {w[31:24], w[23:16], w[15:8]} : {w[23:16], w[15:8], w[7:0]};
    endfunction

    // Check VGA line v (two lines a VRAM row in these modes)
    task automatic check_line(input string what, input int v, input bit is24, input int width);
        int col, n, y;
        logic [23:0] want;
        y = int'(dy) + v / 2;
        // to the start of line v's visible part
        while (!(dut.r_v == 10'(v) && dut.r_h == 10'd0)) @(posedge clk);
        do begin @(posedge clk); #1; end while (!de);      // the first visible column
        for (col = 0; col < 640; col++) begin
            if (width == 640)   want = px15(hw(int'(dx) + col, y));
            else if (!is24)     want = px15(hw(int'(dx) + col / 2, y));
            else if (col == 0)  want = 24'd0;
            else begin
                n = (col - 1) / 2;
                want = px24(n, int'(dx), y);
            end
            if ({b, g, r} !== want) begin
                if (errors < 10)
                    $display("FAIL: %s line %0d column %0d: %h, expected %h", what, v, col,
                             {b, g, r}, want);
                errors++;
            end
            @(posedge clk); #1;
        end
        if (de) begin
            $display("FAIL: %s line %0d: wider than 640", what, v);
            errors++;
        end
    endtask

    // Set the display registers, let a frame take them, then check two lines
    task automatic run(input string what, input logic [7:0] m, input int x, input int y,
                       input bit is24, input int width);
        mode = m; dx = 10'(x); dy = 10'(y);
        while (!(dut.r_v == 10'd479 && dut.r_h == 10'd799)) @(posedge clk);
        @(posedge clk);
        check_line(what, 10, is24, width);
        check_line(what, 301, is24, width);
    endtask

    // The PS1: a frame every <period> clocks (alternating in 480i), the swap 0.5 ms after
    int  period0 = 420711, period1 = 420711;
    int  ps_cnt = 0, flips = 0, swap_at = 12500;
    bit  late_swaps = 1'b0;
    bit  ps_odd = 1'b0;
    always @(posedge clk) if (lock_test) begin
        ps_cnt <= (ps_cnt == (ps_odd ? period1 : period0) - 1) ? 0 : ps_cnt + 1;
        if (ps_cnt == 0) begin vblank <= 1'b1; ps_odd <= !ps_odd; end
        since <= since + 1;
        if (ps_cnt == 0 && late_swaps)
            case ($urandom_range(4))
                0: swap_at <= 12500;
                1: swap_at <= 42500;                // 1.7 ms, as measured on the board
                2: swap_at <= $urandom_range(60000, 25000);
                default: swap_at <= $urandom_range(200000, 25000);
            endcase
        if (ps_cnt == swap_at) begin
            since <= 0;
            front <= !front;  dy <= front ? 10'd32 : 10'd256;  flips <= flips + 1;
        end
        if (ps_cnt == 36000) vblank <= 1'b0;
    end

    // Frames: lines, and what the visible pixels came from
    int  f_shown = 0, f_bad = 0, f_lines = 0, f_len = 0, lockf = 0;
    bit  de_q = 1'b0, vs_q = 1'b1;
    event frame;
    always @(posedge clk) begin
        if (lock_test && de) begin
            if (r == 8'h08) f_shown++;                          // 1: shown
            else if (r != 8'h00) f_bad++;                       // 2 or 3
        end
        if (dut.r_h == 10'd0) f_lines++;
        if (vs_q && !vs) begin f_len = f_lines; f_lines = 0; -> frame; end
        vs_q = vs;
    end

    task automatic lock(input string what, input int start, input int p0, input int p1);
        int n, good, lo, hi;
        while (!(dut.r_v == 10'd470 && dut.r_h == 10'd0)) @(posedge clk);
        ps_cnt = start;  period0 = p0;  period1 = p1;  ps_odd = 1'b0;
        mode = 8'h01;  dx = 10'd0;  rows = 8'd224;
        lock_test = 1'b1;
        n = 0;  good = 0;  lo = 9999;  hi = 0;
        // whole frames, from sync to sync
        while (good < 60 && n < 400) begin
            @frame;
            n++;
            if (f_bad == 0 && f_shown == 640 * 448 && f_len >= 524 && f_len <= 526) begin
                good++;
                if (f_len < lo) lo = f_len;
                if (f_len > hi) hi = f_len;
            end else begin
                if (good > 0 && n - good > 240) begin
                    $display("FAIL: %s frame %0d: %0d pixels of the wrong buffer, %0d shown, %0d lines",
                             what, n, f_bad, f_shown, f_len);
                    errors++;
                end
                good = 0;
            end
            f_bad = 0;  f_shown = 0;
        end
        $display("%s: locked after %0d frames, then %0d clean frames of %0d-%0d lines", what,
                 n - good, good, lo, hi);
        if (good < 60 || n - good > 240) begin
            errors++;
            $display("FAIL: %s: no lock within 240 frames", what);
        end
        lock_test = 1'b0;  vblank = 1'b0;  rows = 8'd240;
    endtask

    initial begin
        mode = 8'h01; dx = 10'd0; dy = 10'd0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        run("320 x 240 24-bit", 8'h11, 0, 0, 1, 320);
        run("320 x 240 24-bit at (1000, 500)", 8'h11, 1000, 500, 1, 320);    // wraps
        run("320 x 240 15-bit", 8'h01, 17, 3, 0, 320);
        run("640 x 240 15-bit", 8'h03, 5, 9, 0, 640);
        lock("frame lock, PS1 late", 420711 - 100000, 420711, 420711);
        lock("frame lock, PS1 early", 100000, 420711, 420711);
        lock("frame lock, 480i fields", 0, 420711, 419111);
        late_swaps = 1'b1;
        lock("late swaps", 0, 420711, 420711);
        if (errors != 0) $fatal(1, "FAIL: ps1_gpu_scanout_tb: %0d errors", errors);
        $display("PASS: ps1_gpu_scanout_tb: 24-bit and 15-bit lines match VRAM; buffer swaps stay in blanking");
        $finish;
    end
endmodule : ps1_gpu_scanout_tb
`default_nettype wire
