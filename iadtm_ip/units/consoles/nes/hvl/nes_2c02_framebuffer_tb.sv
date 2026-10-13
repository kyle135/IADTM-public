`timescale 1ns/1ps
`default_nettype none

module nes_2c02_framebuffer_tb;
    logic clk;
    logic rst_n;
    logic frame_start;
    logic pixel_valid;
    logic [7:0] pixel_x;
    logic [7:0] pixel_y;
    logic [23:0] pixel_rgb;
    logic [7:0] read_x;
    logic [7:0] read_y;
    wire [23:0] read_rgb;
    wire frame_ready;

    nes_2c02_framebuffer dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_frame_start(frame_start),
        .i_pixel_valid(pixel_valid), .i_pixel_x(pixel_x), .i_pixel_y(pixel_y),
        .i_pixel_rgb(pixel_rgb), .i_read_x(read_x), .i_read_y(read_y),
        .o_read_rgb(read_rgb), .o_frame_ready(frame_ready)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic write_pixel(input logic [7:0] x, input logic [7:0] y,
                               input logic [23:0] rgb);
        begin
            pixel_x = x;
            pixel_y = y;
            pixel_rgb = rgb;
            pixel_valid = 1'b1;
            @(posedge clk);
            #1;
            pixel_valid = 1'b0;
        end
    endtask

    // The read is registered: the data follows the read position by one clock.
    task automatic read_pixel(input logic [7:0] x, input logic [7:0] y);
        begin
            read_x = x;
            read_y = y;
            @(posedge clk);
            #1;
        end
    endtask

    task automatic check(input logic condition, input string message);
        if (!condition)
            $fatal(1, "FAIL [%0s] x=%0d y=%0d rgb=%06h ready=%0d",
                   message, read_x, read_y, read_rgb, frame_ready);
    endtask

    initial begin
        rst_n = 1'b0;
        frame_start = 1'b0;
        pixel_valid = 1'b0;
        pixel_x = 0;
        pixel_y = 0;
        pixel_rgb = 0;
        read_x = 0;
        read_y = 0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        frame_start = 1'b1;
        @(posedge clk);
        #1;
        frame_start = 1'b0;
        check(!frame_ready, "new frame clears ready state");

        write_pixel(8'd0, 8'd0, 24'h112233);
        read_pixel(8'd0, 8'd0);
        check(read_rgb == 24'h112233, "first pixel is readable");

        write_pixel(8'd255, 8'd239, 24'hAABBCC);
        #1;
        check(frame_ready, "last native pixel marks frame ready");
        read_pixel(8'd255, 8'd239);
        check(read_rgb == 24'hAABBCC, "last pixel is readable");

        $display("PASS: nes_2c02_framebuffer reference transport checks");
        $finish;
    end
endmodule
`default_nettype wire