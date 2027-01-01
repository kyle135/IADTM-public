//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_pill_tb.sv
//  Module:      greek_pill_tb
//  Description:
//      Both engines together, from a DDR model, started by the boot ROM: sw/pill/pill.c turns pills behind a figure and in front of it, and
//      sw/corridor/corridor.c walks along a corridor with textures, so that both engines read the DDR at the same time. What Greek shows is held against
//      the same program on a PC and the reference models of both engines (sw/engines_host.c), dot for dot. The cases have the 3D at 320 x 240 and at 640 x 480, the sprites' lines once
//      and twice, the pill of glass and solid, and the 3D switched off, when the sprite engine's backdrop has to be there. Also: no line of the triangle
//      engine and no dot too late, no bus cycle to nowhere, nothing that the AXI port doesn't allow.
//
//      The places are those of "make pill_places" and "make corridor_places": build/pill/want_<case>.rgb, and the
//      corridor's from case 8 on; from case 14 on those of "make salesman_places",
//      the hero of Charon on show (sw/charon/salesman.c), all sprites, with a palette. +CASE=<n> does one only.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module greek_pill_tb;
    // The picture to begin with, and the program's options. The Makefile has them too
    localparam int PILLS = 8, CORRIDORS = 6, CASES = PILLS + CORRIDORS + 6, PICTURES = 3;
    int           places [CASES][2] = '{'{0, 0}, '{100, 0}, '{215, 1}, '{330, 2}, '{60, 3}, '{60, 4}, '{430, 0}, '{150, 8},
                                    '{0, 0}, '{210, 0}, '{700, 1}, '{1100, 2}, '{460, 3}, '{900, 4},
                                    '{319, 0}, '{741, 0}, '{1660, 0}, '{47, 769}, '{60, 907}, '{30, 612}};

    logic         clk = 1'b0, rst_n = 1'b0;
    wire          pix_ce, hs_n, vs_n, de, underflow, fault, retire;
    wire  [23:0]  rgb;
    wire  [31:0]  pc, araddr, awaddr;
    wire  [1:0]   arid, rid;
    wire          arvalid, arready, rlast, rvalid, rready, awvalid, awready, wvalid, wready, bvalid, bready;
    wire  [3:0]   arlen;
    wire  [63:0]  rdata, wdata;
    wire  [7:0]   wstrb;
    wire  [1:0]   rresp, bresp;
    int           m_errors, m_reads, m_writes;
    wire signed [15:0] left, right;
    wire          sound;
    always #5 clk = !clk;

    greek #( .HEX_FILE ( "sw/greek_scene.hex" ) ) u_dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .o_pix_ce ( pix_ce ), .o_hs_n ( hs_n ), .o_vs_n ( vs_n ), .o_de ( de ), .o_rgb ( rgb ),
        .o_left ( left ), .o_right ( right ), .o_sound ( sound ),
        .o_araddr ( araddr ), .o_arid ( arid ), .o_arlen ( arlen ), .o_arvalid ( arvalid ), .i_arready ( arready ),
        .i_rdata ( rdata ), .i_rid ( rid ), .i_rresp ( rresp ), .i_rlast ( rlast ), .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awvalid ( awvalid ), .i_awready ( awready ), .o_wdata ( wdata ), .o_wstrb ( wstrb ),
        .o_wvalid ( wvalid ), .i_wready ( wready ), .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ),
        .o_underflow ( underflow ), .o_fault ( fault ), .o_pc ( pc ), .o_retire ( retire ), .i_pads ( 32'd0 ), .i_sticks ( 32'd0 ));
    greek_ddr_model u_ddr (
        .i_clk ( clk ), .i_araddr ( araddr ), .i_arid ( arid ), .i_arlen ( arlen ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( rid ), .o_rresp ( rresp ), .o_rlast ( rlast ), .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awvalid ( awvalid ), .o_awready ( awready ), .i_wdata ( wdata ), .i_wstrb ( wstrb ),
        .i_wvalid ( wvalid ), .o_wready ( wready ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ),
        .o_errors ( m_errors ), .o_reads ( m_reads ), .o_writes ( m_writes ));

    int checks, failed;
    function automatic void check(input logic [31:0] got, input logic [31:0] want, input string what);
        checks++;
        if (got !== want) begin
            failed++;
            if (failed <= 20) $display("[FAIL] %s: got %08x, want %08x", what, got, want);
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // The display. Each picture is the one before once more, or the next one
    //-----------------------------------------------------------------------------------
    logic [7:0]  want [0:PICTURES*640*480*3-1];
    int          shown, again, x, y, off_now, off_next, late_most, late_run, blank;
    bit          de_before;

    function automatic logic [23:0] dot(input int n, input int at);
        if (n < 0) return 24'd0;
        return {want[(n * 640 * 480 + at) * 3], want[(n * 640 * 480 + at) * 3 + 1], want[(n * 640 * 480 + at) * 3 + 2]};
    endfunction

    always @(posedge clk) if (!rst_n) begin
        shown = -1; again = 0; x = 0; y = 0; off_now = 0; off_next = 0; de_before = 1'b0; late_run = 0; late_most = 0; blank = 0;
    end
    else if (pix_ce && shown < PICTURES - 1) begin : DISPLAY
        if (de) begin
            if (rgb !== dot(shown, y * 640 + x)) off_now++;
            if (rgb !== dot(shown + 1, y * 640 + x)) off_next++;
            x++;
        end
        else if (de_before) begin
            check(x, 640, "dots a line");
            x = 0;
            y++;
            if (y == 480) begin
                y = 0;
                checks += 640 * 480;
                if (off_next == 0) begin shown++; late_run = 0; end
                else if (shown < 0) blank++;                    // The program gets ready: nothing yet, and the wait below has an end
                else if (off_now == 0) begin again++; late_run++; if (late_run > late_most) late_most = late_run; end
                else begin
                    check(off_next, 0, $sformatf("dots that are wrong in picture %0d; as the one before it has", shown + 1));
                    shown++;
                end
                off_now = 0; off_next = 0;
            end
        end
        de_before = de;
    end : DISPLAY

    // The triangle engine's lines
    int late, slowest, drawn, rows, rows_most;
    always @(posedge clk) if (!rst_n) begin late = 0; slowest = 0; drawn = 0; rows = 0; rows_most = 0; end
    else begin
        if (u_dut.u_triangles.i_frame_go) begin if (rows > rows_most) rows_most = rows; rows = 0; end
        if (u_dut.u_triangles.w_fetch) rows++;
        if (u_dut.u_triangles.w_dot_valid) drawn++;
        if (u_dut.u_triangles.w_drawn) begin
            if (u_dut.u_triangles.w_late) late++;
            if (int'(u_dut.u_triangles.w_clocks) > slowest) slowest = int'(u_dut.u_triangles.w_clocks);
        end
    end

    // How long the SH-2 takes: from the engine having loaded a list to the next one being handed over
    longint t_loaded, t_took, t_most, t_sum;
    int     t_n;
    logic   irq_before;
    always @(posedge clk) begin : TIME
        irq_before <= u_dut.w_irq;
        if (!rst_n) begin t_loaded = 0; t_most = 0; t_sum = 0; t_n = 0; end
        else begin
            if (u_dut.w_irq && !irq_before && t_loaded == 0) t_loaded = $time / 10;
            if (u_dut.u_sprites.i_psel && u_dut.u_sprites.i_penable && u_dut.u_sprites.i_pwrite && u_dut.u_sprites.i_paddr == 12'h024 && t_loaded != 0) begin
                t_took = $time / 10 - t_loaded; t_loaded = 0; t_sum += t_took; t_n++;
                if (t_took > t_most) t_most = t_took;
            end
        end
    end : TIME

    task automatic run(input int n);
        int    f, got;
        string name;
        name = (n < PILLS) ? "pill" : (n < PILLS + CORRIDORS) ? "corridor" : "salesman";
        rst_n <= 1'b0;
        repeat (100) @(posedge clk);                            // The DDR's last answers come in
        f = $fopen({"build/", name, "/", name, ".bin"}, "rb");
        if (f == 0) begin $display("SIMULATION FAIL: no build/%s/%s.bin (make %s)", name, name, name); $finish; end
        got = $fread(u_ddr.mem, f); $fclose(f);
        for (int i = 0; i < 4; i++) begin u_ddr.mem[8 + i] = 8'(places[n][0] >> 8 * i); u_ddr.mem[12 + i] = 8'(places[n][1] >> 8 * i); end
        f = $fopen($sformatf("build/%s/want_%0d.rgb", name, (n < PILLS) ? n : (n < PILLS + CORRIDORS) ? n - PILLS : n - PILLS - CORRIDORS), "rb");
        if (f == 0) begin $display("SIMULATION FAIL: no pictures to compare with (make %s_places)", name); $finish; end
        got = $fread(want, f); $fclose(f);
        check(got, PICTURES * 640 * 480 * 3, "bytes to compare with");
        rst_n <= 1'b1;
        @(posedge clk);
        fork
            wait (shown == PICTURES - 1 || blank == 8);     // It has the first ready within one picture
            repeat (150_000_000) @(posedge clk);
        join_any
        disable fork;
        check(shown, PICTURES - 1, "the pictures came");
        check(32'(underflow), 0, "no dot too late");
        check(32'(fault), 0, "no bus cycle to nowhere");
        check(late, 0, "lines that the triangle engine didn't finish");
        check(32'(drawn > 0), 32'((n >= PILLS || places[n][1] != 4) && n < PILLS + CORRIDORS), "the triangle engine draws, or not");
        check(32'(rows_most > 0), 32'(n >= PILLS && n < PILLS + CORRIDORS), "textures are read, or not");
        check(m_errors, 0, "what the AXI port doesn't allow");
        $display("case %0d: %0d checks so far, %0d failed; %0d pictures shown again; clocks for a picture: %0d at most, of 1680000; for a line of triangles: %0d at most, of %0d; %0d rows of textures a picture at most; %0d pictures until the first",
                 n, checks, failed, again, t_most, slowest, places[n][1] % 2 ? 3200 : 6400, rows_most, blank);
    endtask

    initial begin : TEST
        int one;
        if ($value$plusargs("CASE=%d", one)) run(one);
        else for (int i = 0; i < CASES; i++) run(i);
        if (failed == 0) $display("PASS: %0d checks", checks);
        else             $display("SIMULATION FAIL: %0d of %0d checks, PC %08x", failed, checks, pc);
        $finish;
    end : TEST
endmodule
`default_nettype wire
