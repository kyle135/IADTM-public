// Author: Kyle D. Gilsdorf
//-----------------------------------------------------------------------------
// vector_rotation_tb: rotates (4000, 3000) by eleven angles around the turn
// (including +/-90 and 180 deg, which use the 180 deg pre-rotation) and checks
// both coordinates against K * (x cos - y sin, y cos + x sin) within 12 LSB.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module vector_rotation_tb;

    localparam integer D           = 18;
    localparam real    K           = 1.6467602581210654;
    localparam real    PI          = 3.14159265358979323846;
    localparam real    BAM_PER_DEG = 11930464.711111111;   // 2^32 / 360
    localparam integer X0          = 4000;
    localparam integer Y0          = 3000;

    reg          i_clk = 1'b0;
    reg          i_rst_n = 1'b0;
    reg          i_start = 1'b0;
    reg  [D-1:0] i_x = '0;
    reg  [D-1:0] i_y = '0;
    reg  [31:0]  i_angle = '0;
    wire         o_busy;
    wire         o_valid;
    wire [D-1:0] o_x;
    wire [D-1:0] o_y;
    integer      errors = 0;
    integer      checks = 0;

    always #5 i_clk = ~i_clk;

    vector_rotation #(.D(D), .ITERATIONS(16)) dut (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(i_start), .o_busy(o_busy),
        .o_valid(o_valid), .i_x(i_x), .i_y(i_y), .i_angle(i_angle),
        .o_x(o_x), .o_y(o_y));

    task automatic check;
        input real degrees;                     // -180 < degrees <= 180
        real       a;
        real       ex;
        real       ey;
        real       dx;
        real       dy;
        begin
            a  = degrees * PI / 180.0;
            ex = K * (X0 * $cos(a) - Y0 * $sin(a));
            ey = K * (Y0 * $cos(a) + X0 * $sin(a));
            @(negedge i_clk);
            i_x     = X0;
            i_y     = Y0;
            i_angle = (degrees >= 180.0) ? 32'h8000_0000 : $rtoi(degrees * BAM_PER_DEG);
            i_start = 1'b1;
            @(negedge i_clk);
            i_start = 1'b0;
            while (!o_valid) @(negedge i_clk);
            checks = checks + 1;
            dx = $itor($signed(o_x)) - ex;
            dy = $itor($signed(o_y)) - ey;
            if (dx > 12.0 || dx < -12.0 || dy > 12.0 || dy < -12.0) begin
                errors = errors + 1;
                $display("[FAIL] %f deg: (%0d, %0d) expected (%f, %f)",
                         degrees, $signed(o_x), $signed(o_y), ex, ey);
            end
        end
    endtask

    initial begin
        repeat (3) @(negedge i_clk);
        i_rst_n = 1'b1;
        check(0.0);
        check(30.0);
        check(45.0);
        check(90.0);
        check(91.0);
        check(135.0);
        check(180.0);
        check(-30.0);
        check(-90.0);
        check(-120.0);
        check(-179.0);
        $display("vector_rotation_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("PASS vector_rotation");
        else             $display("SIMULATION FAIL vector_rotation");
        $finish;
    end

endmodule

`default_nettype wire
