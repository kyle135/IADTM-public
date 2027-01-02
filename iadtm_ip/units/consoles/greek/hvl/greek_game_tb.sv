//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_game_tb.sv
//  Module:      greek_game_tb
//  Description:
//      Greek plays level 1, sw/charon/charon.c, from a DDR model (build/game/game.bin), started by the boot ROM. What it shows
//      and what it writes to the sample engine is held against the same program on a PC (sw/charon/charon_host.c), whose
//      pictures the models of both engines draw, dot for dot. Cases 14 and 15 are the end of a ride and the beginning of one, 16 the hospital bill, 0 and 17 the title, 18 an announcement, 22 to 24 the river, 25 the Ker, 26 the fare, 28 Lethe with its waves; 19 to
//      21 have people of four makers, drawn with other banks of the palette, and what the engine turns: splinters, and things that fly at the screen. A picture that takes the SH-2 too long is
//      shown twice: that is counted, not wrong. Also: no dot too late, no bus cycle to nowhere, nothing that the
//      AXI port doesn't allow.
//
//      The places are those of "make game_places": build/game/want_<case>.rgb and writes_<case>.txt.
//      +CASE=<n> does one only; +PROFILE=<file> writes where the SH-2 is, every 97 clocks from the first picture on.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module greek_game_tb;
    // Pictures to play unseen first, the room to begin in (0: as the game does; 256 times a gun; 65536 for a ride in its lift, 131072 for the hospital bill, 524288 for an announcement, 1048576 for the river, 2097152 the Ker, 4194304 the fare, 8388608 left standing), the pad, and pictures to look at. The Makefile has them too
    localparam int CASES = 66, PICTURES = 4;
    int           places [CASES][3] = '{'{0, 0, 0}, '{60, 9, 0}, '{40, 10, 0}, '{50, 26, 0}, '{40, 38, 0}, '{30, 0, 32'h8028}, '{70, 1053, 0}, '{50, 40, 0}, '{114, 1034, 0}, '{60, 42, 0},
                                    '{90, 2, 0}, '{60, 65548, 0}, '{190, 65538, 0}, '{250, 65548, 0}, '{309, 65548, 0}, '{0, 65538, 0}, '{330, 131073, 0}, '{700, 0, 0}, '{8, 524289, 0}, '{60, 15, 0},
                                    '{34, 10, 0}, '{46, 773, 0}, '{200, 1048577, 0}, '{330, 1048577, 32'h8080}, '{640, 1048577, 0}, '{90, 2097152, 1}, '{330, 4194304, 0}, '{108, 8388609, 0}, '{80, 536870922, 0}, '{100, 16777216, 0},
                                    '{260, 83886080, 0}, '{200, 150994944, 0}, '{200, 1291845632, 0}, '{170, 1291860992, 0}, '{130, 1291846656, 0}, '{420, 1048832, 0}, '{330, 1069824, 0}, '{300, 1089792, 0}, '{330, 1091328, 32'h8080}, '{130, 318767104, 1},
                                    '{115, 318767104, 5}, '{170, 285212672, 9}, '{120, 822083584, 1}, '{50, 0, 32'h8002}, '{60, 0, 32'h8100}, '{110, 32'h80000000, 0}, '{240, 32'h8c000000, 0}, '{250, 32'h8a000000, 0}, '{245, 32'h82000000, 0}, '{240, 32'h86001f00, 0},
                                    '{70, 32'h8e003f00, 0}, '{130, 32'h94000000, 1}, '{120, 13, 0}, '{100, 32'h08000000, 0}, '{420, 32'h08000000, 0}, '{60, 285212672, 32'hC002}, '{110, 385875968, 1}, '{145, 452984832, 5}, '{110, 452984832, 1}, '{110, 520093696, 1}, '{240, 32'h08000000, 0}, '{140, 32'h08000100, 0}, '{700, 1048577, 32'h8008}, '{20, 1048577, 0}, '{420, 1048832, 32'h8008}, '{1450, 1048832, 32'h8008}};    // From the 30th: the road, its boss, the river after it, and the road close to the houses, where most of what is behind them is seen; the last on Lethe; then the title with another choice, L on the title, held; and the makers' building, from its dock to its lift, with machines running and stopped, and with the gun; then the basement, the walkway twice, and the right stick; then the bridge and its yard, the diner, the house on fire, the last house; the walkway once more, the way back over it, both ends of the first ride, and the second ride by its temple and by its wheel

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
    logic [31:0]  pads = 32'd0;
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
        .o_underflow ( underflow ), .o_fault ( fault ), .o_pc ( pc ), .o_retire ( retire ), .i_pads ( pads ), .i_sticks ( 32'h9D63_0000 ));
    greek_ddr_model #(.BYTES(1 << 28)) u_ddr (             // All that the sprite engine sees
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

    // The triangle engine's lines, and when each set is complete
    int late, slowest, rides;
    always @(posedge clk) if (!rst_n) begin late = 0; slowest = 0; rides = 0; end
    else begin
        if (u_dut.u_triangles.i_frame_go && u_dut.u_triangles.o_bg_on) rides++;
        if (u_dut.u_triangles.w_drawn) begin
            if (u_dut.u_triangles.w_late) late++;
            if (int'(u_dut.u_triangles.w_clocks) > slowest) slowest = int'(u_dut.u_triangles.w_clocks);
        end
    end

    int  writes, log_file = 0;
    always @(posedge clk) if (rst_n) begin : SOUND
        int adr, dat;
        if (u_dut.u_samples.i_psel && u_dut.u_samples.i_penable && u_dut.u_samples.o_pready && u_dut.u_samples.i_pwrite && !$feof(log_file)) begin
            if ($fscanf(log_file, "%h %h", adr, dat) == 2) begin
                check({20'd0, u_dut.u_samples.i_paddr}, adr, "where a write to the sample engine goes");
                check(u_dut.u_samples.i_pwdata, dat, "a write to the sample engine");
                writes++;
            end
        end
    end : SOUND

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

    int    profile = 0, every = 0;
    string profile_name;
    always @(posedge clk) if (profile != 0 && shown >= 0) begin : PROFILE
        every++;
        if (every == 97) begin every = 0; $fwrite(profile, "%08x\n", pc); end
    end : PROFILE

    task automatic run(input int n);
        int f, got;
        rst_n <= 1'b0;
        repeat (100) @(posedge clk);                            // The DDR's last answers come in
        f = $fopen("build/game/game.bin", "rb");
        if (f == 0) begin $display("SIMULATION FAIL: no build/game/game.bin (make game)"); $finish; end
        got = $fread(u_ddr.mem, f); $fclose(f);
        for (int i = 0; i < 4; i++) begin u_ddr.mem[8 + i] = 8'(places[n][0] >> 8 * i); u_ddr.mem[12 + i] = 8'(places[n][1] >> 8 * i); end
        pads = places[n][2];
        f = $fopen($sformatf("build/game/want_%0d.rgb", n), "rb");
        if (f == 0) begin $display("SIMULATION FAIL: no build/game/want_%0d.rgb (make game_places)", n); $finish; end
        got = $fread(want, f); $fclose(f);
        check(got, PICTURES * 640 * 480 * 3, "bytes to compare with");
        if (log_file != 0) $fclose(log_file);
        log_file = $fopen($sformatf("build/game/writes_%0d.txt", n), "r");
        if (log_file == 0) begin $display("SIMULATION FAIL: no build/game/writes_%0d.txt", n); $finish; end
        writes = 0;
        rst_n <= 1'b1;
        @(posedge clk);
        fork
            wait (shown == PICTURES - 1);
            repeat (180_000_000) @(posedge clk);
        join_any
        disable fork;
        check(shown, PICTURES - 1, "the pictures came");
        check(32'(underflow), 0, "no dot too late");
        check(32'(fault), 0, "no bus cycle to nowhere");
        check(32'(writes > ((places[n][1] == 0) || (places[n][1] == 32'h08000000) || (places[n][1] == 32'h08000100) ? 12 : 40)), 1, "the program plays");    // The title's music and the walkway's wind are one loop on two voices
        check(32'(u_dut.u_samples.r_late || u_dut.u_samples.r_error), 0, "no sample too late, no error");
        check(late, 0, "lines that the triangle engine didn't finish");
        check(32'(rides > 0), 32'(places[n][1][16] || places[n][1][20] || places[n][1][24] || ((places[n][1] & ~32'h100) == 32'h08000000) || (places[n][1] == 0 && places[n][2][7:4] == 0)), "the triangle engine shows, or not");    // From the title X, Y, A and B start the hospital, which has no triangles
        check(m_errors, 0, "what the AXI port doesn't allow");
        $display("case %0d: %0d checks so far, %0d failed; %0d pictures shown again, %0d times one; clocks for a picture: %0d on average, %0d at most, of 1680000; %0d writes for the sound; %0d pictures until the first; a line of triangles %0d at most, of %0d",
                 n, checks, failed, again, late_most, t_n ? t_sum / t_n : 0, t_most, writes, blank, slowest, places[n][1][24] || places[n][1][31] || ((places[n][1] & ~32'h100) == 32'h08000000) ? 3200 : 6400);
    endtask

    initial begin : TEST
        int one;
        if ($value$plusargs("PROFILE=%s", profile_name)) profile = $fopen(profile_name, "w");
        if ($value$plusargs("CASE=%d", one)) run(one);
        else for (int i = 0; i < CASES; i++) run(i);
        if (failed == 0) $display("PASS: %0d checks", checks);
        else             $display("SIMULATION FAIL: %0d of %0d checks, PC %08x", failed, checks, pc);
        $finish;
    end : TEST
endmodule
`default_nettype wire
