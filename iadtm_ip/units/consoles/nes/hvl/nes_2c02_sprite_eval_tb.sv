// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_2c02_sprite_eval_tb;
    logic clk, rst_n, ppu_tick, rendering_enabled, sprite_16, oam_wr;
    logic [8:0] dot, scanline;
    logic [7:0] oam_adr, oam_dat, cpu_oam_adr;
    logic [4:0] secondary_adr;
    wire [7:0] cpu_oam_dat, secondary_dat;
    wire sprite_overflow;
    wire [6:0] eval_n;
    wire [1:0] eval_m;

    nes_2c02_sprite_eval #(.OAM_DECAY_CYCLES(16)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ppu_tick(ppu_tick), .i_dot(dot),
        .i_scanline(scanline), .i_rendering_enabled(rendering_enabled),
        .i_sprite_16(sprite_16), .i_oam_wr(oam_wr), .i_oam_adr(oam_adr),
        .i_oam_dat(oam_dat), .i_cpu_oam_adr(cpu_oam_adr),
        .i_secondary_adr(secondary_adr), .o_cpu_oam_dat(cpu_oam_dat),
        .o_secondary_dat(secondary_dat), .o_sprite_overflow(sprite_overflow),
        .o_eval_n(eval_n), .o_eval_m(eval_m)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic step(input [8:0] next_scanline, input [8:0] next_dot);
        scanline = next_scanline;
        dot = next_dot;
        @(posedge clk);
        #1;
    endtask

    task automatic write_oam(input [7:0] address, input [7:0] data);
        oam_adr = address;
        oam_dat = data;
        oam_wr = 1'b1;
        step(9'd0, 9'd0);
        oam_wr = 1'b0;
    endtask

    task automatic check(input logic condition, input string message);
        if (!condition)
            $fatal(1, "FAIL: %0s dot=%0d line=%0d n=%0d m=%0d", message,
                   dot, scanline, eval_n, eval_m);
    endtask

    initial begin
        rst_n = 1'b0;
        ppu_tick = 1'b1;
        rendering_enabled = 1'b0;
        sprite_16 = 1'b0;
        dot = 0; scanline = 0;
        oam_wr = 0; oam_adr = 0; oam_dat = 0;
        cpu_oam_adr = 0; secondary_adr = 0;
        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        write_oam(8'h00, 8'h00);
        write_oam(8'h01, 8'h21);
        write_oam(8'h02, 8'h42);
        write_oam(8'h03, 8'h63);
        cpu_oam_adr = 8'h01;
        #1;
        check(cpu_oam_dat == 8'h21, "OAMDATA reads primary OAM outside rendering");

        rendering_enabled = 1'b1;
        for (int index = 1; index < 8; index = index + 1) begin
            write_oam(index * 4, 8'h00);
            write_oam(index * 4 + 1, index[7:0]);
        end
        rendering_enabled = 1'b1;
        for (int current_dot = 1; current_dot <= 64; current_dot = current_dot + 1)
            step(9'd0, current_dot[8:0]);
        secondary_adr = 5'd0;
        #1;
        check(secondary_dat == 8'hFF && cpu_oam_dat == 8'hFF,
              "secondary OAM clear and rendering-time OAM bus value");

        for (int current_dot = 65; current_dot <= 256; current_dot = current_dot + 1)
            step(9'd0, current_dot[8:0]);
        secondary_adr = 5'd1;
        #1;
        check(secondary_dat == 8'h21, "secondary OAM receives complete sprite bytes");
        check(!sprite_overflow, "exactly eight sprites do not overflow");

        write_oam(8'h20, 8'h00);
        for (int current_dot = 1; current_dot <= 256; current_dot = current_dot + 1)
            step(9'd0, current_dot[8:0]);
        check(sprite_overflow, "ninth in-range sprite sets overflow during evaluation");

        step(9'd261, 9'd1);
        check(!sprite_overflow, "overflow clears at pre-render dot 1");

        rendering_enabled = 1'b0;
        cpu_oam_adr = 8'h01;
        repeat (17) step(9'd241, 9'd10);
        check(cpu_oam_dat == 8'hFF, "unrefreshed OAM decays deterministically");

        $display("PASS: nes_2c02_sprite_eval Gate S boundary checks");
        $finish;
    end
endmodule
`default_nettype wire
