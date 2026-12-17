// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module cordic_rotation_tb;

    localparam integer D = 18;
    localparam integer ONE = 65536;
    localparam integer INVERSE_GAIN = 39797;
    localparam integer TOLERANCE = 12;

    reg              i_clk;
    reg              i_rst_n;
    reg              i_start;
    reg  [D-1:0]     i_x;
    reg  [D-1:0]     i_y;
    reg  [31:0]      i_angle;
    wire             o_busy;
    wire             o_valid;
    wire [D-1:0]     o_x;
    wire [D-1:0]     o_y;

    integer r_test_count;
    integer r_error_count;

    always #5 i_clk = ~i_clk;

    cordic_rotation #(.D(D), .ITERATIONS(16)) u_dut (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(i_start),
        .o_busy(o_busy), .o_valid(o_valid),
        .i_x(i_x), .i_y(i_y), .i_angle(i_angle),
        .o_x(o_x), .o_y(o_y)
    );

    function automatic integer absolute_difference;
        input integer actual;
        input integer expected;
        integer difference;
        begin
            difference = actual - expected;
            absolute_difference = (difference < 0) ? -difference : difference;
        end
    endfunction

    task automatic check_rotation;
        input [31:0] phase;
        input integer expected_x;
        input integer expected_y;
        integer actual_x;
        integer actual_y;
        begin
            while (o_busy) @(posedge i_clk);
            @(negedge i_clk);
            i_x = INVERSE_GAIN;
            i_y = 0;
            i_angle = phase;
            i_start = 1'b1;
            @(negedge i_clk);
            i_start = 1'b0;

            while (!o_valid) @(posedge i_clk);
            #1;
            actual_x = $signed(o_x);
            actual_y = $signed(o_y);
            r_test_count = r_test_count + 1;
            if ((absolute_difference(actual_x, expected_x) > TOLERANCE) ||
                (absolute_difference(actual_y, expected_y) > TOLERANCE)) begin
                $error("phase=%h got (%0d,%0d) expected (%0d,%0d)",
                       phase, actual_x, actual_y, expected_x, expected_y);
                r_error_count = r_error_count + 1;
            end
        end
    endtask

    initial begin : TEST_SEQUENCE
        i_clk = 1'b0;
        i_rst_n = 1'b0;
        i_start = 1'b0;
        i_x = '0;
        i_y = '0;
        i_angle = '0;
        r_test_count = 0;
        r_error_count = 0;

        repeat (2) @(posedge i_clk);
        i_rst_n = 1'b1;

        check_rotation(32'h0000_0000,  ONE, 0);
        check_rotation(32'h2000_0000,  46341, 46341);
        check_rotation(32'he000_0000,  46341, -46341);
        check_rotation(32'h4000_0000,  0, ONE);
        check_rotation(32'hc000_0000,  0, -ONE);
        check_rotation(32'h8000_0000, -ONE, 0);

        if (r_error_count == 0)
            $display("[cordic_rotation_tb] SIMULATION PASS (%0d cases)", r_test_count);
        else
            $fatal(1, "[cordic_rotation_tb] SIMULATION FAIL (%0d errors)",
                   r_error_count);
        $finish;
    end : TEST_SEQUENCE

endmodule : cordic_rotation_tb

`default_nettype wire