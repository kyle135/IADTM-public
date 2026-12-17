// Author: Kyle D. Gilsdorf
//-----------------------------------------------------------------------------
// vectoring_tb: magnitude and phase of eight vectors, one per octant, plus
// the -x axis (180 deg). x/y scaled by 2^14; magnitude within 16 LSB, phase
// within 2^20 BAM counts (0.088 deg).
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module vectoring_tb;

    localparam integer D           = 18;
    localparam real    K           = 1.6467602581210654;
    localparam real    BAM_PER_DEG = 11930464.711111111;   // 2^32 / 360

    reg          i_clk = 1'b0;
    reg          i_rst_n = 1'b0;
    reg          i_start = 1'b0;
    reg  [D-1:0] i_x = '0;
    reg  [D-1:0] i_y = '0;
    wire         o_busy;
    wire         o_valid;
    wire [D-1:0] o_magnitude;
    wire [31:0]  o_angle;
    integer      errors = 0;
    integer      checks = 0;

    always #5 i_clk = ~i_clk;

    vectoring #(.D(D), .ITERATIONS(16)) dut (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(i_start), .o_busy(o_busy),
        .o_valid(o_valid), .i_x(i_x), .i_y(i_y),
        .o_magnitude(o_magnitude), .o_angle(o_angle));

    // x, y; expected magnitude (before K) and angle in degrees.
    task automatic check;
        input integer x;
        input integer y;
        input real    magnitude;
        input real    degrees;
        real          error;
        reg   [31:0]  expected;
        reg   [31:0]  difference;
        begin
            @(negedge i_clk);
            i_x = x[D-1:0];
            i_y = y[D-1:0];
            i_start = 1'b1;
            @(negedge i_clk);
            i_start = 1'b0;
            while (!o_valid) @(negedge i_clk);
            checks = checks + 2;
            error = $itor($signed(o_magnitude)) - K * magnitude;
            if (error > 16.0 || error < -16.0) begin
                errors = errors + 1;
                $display("[FAIL] (%0d,%0d) magnitude %0d expected %f", x, y, $signed(o_magnitude), K * magnitude);
            end
            expected   = (degrees >= 180.0) ? 32'h8000_0000 : $rtoi(degrees * BAM_PER_DEG);
            difference = o_angle - expected;
            if ($signed(difference) > 1048576 || $signed(difference) < -1048576) begin
                errors = errors + 1;
                $display("[FAIL] (%0d,%0d) angle %h expected %h", x, y, o_angle, expected);
            end
        end
    endtask

    initial begin
        repeat (3) @(negedge i_clk);
        i_rst_n = 1'b1;
        //     x       y      |v|                    degrees
        check( 8192,      0,  8192.0,                  0.0);
        check( 8000,   6000, 10000.0,   36.86989764584402);
        check( 6000,   8000, 10000.0,   53.13010235415598);
        check(-6000,   8000, 10000.0,  126.86989764584402);
        check(-8000,   6000, 10000.0,  143.13010235415598);
        check(-8192,      0,  8192.0,                180.0);
        check(-8000,  -6000, 10000.0, -143.13010235415598);
        check(-6000,  -8000, 10000.0, -126.86989764584402);
        check( 6000,  -8000, 10000.0,  -53.13010235415598);
        $display("vectoring_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("PASS vectoring");
        else             $display("SIMULATION FAIL vectoring");
        $finish;
    end

endmodule

`default_nettype wire
