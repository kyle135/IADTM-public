//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_tb.sv
//  Module:      greek_tb
//  Description:
//      Greek runs sw/greek_demo.c, and every pixel of three pictures is held against what
//      the program should show, by a rule of the bench's own. The pictures' numbers have to
//      follow one another, so the program has to have its next list ready each time. Also
//      checked: the length of lines and frames, no dot too late, no bus cycle to nowhere.
//
//      +PICTURE=<name> writes each picture to <name><n>.ppm.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module greek_tb;
    localparam int PICTURES = 3;

    logic         clk = 1'b0;
    logic         rst_n = 1'b0;
    wire          pix_ce, hs_n, vs_n, de, underflow, fault, retire;
    wire  [23:0]  rgb;
    wire  [31:0]  pc;
    wire          ddr_ar, ddr_aw;

    always #5 clk = !clk;

    greek #( .HEX_FILE ( "sw/greek_demo.hex" ) ) u_dut (
        .i_clk       ( clk       ), .i_rst_n ( rst_n ),
        .o_pix_ce    ( pix_ce    ), .o_hs_n  ( hs_n  ), .o_vs_n ( vs_n ), .o_de ( de ), .o_rgb ( rgb ),
        .o_araddr ( ), .o_arid ( ), .o_arlen ( ), .o_arvalid ( ddr_ar ), .i_arready ( 1'b0 ), .i_rdata ( 64'd0 ),    // No DDR
        .i_rid ( 2'd0 ), .i_rresp ( 2'b00 ), .i_rlast ( 1'b0 ), .i_rvalid ( 1'b0 ), .o_rready ( ), .o_awaddr ( ),
        .o_awvalid ( ddr_aw ), .i_awready ( 1'b0 ), .o_wdata ( ), .o_wstrb ( ), .o_wvalid ( ), .i_wready ( 1'b0 ),
        .i_bresp ( 2'b00 ), .i_bvalid ( 1'b0 ), .o_bready ( ),
        .o_underflow ( underflow ), .o_fault ( fault ), .o_pc   ( pc   ), .o_retire ( retire ), .i_pads ( 32'd0 ), .i_sticks ( 32'd0 ));

    //-----------------------------------------------------------------------------------
    // Checks
    //-----------------------------------------------------------------------------------
    int checks, failed;
    function automatic void check(input logic [31:0] got, input logic [31:0] want, input string what);
        checks++;
        if (got !== want) begin
            failed++;
            if (failed <= 20) $display("[FAIL] %s: got %08x, want %08x", what, got, want);
        end
    endfunction

    // One dot of picture n, from the comment at the top of sw/greek_demo.c
    function automatic bit inside_box(input int x, input int y, input int bx, input int by, input int w, input int h);
        return x >= bx && x < bx + w && y >= by && y < by + h;
    endfunction
    function automatic logic [23:0] wanted(input int n, input int x, input int y);
        logic [23:0] below;
        int          i;
        below = 24'h203040;
        if (inside_box(x, y, 500 - 8 * n, 300, 64, 64)) below = 24'hFF0000;
        if (inside_box(x, y, 300, 200 + 2 * n, 16, 8)) begin
            i = 1 + (x - 300) + 16 * (y - 200 - 2 * n);
            below = {8'((i * 7) & 255), 8'(255 - i), 8'(i)};
        end
        if (inside_box(x, y, 100 + 4 * n, 50, 32, 32))
            below = {8'(((x - 100 - 4 * n) / 4) * 32), 8'(((y - 50) / 4) * 32), 8'h80};
        if (inside_box(x, y, 440, 320, 100, 20)) begin      // Half of what is below, and half of green
            for (int c = 0; c < 3; c++) begin
                i = (int'(below[8*c +: 8]) * 128 + 128) / 256 + (c == 1 ? 128 : 0);
                below[8*c +: 8] = i > 255 ? 8'hFF : 8'(i);
            end
        end
        return below;
    endfunction

    //-----------------------------------------------------------------------------------
    // The display
    //-----------------------------------------------------------------------------------
    int     picture;                            // 0 is the one before the program's first
    int     x, y, h_count, v_count, retired, file;
    bit     hs_before = 1'b1, vs_before = 1'b1, de_before, synced_h, synced_v, done;
    string  name;

    initial begin
        if (!$value$plusargs("PICTURE=%s", name)) name = "";
        picture = -1;
        repeat (20) @(posedge clk);
        rst_n <= 1'b1;
    end

    always @(posedge clk) if (rst_n && retire) retired++;

    always @(posedge clk) if (rst_n && pix_ce && !done) begin : DISPLAY
        h_count++;
        if (hs_before && !hs_n) begin
            if (synced_h) check(h_count, 800, "pixels a line");
            synced_h = 1'b1;
            h_count  = 0;
            v_count++;
        end
        if (vs_before && !vs_n) begin
            if (synced_v) check(v_count, 525, "lines a frame");
            synced_v = 1'b1;
            v_count  = 0;
        end
        if (de) begin
            if (x == 0 && y == 0) begin
                picture++;
                if (name != "" && picture > 0) begin
                    file = $fopen($sformatf("%s%0d.ppm", name, picture - 1), "w");
                    $fwrite(file, "P3\n640 480\n255\n");
                end
            end
            if (picture > 0) begin
                check({8'd0, rgb}, {8'd0, wanted(picture - 1, x, y)}, $sformatf("picture %0d, dot (%0d, %0d)", picture - 1, x, y));
                if (name != "") $fwrite(file, "%0d %0d %0d\n", rgb[23:16], rgb[15:8], rgb[7:0]);
            end
            x++;
        end
        else begin
            check({8'd0, rgb}, 0, "black outside the picture");
            if (de_before) begin
                check(x, 640, "dots a line");
                x = 0;
                y++;
                if (y == 480) begin
                    y = 0;
                    if (name != "" && picture > 0) $fclose(file);
                    $display("picture %0d is over, %0d instructions so far", picture, retired);
                    if (picture == PICTURES) done = 1'b1;
                end
            end
        end
        de_before = de;
        hs_before = hs_n;
        vs_before = vs_n;
    end : DISPLAY

    initial begin : TEST
        fork
            wait (done);
            repeat (10_000_000) @(posedge clk);
        join_any
        check(32'(done), 1, "the pictures came");
        check(32'(underflow), 0, "no dot too late");
        check(32'(fault), 0, "no bus cycle to nowhere");
        check({30'd0, ddr_ar, ddr_aw}, 0, "nothing asked of the DDR");
        if (failed == 0) $display("PASS: %0d checks, %0d pictures", checks, picture);
        else             $display("SIMULATION FAIL: %0d of %0d checks, PC %08x", failed, checks, pc);
        $finish;
    end : TEST
endmodule : greek_tb
`default_nettype wire
