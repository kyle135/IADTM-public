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
//      +ROAD=n  only the first n pictures of the road.geo that is there, whoever wrote it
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
        if (n == 0) begin
            $display("FAIL: make the lists first, with make verilator_all or questa_all");
            $finish;
        end
        lates_then = lates;
        start  = $time;
        for (int i = 0; i < n; i++) put(16'(triangle_engine_scene_adr(i)), triangle_engine_scene_dat(i));
        do get(16'h0024, got); while (!got[1]);
        $display("%s, picture %0d: %0d triangles handed over, %0d kept; ready after %0d clocks", name, picture, triangle_engine_handed(), triangle_engine_kept(), ($time - start) / 10);
        see(name, picture, lates_then);
    endtask

    task automatic see(input string name, input int picture, input int lates_then);
        logic [31:0] got;
        frame(1'b1);
        frame_go <= 1'b1;
        @(posedge clk);
        frame_go <= 1'b0;
        @(posedge clk);
        get(16'h0064, got);
        $display("%s, picture %0d: busiest line %0d, %0d of %0d clocks", name, picture, got[31:16], got[15:0], dut.w_double ? 6400 : 3200);
        get(16'h006C, got);
        $display("%s, picture %0d: %0d rows fetched", name, picture, got);
        check(lates == lates_then, "lines late", 64'(lates - lates_then), 0);
        if (save != "") check(triangle_engine_save($sformatf("%s/%s_%0d_rtl.bmp", save, name, picture), 640, 480) == 1, "a picture can't be saved", 0, 1);
    endtask

    // The road, as a program with the geometry unit writes it. It cuts what is handed back to it
    task automatic road(input int picture);
        int          n, m, lates_then, runs, words;
        longint      start, waited, busy;
        logic [31:0] got, adr, dat, spare, list;
        n = triangle_engine_program({lists, "/road.geo"}, picture);
        check(n > 0, "no writes for the road", 64'(n), 1);
        if (n == 0) begin
            $display("FAIL: make the lists first, with make verilator_all or questa_all");
            $finish;
        end
        lates_then = lates;
        spare  = 32'd2047;
        runs   = corners;
        list   = 0;
        waited = 0;
        words  = 0;
        start  = 0;
        for (int i = 0; i < n; i++) begin
            adr = triangle_engine_scene_adr(i);
            dat = triangle_engine_scene_dat(i);
            if ((adr == 32'h7C) && (start == 0)) start = $time;
            if (adr == 32'hFFFF_FFFC) spare = dat;
            else if (adr == 32'hFFFF_FFFD) begin
                busy = $time;
                do get(16'h0024, got); while (got[3]);
                waited += ($time - busy) / 10;
                get(16'h0080, got);
                check(got == triangle_engine_cut(0), "CUT_STAT", 64'(got), 64'(triangle_engine_cut(0)));
                list += got;
                m = triangle_engine_cutter(spare);
                while (triangle_engine_cut(0) != 0) begin
                    get(16'h0084, got);
                    check(got == triangle_engine_cut(1), "CUT_A", 64'(got), 64'(triangle_engine_cut(1)));
                    get(16'h0088, got);
                    check(got == triangle_engine_cut(2), "CUT_B", 64'(got), 64'(triangle_engine_cut(2)));
                    void'(triangle_engine_cut(3));
                end
                for (int k = 0; k < m; k++) put(16'(triangle_engine_piece_adr(k)), triangle_engine_piece_dat(k));
                spare = triangle_engine_spare();
            end
            else put(16'(adr), dat);
            words++;
        end
        do get(16'h0024, got); while (!got[1]);
        check(triangle_engine_to_come() == 0, "corners or triangles not done", 64'(triangle_engine_to_come()), 0);
        $display("road, picture %0d: %0d corners turned, %0d triangles handed over, %0d outside, %0d to be cut, %0d kept; %0d clocks waited for the lists; ready %0d clocks after the first RUN",
                 picture, corners - runs, triangle_engine_handed(), triangle_engine_outside(), list, triangle_engine_kept(), waited, ($time - start) / 10);
        see("road", picture, lates_then);
    endtask

    int only;
    initial begin : MAIN
        void'($value$plusargs("LISTS=%s", lists));
        void'($value$plusargs("SAVE=%s", save));
        void'($value$plusargs("LATENCY=%d", latency));
        triangle_engine_reset();
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (2) @(posedge clk);
        if ($value$plusargs("ROAD=%d", only)) for (int i = 0; i < only; i++) road(i);
        else begin
        scene("pill", 20);
        scene("lift", 8);
        scene("lift", 100);
        scene("corridor", 40);
        road(0);
        road(60);
        road(120);
        road(170);
        end
        $display("%0d lines without a wait took %0d clocks, the model counts %0d; at most %0d more on one", free_lines, took, expected, excess);
        check(excess <= 40, "clocks of a line over what the model counts", 64'(excess), 40);
        if (errors == 0) $display("PASS: %0d checks", checks);
        else $display("FAIL: %0d of %0d checks", errors, checks);
        $finish;
    end : MAIN
endmodule : triangle_engine_scene_tb
`default_nettype wire
