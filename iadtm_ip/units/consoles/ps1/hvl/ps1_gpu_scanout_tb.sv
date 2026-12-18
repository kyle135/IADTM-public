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
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_gpu_scanout_tb;
    logic        clk = 1'b0, rst_n = 1'b0;
    logic [ 9:0] dx, dy;
    logic [ 7:0] mode;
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
    always_ff @(posedge clk) vdat <= vram(vaddr);

    ps1_gpu_scanout dut (
        .i_vclk ( clk ), .i_vrst_n ( rst_n ),
        .i_disp_x ( dx ), .i_disp_y ( dy ), .i_mode ( mode ), .i_display_off ( 1'b0 ),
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

    initial begin
        mode = 8'h01; dx = 10'd0; dy = 10'd0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        run("320 x 240 24-bit", 8'h11, 0, 0, 1, 320);
        run("320 x 240 24-bit at (1000, 500)", 8'h11, 1000, 500, 1, 320);    // wraps
        run("320 x 240 15-bit", 8'h01, 17, 3, 0, 320);
        run("640 x 240 15-bit", 8'h03, 5, 9, 0, 640);
        if (errors != 0) $fatal(1, "FAIL: ps1_gpu_scanout_tb: %0d errors", errors);
        $display("PASS: ps1_gpu_scanout_tb: 24-bit and 15-bit lines match VRAM");
        $finish;
    end
endmodule : ps1_gpu_scanout_tb
`default_nettype wire
