// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Bench for s32x_mix: every input at random in every clock, against the manual's rule
//  (3.2.3 and 3.3, Priority) written out case by case. Named checks:
//    colour    the side that shows, and its colour, for all cases of dot, PRI, through
//              bit and backdrop
//    timing    syncs, picture area, pixel clock and width, 3 clocks after md's
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_mix_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #9.312 clk = ~clk;

    logic        pix = 0, hs = 1, vs = 1, de = 0, h40 = 1, bd = 1, last = 0, on = 0, pri = 0;
    logic [11:0] rgb = 0;
    logic [15:0] dot = 0;
    logic        o_pix, o_hs, o_vs, o_de, o_h40;
    logic [ 4:0] r, g, b;
    s32x_mix dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_pix_ce ( pix ), .i_hsync_n ( hs ), .i_vsync_n ( vs ), .i_de ( de ),
        .i_h40 ( h40 ), .i_rgb ( rgb ), .i_bd ( bd ), .i_last ( last ), .i_on ( on ), .i_pri ( pri ), .i_dot ( dot ),
        .o_pix_ce ( o_pix ), .o_hsync_n ( o_hs ), .o_vsync_n ( o_vs ), .o_de ( o_de ), .o_h40 ( o_h40 ),
        .o_r ( r ), .o_g ( g ), .o_b ( b ) );

    int failures = 0, n_case [16];
    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 20) $display("[s32x_mix_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    typedef struct { bit pix, hs, vs, de, h40, bd; bit [11:0] rgb; } md_t;
    md_t q [$];

    initial begin : MAIN
        repeat (4) @(posedge clk);
        #1 rst_n = 1;
        for (int i = 0; i < 200000; i++) begin
            md_t m;
            int  front;                         // 1: the 32X shows
            bit [4:0] wr, wg, wb;
            #1;
            {pix, hs, vs, de, h40, bd, last, on, pri} = 9'($urandom());
            rgb = 12'($urandom()); dot = 16'($urandom());
            q.push_back('{pix, hs, vs, de, h40, bd, rgb});
            @(posedge clk);
            #1;
            if (q.size() < 3) continue;
            m = q.pop_front();                  // md's, two clocks before the dot
            case ({on, m.bd, pri, dot[15]})
                4'b0000, 4'b0001, 4'b0010, 4'b0011, 4'b0100, 4'b0101, 4'b0110, 4'b0111: front = 0;
                4'b1100, 4'b1101, 4'b1110, 4'b1111: front = 1; // Color 0: behind, the 32X
                4'b1000: front = 0;             // The Mega Drive has priority
                4'b1001: front = 1;             // ... this dot the other way round
                4'b1010: front = 1;             // The 32X has it
                default: front = 0;
            endcase
            n_case[{on, m.bd, pri, dot[15]}]++;
            wr = (front == 1) ? 5'(dot % 32)          : 5'(int'(m.rgb[11:8]) * 2 + int'(m.rgb[11:8]) / 8);
            wg = (front == 1) ? 5'((dot / 32) % 32)   : 5'(int'(m.rgb[ 7:4]) * 2 + int'(m.rgb[ 7:4]) / 8);
            wb = (front == 1) ? 5'((dot / 1024) % 32) : 5'(int'(m.rgb[ 3:0]) * 2 + int'(m.rgb[ 3:0]) / 8);
            check({r, g, b} === {wr, wg, wb}, "colour", $sformatf("dot %0d, backdrop %0d, PRI %0d, through %0d: %0d %0d %0d, want %0d %0d %0d",
                  on, m.bd, pri, dot[15], r, g, b, wr, wg, wb));
            check({o_hs, o_vs, o_de} === {m.hs, m.vs, m.de} && o_pix === (on ? last : m.pix) && o_h40 === (on ? 1'b1 : m.h40),
                  "timing", "a timing output");
        end
        for (int i = 0; i < 16; i++) check(n_case[i] > 5000, "colour", $sformatf("case %0d only %0d times", i, n_case[i]));
        if (failures != 0) $fatal(1, "[s32x_mix_tb] FAIL: %0d check(s) failed", failures);
        $display("[s32x_mix_tb] PASS: colour, timing");
        $finish;
    end : MAIN
endmodule : s32x_mix_tb
`default_nettype wire
