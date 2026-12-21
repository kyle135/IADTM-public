// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// zedboard_scanlines (../hdl), with the dark lines fixed, with ALTERNATE and with the lines
// counted from the horizontal sync (USE_DE = 0), on a small raster (16 x 8 of 24 x 12). Every output pixel of every frame is compared with a model:
// unchanged with the mode down, every second line scaled with it up, for all 16 levels;
// colours, syncs and DE one clock late. Then the buttons, as zedboard_volume_tb: nothing
// without the mode, a press steps once, a hold repeats and stops at 0 and 15, the LED bar.
// CLK_HZ is 6,000, so the buttons are sampled every 100 clocks.
//---------------------------------------------------------------------------------------
module zedboard_scanlines_tb;
    localparam int HA = 16, HT = 24, VA = 8, VT = 12;
    logic clk = 0;
    always #5 clk = !clk;
    logic mode = 0, up = 0, down = 0;

    // The raster
    int          h = 0, v = 0, frame = 0;
    logic [17:0] rgb;
    wire         de = (h < HA) && (v < VA);
    wire         hs = !((h >= 18) && (h < 21));
    wire         vs = !((v >= 9) && (v < 11));
    always @(posedge clk) begin
        h <= (h == HT - 1) ? 0 : h + 1;
        if (h == HT - 1) begin
            v <= (v == VT - 1) ? 0 : v + 1;
            if (v == VT - 1) frame <= frame + 1;
        end
        rgb <= 18'($urandom);
    end

    wire [17:0] rgb0, rgb1;
    wire        hs0, vs0, de0, hs1, vs1, de1;
    wire [3:0]  level, level1;
    wire [7:0]  bar, bar1;
    zedboard_scanlines #(.CLK_HZ(6000)) dut (
        .i_clk(clk), .i_mode(mode), .i_up(up), .i_down(down), .i_rgb(rgb), .i_hsync(hs), .i_vsync(vs),
        .i_de(de), .o_rgb(rgb0), .o_hsync(hs0), .o_vsync(vs0), .o_de(de0), .o_level(level), .o_bar(bar));
    zedboard_scanlines #(.CLK_HZ(6000), .ALTERNATE(1'b1)) dut_alt (
        .i_clk(clk), .i_mode(mode), .i_up(up), .i_down(down), .i_rgb(rgb), .i_hsync(hs), .i_vsync(vs),
        .i_de(de), .o_rgb(rgb1), .o_hsync(hs1), .o_vsync(vs1), .o_de(de1), .o_level(level1), .o_bar(bar1));
    // Three horizontal syncs from the vertical sync to line 0, so HS_ODD = 1
    wire [17:0] rgb2;
    wire        hs2, vs2;
    zedboard_scanlines #(.CLK_HZ(6000), .USE_DE(1'b0), .HS_ODD(1'b1)) dut_hs (
        .i_clk(clk), .i_mode(mode), .i_up(up), .i_down(down), .i_rgb(rgb), .i_hsync(hs), .i_vsync(vs),
        .i_de(1'b0), .o_rgb(rgb2), .o_hsync(hs2), .o_vsync(vs2), .o_de(), .o_level(), .o_bar());

    int pass_count = 0, fail_count = 0;
    task automatic check(input bit ok, input string what);
        if (ok) pass_count++;
        else begin fail_count++; if (fail_count < 20) $display("FAIL: %s", what); end
    endtask

    // The model: what the setting in force at the last vsync does to this pixel
    function automatic logic [17:0] model(input logic [17:0] c, input bit dark, input bit on, input int lev);
        int g;
        g = (on && dark) ? 256 - 17 * lev : 256;
        model = {6'(int'(c[17:12]) * g / 256), 6'(int'(c[11:6]) * g / 256), 6'(int'(c[5:0]) * g / 256)};
    endfunction

    bit          compare = 0, on_f = 0, swap = 0;
    int          lev_f = 0, dark_px = 0, px = 0;
    logic [17:0] rgb_q;
    logic        de_q = 0, hs_q = 1, vs_q = 1;
    int          v_q = 0;
    always @(posedge clk) begin
        rgb_q <= rgb; de_q <= de; hs_q <= hs; vs_q <= vs; v_q <= v;
        if (h == 0 && v == 9) begin             // Vsync falls: the settings for the next frame
            on_f <= mode; lev_f <= int'(level); swap <= !swap;
        end
    end
    always @(negedge clk) if (compare) begin
        logic [17:0] e0, e1;
        e0 = model(rgb_q, v_q[0], on_f, lev_f);
        e1 = model(rgb_q, v_q[0] ^ swap, on_f, lev_f);
        check({hs0, vs0, de0, hs1, vs1, de1} == {2{hs_q, vs_q, de_q}}, "syncs and DE one clock late");
        check({hs2, vs2} == {hs_q, vs_q}, "without DE: syncs one clock late");
        if (de_q) begin
            check(rgb0 == e0, $sformatf("fixed: line %0d level %0d on %0d: %h, not %h", v_q, lev_f, on_f, rgb0, e0));
            check(rgb1 == e1, $sformatf("alternate: line %0d level %0d on %0d: %h, not %h", v_q, lev_f, on_f, rgb1, e1));
            check(rgb2 == e0, $sformatf("without DE: line %0d level %0d on %0d: %h, not %h", v_q, lev_f, on_f, rgb2, e0));
            px++;
            if (rgb0 != rgb_q) dark_px++;
        end
    end

    task automatic frames(input int n); repeat (n) begin @(posedge clk iff (h == 1 && v == 11)); end endtask
    task automatic samples(input int n); repeat (n * 100) @(posedge clk); endtask
    task automatic press(input bit u);
        if (u) up = 1; else down = 1;
        samples(3); up = 0; down = 0; samples(3);
    endtask

    initial begin
        frames(3);                              // Past the first vsyncs
        compare = 1;
        check(level == 4'd8 && bar == 8'b0000_1111, $sformatf("starts at 8 (%0d, %b)", level, bar));
        press(1); check(level == 4'd8, "no step without the mode");
        check(dark_px == 0 && px > 0, "the picture is unchanged without the mode");
        @(negedge clk); mode = 1; samples(2);
        press(1); check(level == 4'd9, $sformatf("a press steps up (%0d)", level));
        press(0); press(0); check(level == 4'd7, $sformatf("two presses down (%0d)", level));
        check(dark_px > 0, "lines are darkened with the mode");
        down = 1; samples(200); down = 0; samples(3);
        check(level == 4'd0 && bar == 8'h00, $sformatf("held down: stops at 0 (%0d, %b)", level, bar));
        frames(2); dark_px = 0; frames(2); check(dark_px == 0, "level 0 darkens nothing");
        for (int l = 1; l < 16; l++) begin
            press(1);
            check(level == 4'(l), $sformatf("level %0d (%0d)", l, level));
            check($countones(bar) == (l + 1) / 2, $sformatf("bar at %0d: %b", l, bar));
            frames(3);
        end
        press(1); check(level == 4'd15, "stops at 15");
        up = 1; down = 1; samples(40); up = 0; down = 0; samples(3);
        check(level == 4'd15, "both buttons: no step");
        press(0); press(0); press(0);
        up = 1; samples(20); check(level == 4'd13, $sformatf("held 20 samples: one step (%0d)", level));
        samples(40); check(level == 4'd15, $sformatf("held on: repeats (%0d)", level));
        up = 0; samples(3);
        mode = 0; samples(2); frames(2); dark_px = 0; frames(2);
        check(dark_px == 0 && level == 4'd15, "mode down: unchanged picture, the level kept");
        check(level1 == level && bar1 == bar, "both builds step alike");
        $display("zedboard_scanlines_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "zedboard_scanlines_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
