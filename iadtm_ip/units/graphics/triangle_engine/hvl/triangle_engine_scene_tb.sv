//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_scene_tb.sv
//  Module:      triangle_engine_scene_tb
//  Description:
//      The engine draws pictures of the scenes that triangle_engine_scenes.py makes, at Greek's pace: 640 x
//      480 at 60 Hz with 3,200 clocks a line, so 6,400 for each of its own. Every dot is the model's, and no line may be late. The memory
//      answers a read after +LATENCY=clocks (40).
//
//      +LISTS=dir (build/pictures)  +SAVE=dir writes each picture as a BMP file
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_scene_tb;
    import triangle_engine_model_pkg::*;
`include "triangle_engine_bench.svh"

    string              lists = "build/pictures", save = "";
    logic [1:0]         beat = '0;
    always @(posedge clk) begin : DISPLAY
        beat     <= beat + 2'd1;
        bg_ready <= (beat == 2'd0);             // A dot in four clocks
    end : DISPLAY

    task automatic frame(input bit seen);
        frame_go <= 1'b1;
        @(posedge clk);
        frame_go <= 1'b0;
        repeat (3199) @(posedge clk);
        save_picture = seen;
        for (int l = -2; l < 480; l++) begin
            line    <= 11'(l);
            line_go <= 1'b1;
            @(posedge clk);
            line_go <= 1'b0;
            repeat (3198) @(posedge clk);
            if (l >= 0) check(taken == 640, "dots shown on a line", 64'(taken), 640);
            @(posedge clk);
        end
    endtask

    task automatic scene(input string name, input int picture);
        int          n, lates_then;
        longint      start;
        logic [31:0] got;
        n = triangle_engine_scene({lists, "/", name, ".lst"}, picture);
        check(n > 0, {"no list for ", name}, 64'(n), 1);
        lates_then = lates;
        start  = $time;
        for (int i = 0; i < n; i++) put(16'(triangle_engine_scene_adr(i)), triangle_engine_scene_dat(i));
        do get(16'h0024, got); while (!got[1]);
        $display("%s, picture %0d: %0d triangles handed over, %0d kept; ready after %0d clocks", name, picture, triangle_engine_handed(), triangle_engine_kept(), ($time - start) / 10);
        frame(1'b1);
        frame_go <= 1'b1;
        @(posedge clk);
        frame_go <= 1'b0;
        @(posedge clk);
        get(16'h0064, got);
        $display("%s, picture %0d: busiest line %0d, %0d of 6400 clocks", name, picture, got[31:16], got[15:0]);
        get(16'h006C, got);
        $display("%s, picture %0d: %0d rows fetched", name, picture, got);
        check(lates == lates_then, "lines late", 64'(lates - lates_then), 0);
        if (save != "") check(triangle_engine_save($sformatf("%s/%s_%0d_rtl.bmp", save, name, picture), 640, 480) == 1, "a picture can't be saved", 0, 1);
    endtask

    initial begin : MAIN
        void'($value$plusargs("LISTS=%s", lists));
        void'($value$plusargs("SAVE=%s", save));
        void'($value$plusargs("LATENCY=%d", latency));
        triangle_engine_reset();
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (2) @(posedge clk);
        scene("pill", 20);
        scene("lift", 8);
        scene("lift", 100);
        scene("corridor", 40);
        if (errors == 0) $display("PASS: %0d checks", checks);
        else $display("FAIL: %0d of %0d checks", errors, checks);
        $finish;
    end : MAIN
endmodule : triangle_engine_scene_tb
`default_nettype wire
