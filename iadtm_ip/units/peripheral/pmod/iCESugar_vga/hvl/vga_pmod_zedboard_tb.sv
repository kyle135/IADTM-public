//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        vga_pmod_zedboard_tb.sv
// Module:      vga_pmod_zedboard_tb
// Description: Self-checking bench for vga_pmod_zedboard (ZedBoard VGA + iCESugar/Digilent
//              VGA Pmod on JA/JB). A monitor on the 25 MHz pixel clock locates pixels from
//              HS and VS alone (x counted from HS falling, y from VS falling).
//               T1 timing: 800 clocks per line with HS low for 96; 525 lines per frame with
//                  VS low for 2 lines; the solid-white frame lights exactly a 640 x 480
//                  window starting 144 clocks after HS falls and 35 lines after VS falls;
//                  nothing is lit outside it;
//               T2 pattern 0: eight colour bars over a 16-step grey ramp, pixel for pixel;
//               T3 pattern 1: 32 x 32 checkerboard with a red border ring;
//               T4 pattern 2: red, green, blue and grey ramps in four bands;
//               T5 pattern 3: solid colour from SW4..SW2 = {B, G, R}, all eight colours;
//               T6 the Pmod pins equal the VGA pins, and SW5 reverses their bit order;
//               T7 LD5..LD4 show SW1..SW0, LD2 SW5, LD0 the clock lock; LD1 toggles every
//                  32 frames;
//               T8 BTNC holds the outputs black with both syncs high.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module vga_pmod_zedboard_tb;

    logic       clk = 0;
    logic       btn_c = 1;
    logic [7:0] sw = 8'h00;
    wire  [7:0] led;
    wire  [3:0] pr, pg, pb, vr, vg, vb;
    wire        phs, pvs, vhs, vvs;

    always #5 clk = ~clk;                // 100 MHz

    vga_pmod_zedboard dut (
        .i_clk_100(clk), .i_btn_c(btn_c), .i_sw(sw), .o_led(led),
        .o_pmod_r(pr), .o_pmod_b(pb), .o_pmod_g(pg), .o_pmod_hs(phs), .o_pmod_vs(pvs),
        .o_vga_r(vr), .o_vga_g(vg), .o_vga_b(vb), .o_vga_hs(vhs), .o_vga_vs(vvs));

    int errors = 0;
    int checks = 0;
    task automatic check(input string name, input bit cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    // ------------------------------------------------------------------ monitor
    wire pclk = dut.w_clk_pix;
    localparam int X0 = 144, Y0 = 35;

    int  hcnt = 0, vcnt = 0, line_len = 0, hs_low = 0, vs_low_clk = 0, lines = 0;
    int  line_len_bad = 0, hs_low_bad = 0, frame_lines_bad = 0, vs_low_bad = 0;
    bit  p_hs = 1, p_vs = 1;
    int  nframes = 0;
    int  outside_lit = 0;                   // lit pixels outside the window, this frame
    int  minx, maxx, miny, maxy, nlit;      // lit area, this frame
    int  minx_f, maxx_f, miny_f, maxy_f, nlit_f, outside_f;
    int  pmod_bad = 0;
    bit  rev = 0;                           // SW5 as the monitor expects it
    logic [11:0] fb [480][640];

    function automatic logic [3:0] r4(input logic [3:0] v); return {v[0], v[1], v[2], v[3]}; endfunction

    always @(posedge pclk) begin : mon
        int x, y;
        logic [11:0] c;
        if (btn_c) begin                                // not armed while in reset
            p_hs = vhs; p_vs = vvs; hcnt = 0; hs_low = 0; vs_low_clk = 0; lines = 0;
            disable mon;
        end
        hcnt++;
        if (!vhs) hs_low++;
        if (!vvs) vs_low_clk++;
        if (p_hs && !vhs) begin                         // HS falling: new line
            if (nframes > 0 && hcnt != 800) begin line_len_bad++; $display("  line of %0d clocks at frame %0d line %0d t=%0t", hcnt, nframes, lines, $time); end
            hcnt = 0;
            vcnt++;
            lines++;
        end
        if (!p_hs && vhs) begin
            if (nframes > 0 && hs_low != 96) begin hs_low_bad++; $display("  HS low %0d at frame %0d t=%0t", hs_low, nframes, $time); end
            hs_low = 0;
        end
        if (p_vs && !vvs) begin                         // VS falling: new frame
            if (nframes > 0 && lines != 525) begin frame_lines_bad++; $display("  frame of %0d lines at frame %0d t=%0t", lines, nframes, $time); end
            minx_f = minx; maxx_f = maxx; miny_f = miny; maxy_f = maxy; nlit_f = nlit; outside_f = outside_lit;
            lines = 0; vcnt = 0;
            minx = 1 << 30; maxx = -1; miny = 1 << 30; maxy = -1; nlit = 0; outside_lit = 0;
            nframes++;
        end
        if (!p_vs && vvs) begin
            if (nframes > 1 && vs_low_clk != 2 * 800) vs_low_bad++;
            vs_low_clk = 0;
        end
        p_hs = vhs; p_vs = vvs;

        x = hcnt - X0;
        y = vcnt - Y0;
        c = {vr, vg, vb};
        if (c != 0) begin
            nlit++;
            if (hcnt < minx) minx = hcnt; if (hcnt > maxx) maxx = hcnt;
            if (vcnt < miny) miny = vcnt; if (vcnt > maxy) maxy = vcnt;
        end
        if (x >= 0 && x < 640 && y >= 0 && y < 480) fb[y][x] = c;
        else if (c != 0) outside_lit++;
        if ({pr, pg, pb} !== (rev ? {r4(vr), r4(vg), r4(vb)} : c) || phs !== vhs || pvs !== vvs) pmod_bad++;
    end

    // Two VS falls after a change: the next whole frame uses the new switches.
    task automatic next_frame();
        int n0 = nframes;
        wait (nframes >= n0 + 2);
    endtask

    // ------------------------------------------------------------------ reference patterns
    function automatic logic [11:0] ref_px(input int pat, input logic [2:0] col, input int x, input int y);
        logic [3:0] step = 4'(x / 40);
        int         band = y / 120;
        int         bar  = x / 80;
        logic [11:0] bars [8] = '{12'hFFF, 12'hFF0, 12'h0FF, 12'h0F0, 12'hF0F, 12'hF00, 12'h00F, 12'h000};
        case (pat)
            0: return (band == 3) ? {step, step, step} : bars[bar];
            1: return (x == 0 || x == 639 || y == 0 || y == 479) ? 12'hF00 :
                      (((x >> 5) ^ (y >> 5)) & 1) ? 12'hFFF : 12'h000;
            2: case (band)
                   0: return {step, 4'h0, 4'h0};
                   1: return {4'h0, step, 4'h0};
                   2: return {4'h0, 4'h0, step};
                   default: return {step, step, step};
               endcase
            default: return {{4{col[0]}}, {4{col[1]}}, {4{col[2]}}};
        endcase
    endfunction

    task automatic check_frame(input string name, input int pat, input logic [2:0] col);
        int bad = 0;
        for (int y = 0; y < 480; y++)
            for (int x = 0; x < 640; x++)
                if (fb[y][x] !== ref_px(pat, col, x, y)) begin
                    if (bad < 3) $display("  %s (%0d,%0d) %h expected %h", name, x, y, fb[y][x], ref_px(pat, col, x, y));
                    bad++;
                end
        check($sformatf("%s (%0d pixels wrong, %0d lit outside the window)", name, bad, outside_f), bad == 0 && outside_f == 0);
    endtask

    // ------------------------------------------------------------------ stimulus
    initial begin
        repeat (200) @(negedge clk);
        check("T8 BTNC: black, both syncs high", {vr, vg, vb, pr, pg, pb} === 24'h0 && vhs && vvs && phs && pvs);
        btn_c = 0;

        // T1 with solid white
        sw = 8'b000_111_11;
        next_frame(); next_frame();
        check($sformatf("T1 lit window %0d..%0d x %0d..%0d, %0d pixels", minx_f, maxx_f, miny_f, maxy_f, nlit_f),
              minx_f == X0 && maxx_f == X0 + 639 && miny_f == Y0 && maxy_f == Y0 + 479 && nlit_f == 640 * 480);
        check_frame("T5 solid white", 3, 3'b111);
        check($sformatf("T7 LEDs %b for SW = %b", led, sw), led[7:2] === {2'b00, 2'b11, 1'b0, 1'b0} && led[0] === 1'b1);

        // T2..T4
        sw = 8'h00; next_frame(); check_frame("T2 pattern 0: bars over a grey ramp", 0, 3'b000);
        check($sformatf("T7 LEDs %b for SW = %b", led, sw), led[7:2] === 6'b000000 && led[0] === 1'b1);
        sw = 8'h01; next_frame(); check_frame("T3 pattern 1: checkerboard, red border", 1, 3'b000);
        sw = 8'h02; next_frame(); check_frame("T4 pattern 2: R, G, B, grey ramps", 2, 3'b000);

        // T5 all solid colours
        for (int k = 0; k < 8; k++) begin
            sw = {3'b000, 3'(k), 2'b11};
            next_frame();
            check_frame($sformatf("T5 solid colour {B,G,R} = %b", 3'(k)), 3, 3'(k));
        end

        // T6 bit reversal on the Pmod only
        check($sformatf("T6 Pmod pins equal the VGA pins (%0d clocks differ)", pmod_bad), pmod_bad == 0);
        sw = 8'b001_000_00;
        @(posedge pclk); repeat (4) @(posedge pclk);
        rev = 1; pmod_bad = 0;
        next_frame();
        check($sformatf("T6 SW5 reverses the Pmod colour bits (%0d clocks differ)", pmod_bad), pmod_bad == 0);
        check($sformatf("T7 LD2 shows SW5 (%b)", led), led[2] === 1'b1);
        check_frame("T6 VGA pins keep their order with SW5", 0, 3'b000);

        // T7 heartbeat: LD1 is frame bit 5
        begin
            logic l0 = led[1];
            int n0 = nframes;
            wait (led[1] !== l0);
            check($sformatf("T7 LD1 toggles within 32 frames (%0d)", nframes - n0), nframes - n0 <= 33);
        end

        check($sformatf("T1 800 clocks per line (%0d bad lines)", line_len_bad), line_len_bad == 0);
        check($sformatf("T1 HS low 96 clocks (%0d bad)", hs_low_bad), hs_low_bad == 0);
        check($sformatf("T1 525 lines per frame (%0d bad frames)", frame_lines_bad), frame_lines_bad == 0);
        check($sformatf("T1 VS low 2 lines (%0d bad)", vs_low_bad), vs_low_bad == 0);

        // T8 reset mid-frame
        btn_c = 1; repeat (40) @(negedge clk);
        check("T8 BTNC mid-frame: black, both syncs high", {vr, vg, vb, pr, pg, pb} === 24'h0 && vhs && vvs && phs && pvs);
        btn_c = 0;

        $display("vga_pmod_zedboard_tb: %0d checks, %0d errors, %0d frames", checks, errors, nframes);
        if (errors == 0) $display("[vga_pmod_zedboard_tb] SIMULATION PASS");
        else begin
            $display("[vga_pmod_zedboard_tb] SIMULATION FAIL");
            $fatal(1, "vga_pmod_zedboard_tb: %0d checks failed", errors);
        end
        $finish;
    end

endmodule : vga_pmod_zedboard_tb

`default_nettype wire
