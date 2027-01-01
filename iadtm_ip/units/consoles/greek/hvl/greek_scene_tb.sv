//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_scene_tb.sv
//  Module:      greek_scene_tb
//  Description:
//      Greek runs sw/greek_scene.c with a recorded scene in a DDR model (build/scene/scene.bin). It begins
//      at four places of the street, at 320 x 240 and at 640 x 480, and at thirteen of level 1, the hospital.
//      Every pixel of two pictures each is held against sw/charon/art/charon_scene_image.py's own calculation.
//      The street: while the view zooms, the Hydra, the busiest line at 640 x 480, and the end, where it
//      starts again. The hospital: he wakes up at a window, a head swells, three drug trips (tinted, slanted,
//      stretched), the ride in the lift, a lift out of order, the most sprites, the burning city from the
//      third floor, the men in black, the busiest line, the Head Nurse large with her syringe, then tiny, and the end.
//      The sound: each write of the program to the sample engine is the one that sw/charon/charon_sound_host.c, the
//      same program on a PC, makes too (build/<scene>/writes_<n>.txt), it isn't silent, and it is never late.
//      Also: no dot too late, no bus cycle to nowhere, nothing that the AXI port doesn't allow.
//
//      +FIRST=<picture> does one place only, of +SCENE=<scene, scene640 or level1>; +PICTURE=<name> writes <name><n>.ppm.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module greek_scene_tb;
    localparam int PLACES = 4, PICTURES = 2;
    int           places [PLACES] = '{1916, 2677, 3303, 4325}, buttons [6] = '{32'h800, 32'h004, 32'h008, 32'h100, 32'h200, 32'h400}, level1 [20] = '{300, 1970, 2896, 4250, 4960, 7700, 9166, 11300, 11900, 13800, 16700, 20600, 22700, 23135, 25100, 29300, 31799, 33060, 33350, 33739};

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
    int           pad = 0;                                      // The pad is tried: which button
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
        .o_underflow ( underflow ), .o_fault ( fault ), .o_pc ( pc ), .o_retire ( retire ), .i_pads ( pads ), .i_sticks ( 32'd0 ));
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
    // The display. Picture 0 is the one before the program's first
    //-----------------------------------------------------------------------------------
    logic [7:0] want [0:PICTURES*640*480*3-1];
    int         lines;                                          // 240, each shown twice, or 480
    int         picture, x, y, at, ppm, first;
    bit         de_before;
    string      name = "";

    always @(posedge clk) if (!rst_n) begin
        picture = 0; x = 0; y = 0; de_before = 1'b0;
    end
    else if (pix_ce && picture <= PICTURES + (pad != 0 && pad != 32'h400 && pad != 32'h800 ? 1 : 0)) begin : DISPLAY
        if (de) begin
            if (pad != 0 && picture < 2) ;                      // The picture before the jump: want is of those after it
            else if (pad == 32'h400) check({8'd0, rgb}, 0, "the first picture is black");
            else if (picture > 0) begin
                at = 3 * ((pad == 0 ? picture - 1 : pad == 32'h800 ? 0 : picture - 2) * 640 * lines + (y * lines / 480) * 640 + x);
                check({8'd0, rgb}, {8'd0, want[at], want[at + 1], want[at + 2]},
                      $sformatf("picture %0d, dot (%0d, %0d)", first + picture - 1, x, y));
                if (name != "") $fwrite(ppm, "%0d %0d %0d\n", rgb[23:16], rgb[15:8], rgb[7:0]);
            end
            else check({8'd0, rgb}, 0, "black before the first picture");
            x++;
        end
        else if (de_before) begin
            check(x, 640, "dots a line");
            x = 0;
            y++;
            if (y == 480) begin
                y = 0;
                if (name != "") begin
                    if (picture > 0) $fclose(ppm);
                    ppm = $fopen($sformatf("%s%0d.ppm", name, first + picture), "w");
                    $fwrite(ppm, "P3\n640 480\n255\n");
                end
                picture++;
            end
        end
        de_before = de;
    end : DISPLAY

    int  writes, heard, log_file = 0;
    always @(posedge clk) if (rst_n) begin : SOUND
        int adr, dat;
        if (pad == 0 && u_dut.u_samples.i_psel && u_dut.u_samples.i_penable && u_dut.u_samples.o_pready && u_dut.u_samples.i_pwrite) begin
            if ($fscanf(log_file, "%h %h", adr, dat) != 2) check(1, 0, "a write to the sample engine that the PC doesn't make");
            check({20'd0, u_dut.u_samples.i_paddr}, adr, "where a write to the sample engine goes");
            check(u_dut.u_samples.i_pwdata, dat, "a write to the sample engine");
            writes++;
        end
        if (sound && (left != 0 || right != 0)) heard++;
    end : SOUND

    task automatic run(input string scene, input int n);
        int f, got;
        first = n;
        rst_n <= 1'b0;
        repeat (100) @(posedge clk);                            // The DDR's last answers come in
        f = $fopen({"build/", scene, "/scene.bin"}, "rb");
        if (f == 0) begin $display("SIMULATION FAIL: no build/%s/scene.bin (make %s)", scene, scene); $finish; end
        got = $fread(u_ddr.mem, f); $fclose(f);
        lines = {16'd0, u_ddr.mem[29], u_ddr.mem[28]};
        // With the pad the recording begins somewhere else, and has to be at n one picture later. The button is
        // held from the start and counts once. With Start it has to stand still at n; with Select it goes to picture 0, which is black
        begin
            int from;
            case (pad)
                32'h004: from = n + 600;
                32'h008: from = n - 600;
                32'h100: from = n + 3600;
                32'h200: from = n - 3600;
                default: from = n;
            endcase
            for (int i = 0; i < 4; i++) u_ddr.mem[8 + i] = 8'(from >> 8 * i);
        end
        f = $fopen($sformatf("build/%s/want_%0d.rgb", scene, n), "rb");
        if (f == 0) begin $display("SIMULATION FAIL: no build/%s/want_%0d.rgb", scene, n); $finish; end
        got = $fread(want, f); $fclose(f);
        check(got, PICTURES * 640 * lines * 3, "bytes to compare with");
        if (log_file != 0) $fclose(log_file);
        log_file = $fopen($sformatf("build/%s/writes_%0d.txt", scene, n), "r");
        if (log_file == 0) begin $display("SIMULATION FAIL: no build/%s/writes_%0d.txt (make writes)", scene, n); $finish; end
        writes = 0; heard = 0;
        rst_n <= 1'b1;
        @(posedge clk);
        fork
            wait (picture > PICTURES + (pad != 0 && pad != 32'h400 && pad != 32'h800 ? 1 : 0));
            repeat (6_000_000) @(posedge clk);
        join_any
        disable fork;
        check(32'(picture > PICTURES), 1, "the pictures came");
        check(32'(underflow), 0, "no dot too late");
        check(32'(fault), 0, "no bus cycle to nowhere");
        if (pad == 0) begin
            check(32'(writes > 40), 1, "the program plays");
            check(32'(heard > 300), 1, "and it is heard");
        end
        check(32'(u_dut.u_samples.r_late || u_dut.u_samples.r_error), 0, "no sample too late, no error");
        check(m_errors, 0, "what the AXI port doesn't allow");
        $display("%s from picture %0d: %0d checks so far, %0d failed; %0d DDR reads, %0d writes for the sound", scene, n, checks, failed, m_reads, writes);
    endtask

    initial begin : TEST
        int one;
        string scene;
        if (!$value$plusargs("PICTURE=%s", name)) name = "";
        if (!$value$plusargs("SCENE=%s", scene)) scene = "scene";
        if ($value$plusargs("PAD=%h", pad)) begin pads = pad; $value$plusargs("FIRST=%d", one); run(scene, one); end
        else if ($value$plusargs("FIRST=%d", one)) run(scene, one);
        else begin
            foreach (places[i]) begin run("scene", places[i]); run("scene640", places[i]); end
            foreach (level1[i]) run("level1", level1[i]);
            foreach (buttons[i]) begin pad = buttons[i]; pads = pad; if (buttons[i] == 32'h100) run("level1", 1970); else run("scene640", buttons[i] == 32'h200 ? 4325 : 1916); end
        end
        if (failed == 0) $display("PASS: %0d checks", checks);
        else             $display("SIMULATION FAIL: %0d of %0d checks, PC %08x", failed, checks, pc);
        $finish;
    end : TEST
endmodule : greek_scene_tb
`default_nettype wire
