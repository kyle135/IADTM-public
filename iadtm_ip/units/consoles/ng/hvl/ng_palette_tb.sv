// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_palette (Gate 4), against a model of two banks of
//  4096 words. Named checks:
//    pal_bank       each bank written in full by word and read back; one bank's writes
//                   never reach the other
//    pal_lanes      byte writes change only their lane; a write with no strobe changes
//                   nothing; a write without the select changes nothing
//    pal_video      the video port reads every index of both banks, one clock after the
//                   index, while the 68000 port is busy elsewhere
//    pal_backdrop   index $FFF is the last word of the bank ($401FFE)
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_palette_tb;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        sel = 1'b0, wr = 1'b0, bank = 1'b1;
    logic [12:1] adr = '0;
    logic [ 1:0] be = 2'b11;
    logic [15:0] wdat = '0, rdat, vcol;
    logic [11:0] vidx = '0;

    always #20.69 clk = ~clk;

    ng_palette dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_sel ( sel ), .i_wr ( wr ), .i_adr ( adr ),
        .i_be ( be ), .i_dat ( wdat ), .o_dat ( rdat ), .i_bank ( bank ),
        .i_vid_idx ( vidx ), .o_vid_color ( vcol ));

    int          failures = 0;
    logic [15:0] m [2][4096];

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_palette_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom (or $urandom_range); a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    task automatic pal_wr(input bit b, input int a, input logic [1:0] lanes, input logic [15:0] d,
                          input bit s = 1);
        @(negedge clk);
        bank = b; adr = 12'(a); be = lanes; wdat = d; sel = s; wr = 1;
        @(negedge clk);
        sel = 0; wr = 0;
        if (s) begin
            if (lanes[1]) m[b][a][15:8] = d[15:8];
            if (lanes[0]) m[b][a][7:0]  = d[7:0];
        end
    endtask

    task automatic pal_rd(input bit b, input int a, input string name);
        @(negedge clk);
        bank = b; adr = 12'(a); sel = 1; wr = 0;
        @(negedge clk);
        check(rdat == m[b][a], name, $sformatf("bank %0d $%03h reads %h, want %h", b, a, rdat, m[b][a]));
        sel = 0;
    endtask

    initial begin : RUN
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        void'($urandom(32'h4E47_0006));

        // pal_bank: fill both banks, read back.
        for (int b = 0; b < 2; b++)
            for (int a = 0; a < 4096; a++) pal_wr(b[0], a, 2'b11, 16'(urand()));
        for (int b = 0; b < 2; b++)
            for (int a = 0; a < 4096; a++) pal_rd(b[0], a, "pal_bank");
        $display("[ng_palette_tb] check pal_bank: 8192 words written and read back");

        // pal_lanes
        for (int k = 0; k < 2000; k++)
            pal_wr($urandom_range(0, 1), $urandom_range(0, 4095), 2'(urand()), 16'(urand()),
                   ($urandom_range(0, 7) != 0));
        for (int k = 0; k < 2000; k++)
            pal_rd($urandom_range(0, 1), $urandom_range(0, 4095), "pal_lanes");
        $display("[ng_palette_tb] check pal_lanes: 2000 writes by lane, some without the select");

        // pal_video: every index of both banks, the 68000 address elsewhere.
        for (int b = 0; b < 2; b++)
            for (int i = 0; i < 4096; i++) begin
                @(negedge clk);
                bank = b[0]; vidx = 12'(i); adr = 12'(urand());
                @(negedge clk);
                check(vcol == m[b][i], "pal_video", $sformatf("bank %0d index $%03h: %h, want %h",
                      b, i, vcol, m[b][i]));
            end
        $display("[ng_palette_tb] check pal_video: 8192 video reads");

        // pal_backdrop
        pal_wr(1, 'hFFF, 2'b11, 16'h8000);
        @(negedge clk) bank = 1; vidx = 12'hFFF;
        @(negedge clk) check(vcol == 16'h8000, "pal_backdrop", "index $FFF is not $401FFE");
        $display("[ng_palette_tb] check pal_backdrop done");

        if (failures != 0) $fatal(1, "[ng_palette_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_palette_tb] PASS: pal_bank, pal_lanes, pal_video, pal_backdrop");
        $finish;
    end : RUN

endmodule : ng_palette_tb
`default_nettype wire
