// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// tg16_vce through its CPU port:
//  - control register and o_dot_div
//  - all 512 colors written (low then high, the address stepping on the high write) and
//    read back (the address stepping on the high read); the address registers read back
//  - a low write alone stores nothing
//  - the pixel path: each index's color, widened to 8 bits, two clocks later; black when
//    i_active was low
module tg16_vce_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    logic       acc = 1'b0, wr = 1'b0, active = 1'b0;
    logic [2:0] adr = 3'd0;
    logic [7:0] wdat = 8'h00;
    logic [8:0] pixel = 9'd0;
    wire  [7:0] rdat, red, green, blue;
    wire  [1:0] dot_div;
    int pass_count = 0, fail_count = 0;

    tg16_vce dut (.i_clk(clk), .i_rst_n(rst_n), .i_cpu_acc(acc), .i_cpu_wr(wr), .i_cpu_adr(adr),
                  .i_cpu_wdat(wdat), .o_cpu_rdat(rdat), .o_dot_div(dot_div), .i_pixel(pixel),
                  .i_active(active), .o_red(red), .o_green(green), .o_blue(blue));

    task automatic check(input string what, input bit ok, input string detail = "");
        if (ok) pass_count++;
        else begin fail_count++; if (fail_count < 20) $display("FAIL: %s %s", what, detail); end
    endtask
    task automatic port_wr(input logic [2:0] a, input logic [7:0] d);
        @(negedge clk); acc = 1'b1; wr = 1'b1; adr = a; wdat = d;
        @(negedge clk); acc = 1'b0; wr = 1'b0;
        @(negedge clk);
    endtask
    task automatic port_rd(input logic [2:0] a, output logic [7:0] d);
        @(negedge clk); acc = 1'b1; wr = 1'b0; adr = a; #1 d = rdat;
        @(negedge clk); acc = 1'b0;
        @(negedge clk);
    endtask
    function automatic logic [23:0] widen(input logic [8:0] c);
        return {c[5:3], c[5:3], c[5:4], c[8:6], c[8:6], c[8:7], c[2:0], c[2:0], c[2:1]};
    endfunction

    logic [8:0] colors [0:511];

    initial begin
        logic [7:0] lo, hi;
        int okc;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        for (int i = 0; i < 4; i++) begin
            port_wr(3'd0, 8'(i));
            port_rd(3'd0, lo);
            check($sformatf("control %0d", i), lo == 8'(i) && dot_div == 2'(i), $sformatf("%02h %0d", lo, dot_div));
        end
        port_wr(3'd0, 8'h00);
        // Colors
        for (int i = 0; i < 512; i++) colors[i] = 9'($urandom);
        port_wr(3'd2, 8'h00); port_wr(3'd3, 8'h00);
        for (int i = 0; i < 512; i++) begin
            port_wr(3'd4, colors[i][7:0]); port_wr(3'd5, {7'd0, colors[i][8]});
        end
        port_rd(3'd2, lo); port_rd(3'd3, hi);
        check("address wrapped to 0 after 512 writes", lo == 8'h00 && hi[0] == 1'b0, $sformatf("%02h %02h", hi, lo));
        port_wr(3'd2, 8'h00); port_wr(3'd3, 8'h00);
        okc = 0;
        for (int i = 0; i < 512; i++) begin
            port_rd(3'd4, lo); port_rd(3'd5, hi);
            if ({hi[0], lo} == colors[i] && hi[7:1] == 7'h7F) okc++;
        end
        check("512 colors read back", okc == 512, $sformatf("%0d", okc));
        port_wr(3'd2, 8'h34); port_wr(3'd3, 8'h01);
        port_rd(3'd2, lo); port_rd(3'd3, hi);
        check("address reads back", {hi[0], lo} == 9'h134, $sformatf("%0d%02h", hi[0], lo));
        port_wr(3'd4, 8'hAA);                             // Low write only
        port_rd(3'd4, lo); port_rd(3'd5, hi);
        check("a low write alone stores nothing", {hi[0], lo} == colors[9'h134], $sformatf("%03h", {hi[0], lo}));
        // Pixel path: index i at clock c, its color at c + 2
        okc = 0;
        @(negedge clk); active = 1'b1;
        for (int i = 0; i < 513; i++) begin             // Index in clock i, color in clock i + 2
            if (i < 512) pixel = 9'(i);
            @(posedge clk); #1;
            if (i >= 1 && {red, green, blue} == widen(colors[i - 1])) okc++;
            @(negedge clk);
        end
        check("pixel colors, two clocks after the index", okc == 512, $sformatf("%0d of 512", okc));
        pixel = 9'd5; active = 1'b0;
        repeat (3) @(posedge clk); #1;
        check("black outside the picture", {red, green, blue} == 24'h000000, $sformatf("%06h", {red, green, blue}));
        $display("tg16_vce_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_vce_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
