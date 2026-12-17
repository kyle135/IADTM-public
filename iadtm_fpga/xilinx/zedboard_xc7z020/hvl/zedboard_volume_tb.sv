// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// zedboard_volume (../hdl): the level starts at START, the buttons do nothing without
// i_mode, a press steps once, a hold repeats and stops at 0 dB and at mute, the gain
// table (level 15 passes the sample, 11 is -12 dB, 0 mutes) and the LED bar. CLK_HZ is
// 6,000, so the buttons are sampled every 100 clocks.
//---------------------------------------------------------------------------------------
module zedboard_volume_tb;
    logic clk = 0;
    always #5 clk = !clk;
    logic mode = 0, up = 0, down = 0;
    logic signed [15:0] in_l = 16'sd20000, in_r = -16'sd20000;
    wire  signed [15:0] out_l, out_r;
    wire  [3:0] level;
    wire  [7:0] bar;

    zedboard_volume #(.CLK_HZ(6000)) dut (
        .i_clk(clk), .i_mode(mode), .i_up(up), .i_down(down), .i_left(in_l), .i_right(in_r),
        .o_left(out_l), .o_right(out_r), .o_level(level), .o_bar(bar));

    int pass_count = 0, fail_count = 0;
    task automatic check(input bit ok, input string what);
        if (ok) pass_count++; else begin fail_count++; $display("FAIL: %s", what); end
    endtask
    task automatic samples(input int n); repeat (n * 100) @(posedge clk); endtask
    task automatic press(input bit u); if (u) up = 1; else down = 1; samples(3); up = 0; down = 0; samples(3); endtask

    initial begin
        samples(2);
        check(level == 4'd11, $sformatf("starts at 11 (%0d)", level));
        check(bar == 8'b0011_1111, $sformatf("bar at 11: %b", bar));
        check(out_l == 16'(20000 * 8231 / 32768) && out_r == -16'(20000 * 8231 / 32768) ||
              (out_l - 16'sd5023) inside {[-1:1]}, $sformatf("-12 dB: %0d %0d", out_l, out_r));
        press(1);
        check(level == 4'd11, "no step without the mode");
        mode = 1; samples(2);
        press(1); check(level == 4'd12, $sformatf("a press steps up (%0d)", level));
        press(0); press(0); check(level == 4'd10, $sformatf("two presses down (%0d)", level));
        up = 1; samples(25); check(level == 4'd11, $sformatf("held 25 samples: one step (%0d)", level));
        samples(30); check(level == 4'd15, $sformatf("held on: repeats, stops at 15 (%0d)", level));
        up = 0; samples(3);
        check(bar == 8'hFF, $sformatf("bar at 15: %b", bar));
        check((out_l - 16'sd20000) inside {[-1:0]} && (out_r + 16'sd20000) inside {[-1:1]},
              $sformatf("0 dB passes the sample: %0d %0d", out_l, out_r));
        down = 1; samples(200); down = 0; samples(3);
        check(level == 4'd0, $sformatf("held down: stops at mute (%0d)", level));
        check(out_l == 0 && out_r == 0 && bar == 8'h00, "mute: silence, no LEDs");
        up = 1; down = 1; samples(40); up = 0; down = 0; samples(3);
        check(level == 4'd0, "both buttons: no step");
        $display("zedboard_volume_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "zedboard_volume_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
