//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ps1_gpu_zedboard_tb.sv
//  Module:      ps1_gpu_zedboard_tb
//  Description:
//      Bench for the ZedBoard PS1 GPU demo (hdl/ps1_gpu_zedboard_top.sv) with the
//      behavioural clock model. Waits for the ROM to be played (LD1), lets two frames
//      go by so the scan-out has taken the new display registers, then writes the next
//      frame's 640 x 480 visible pixels (the 4-bit pins, as 3 hex digits RGB a line) to
//      +frame=<path> (default frame.hex). Checks the VGA timing on the way: 800 pixel
//      clocks a line with HSYNC low for 96, 525 lines a frame with VSYNC low for 2.
//      sw/ps1_gpu_scene.py --check compares the capture with the reference model.
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_gpu_zedboard_tb;

    logic        r_clk_100 = 1'b0;
    logic        r_btn_c   = 1'b1;
    wire  [7:0]  w_led;
    wire  [3:0]  w_r, w_g, w_b;
    wire         w_hs, w_vs;
    int          errors = 0;

    always #5 r_clk_100 = ~r_clk_100;

    ps1_gpu_zedboard_top dut (
        .i_clk_100 ( r_clk_100 ),
        .i_btn_c   ( r_btn_c   ),
        .o_led     ( w_led     ),
        .o_vga_r   ( w_r       ),
        .o_vga_g   ( w_g       ),
        .o_vga_b   ( w_b       ),
        .o_vga_hs  ( w_hs      ),
        .o_vga_vs  ( w_vs      ));

    wire w_clk = dut.w_clk;
    wire w_de  = dut.u_gpu.u_scanout.o_de;

    // VGA timing: count pixel clocks between HSYNC falls and lines between VSYNC falls
    int  h_cnt = 0, h_low = 0, lines = 0, v_low = 0, frames = 0;
    logic hs_q = 1'b1, vs_q = 1'b1;
    always @(negedge w_clk) begin
        h_cnt++;
        if (!w_hs) h_low++;
        if (hs_q && !w_hs) begin
            if (frames >= 1 && h_cnt != 800) begin
                errors++; $display("ERROR: line of %0d pixel clocks", h_cnt);
            end
            h_cnt = 0; lines++;
            if (!w_vs) v_low++;
        end
        if (w_hs && !hs_q) begin
            if (frames >= 1 && h_low != 96) begin
                errors++; $display("ERROR: HSYNC low for %0d", h_low);
            end
            h_low = 0;
        end
        if (vs_q && !w_vs) begin
            if (frames >= 2 && lines != 525) begin
                errors++; $display("ERROR: frame of %0d lines", lines);
            end
            if (frames >= 2 && v_low != 2) begin
                errors++; $display("ERROR: VSYNC low for %0d lines", v_low);
            end
            frames++; lines = 0; v_low = 0;
        end
        hs_q = w_hs; vs_q = w_vs;
    end

    string path;
    int    fd, n;
    initial begin
        if (!$value$plusargs("frame=%s", path)) path = "frame.hex";
        repeat (40) @(posedge r_clk_100);
        r_btn_c = 1'b0;
        fork
            wait (w_led[1]);
            begin
                #200ms; $display("FAIL: ps1_gpu_zedboard_tb: the ROM was never played"); $finish;
            end
        join_any
        disable fork;
        $display("ps1_gpu_zedboard_tb: ROM played at %0t, frame %0d", $time, frames);
        n = frames;
        wait (frames == n + 2);
        fd = $fopen(path, "w");
        n = 0;
        while (n < 640 * 480) begin
            @(negedge w_clk);
            if (w_de) begin
                $fdisplay(fd, "%h%h%h", w_r, w_g, w_b);
                n++;
            end
        end
        $fclose(fd);
        if (!w_led[7]) begin errors++; $display("ERROR: LD7 (locked) is off"); end
        if (errors == 0) $display("PASS: ps1_gpu_zedboard_tb: frame written to %s", path);
        else             $display("FAIL: ps1_gpu_zedboard_tb: %0d errors", errors);
        $finish;
    end

endmodule
`default_nettype wire
