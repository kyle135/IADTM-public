//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     math
// Unit Name:   cordic_tb
// Description: Self-checking bench for cordic: one instance of each of the six
//              MODE x COORD combinations (D = 18, ITERATIONS = 16), checked
//              against real-number math with fixed tolerances:
//
//                T1 circular rotation:    48 angles over a full turn, unit vector
//                                         (x0 = S/K) and a general vector
//                T2 circular vectoring:   48 vectors over a full turn plus the
//                                         four axes (magnitude and atan2)
//                T3 linear rotation:      40 multiplies y0 + x0 * z0
//                T4 linear vectoring:     40 divides y0 / x0
//                T5 hyperbolic rotation:  45 points of cosh/sinh, |z0| <= 1.1,
//                                         and e^z = x + y
//                T6 hyperbolic vectoring: 40 points of magnitude and atanh,
//                                         plus sqrt(w) for five values of w
//                T7 handshake: result after ITERATIONS+1 clocks, o_busy high
//                                         throughout, i_start ignored while busy,
//                                         back-to-back start in the o_valid cycle
//
//              x and y are scaled by S = 2^14. Tolerances: x/y within 12 LSB
//              (16 LSB for vectoring magnitudes), z within 2^20 (0.088 deg in
//              BAM, 0.002 in Q3.29). The worst errors of a bit-exact model on
//              these points are 6.4, 10.4 LSB and 2^19 (543k).
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module cordic_tb;

    localparam integer D           = 18;
    localparam integer N           = 16;
    localparam real    S           = 16384.0;          // x/y scale
    localparam real    K           = 1.6467602581210654;
    localparam real    KH          = 0.8281593609602;
    localparam real    PI          = 3.14159265358979323846;
    localparam real    Q29         = 536870912.0;      // 2^29
    localparam real    BAM_PER_RAD = 683565275.5764316; // 2^31 / pi
    localparam real    TOL_XY      = 12.0;
    localparam real    TOL_MAG     = 16.0;
    localparam real    TOL_Z       = 1048576.0;        // 2^20

    localparam integer CR = 0, CV = 1, LR = 2, LV = 3, HR = 4, HV = 5;

    reg              i_clk;
    reg              i_rst_n;
    reg  [5:0]       r_start;
    reg  [D-1:0]     r_x;
    reg  [D-1:0]     r_y;
    reg  [31:0]      r_z;
    wire [5:0]       w_busy;
    wire [5:0]       w_valid;
    wire [D-1:0]     w_x [0:5];
    wire [D-1:0]     w_y [0:5];
    wire [31:0]      w_z [0:5];

    integer r_test_count;
    integer r_error_count;

    always #5 i_clk = ~i_clk;

    //-----------------------------------------------------------------------------------
    // Devices under test
    //-----------------------------------------------------------------------------------
    cordic #(.D(D), .ITERATIONS(N), .MODE("ROTATION"),  .COORD("CIRCULAR"))   u_cr (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(r_start[CR]), .o_busy(w_busy[CR]),
        .o_valid(w_valid[CR]), .i_x(r_x), .i_y(r_y), .i_z(r_z),
        .o_x(w_x[CR]), .o_y(w_y[CR]), .o_z(w_z[CR]));
    cordic #(.D(D), .ITERATIONS(N), .MODE("VECTORING"), .COORD("CIRCULAR"))   u_cv (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(r_start[CV]), .o_busy(w_busy[CV]),
        .o_valid(w_valid[CV]), .i_x(r_x), .i_y(r_y), .i_z(r_z),
        .o_x(w_x[CV]), .o_y(w_y[CV]), .o_z(w_z[CV]));
    cordic #(.D(D), .ITERATIONS(N), .MODE("ROTATION"),  .COORD("LINEAR"))     u_lr (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(r_start[LR]), .o_busy(w_busy[LR]),
        .o_valid(w_valid[LR]), .i_x(r_x), .i_y(r_y), .i_z(r_z),
        .o_x(w_x[LR]), .o_y(w_y[LR]), .o_z(w_z[LR]));
    cordic #(.D(D), .ITERATIONS(N), .MODE("VECTORING"), .COORD("LINEAR"))     u_lv (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(r_start[LV]), .o_busy(w_busy[LV]),
        .o_valid(w_valid[LV]), .i_x(r_x), .i_y(r_y), .i_z(r_z),
        .o_x(w_x[LV]), .o_y(w_y[LV]), .o_z(w_z[LV]));
    cordic #(.D(D), .ITERATIONS(N), .MODE("ROTATION"),  .COORD("HYPERBOLIC")) u_hr (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(r_start[HR]), .o_busy(w_busy[HR]),
        .o_valid(w_valid[HR]), .i_x(r_x), .i_y(r_y), .i_z(r_z),
        .o_x(w_x[HR]), .o_y(w_y[HR]), .o_z(w_z[HR]));
    cordic #(.D(D), .ITERATIONS(N), .MODE("VECTORING"), .COORD("HYPERBOLIC")) u_hv (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(r_start[HV]), .o_busy(w_busy[HV]),
        .o_valid(w_valid[HV]), .i_x(r_x), .i_y(r_y), .i_z(r_z),
        .o_x(w_x[HV]), .o_y(w_y[HV]), .o_z(w_z[HV]));

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    // Round half away from zero.
    function automatic integer rnd;
        input real value;
        begin
            rnd = (value >= 0.0) ? $rtoi(value + 0.5) : -$rtoi(-value + 0.5);
        end
    endfunction

    // Radians to BAM, wrapped into [-2^31, 2^31) (pi itself is 32'h8000_0000).
    function automatic [31:0] bam;
        input real radians;
        real       counts;
        begin
            counts = radians * BAM_PER_RAD;
            if (counts >= 2147483647.5) counts = counts - 4294967296.0;
            if (counts <= -2147483647.5) bam = 32'h8000_0000;     // rnd() would overflow
            else                         bam = rnd(counts);
        end
    endfunction

    function automatic integer sx;              // sign-extend a D-bit output
        input [D-1:0] value;
        begin
            sx = $signed(value);
        end
    endfunction

    function automatic real rabs;
        input real value;
        begin
            rabs = (value < 0.0) ? -value : value;
        end
    endfunction

    task automatic check_value;
        input [8*24-1:0] name;
        input integer    index;
        input real       actual;
        input real       expected;
        input real       tolerance;
        begin
            r_test_count = r_test_count + 1;
            if (rabs(actual - expected) > tolerance) begin
                r_error_count = r_error_count + 1;
                $display("[FAIL] %0s[%0d] actual %f expected %f (tolerance %f)",
                         name, index, actual, expected, tolerance);
            end
        end
    endtask

    // BAM angles compare modulo one turn.
    task automatic check_bam;
        input [8*24-1:0] name;
        input integer    index;
        input [31:0]     actual;
        input [31:0]     expected;
        reg   [31:0]     difference;
        begin
            difference = actual - expected;
            check_value(name, index, $itor($signed(difference)), 0.0, TOL_Z);
        end
    endtask

    // Start instance m with (x, y, z) and wait for its result.
    task automatic run;
        input integer m;
        input integer x;
        input integer y;
        input [31:0]  z;
        begin
            @(negedge i_clk);
            r_x = x[D-1:0];
            r_y = y[D-1:0];
            r_z = z;
            r_start[m] = 1'b1;
            @(negedge i_clk);
            r_start[m] = 1'b0;
            while (!w_valid[m]) @(negedge i_clk);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    integer i;
    integer x0;
    integer y0;
    integer z0;
    integer count;
    real    a;
    real    m;
    real    zr;
    real    ratio;
    real    w;

    initial begin
        i_clk         = 1'b0;
        i_rst_n       = 1'b0;
        r_start       = '0;
        r_x           = '0;
        r_y           = '0;
        r_z           = '0;
        r_test_count  = 0;
        r_error_count = 0;
        repeat (4) @(negedge i_clk);
        i_rst_n = 1'b1;

        // T1: circular rotation, unit vector and a general vector, full turn.
        for (i = 0; i < 48; i = i + 1) begin
            a  = (-180.0 + 7.5 * i + 0.3) * PI / 180.0;
            z0 = bam(a);
            x0 = rnd(S / K);
            run(CR, x0, 0, z0);
            check_value("T1 cos", i, sx(w_x[CR]), K * x0 * $cos(a), TOL_XY);
            check_value("T1 sin", i, sx(w_y[CR]), K * x0 * $sin(a), TOL_XY);
            x0 = rnd(0.4 * S);
            y0 = rnd(-0.3 * S);
            run(CR, x0, y0, z0);
            check_value("T1 x", i, sx(w_x[CR]), K * (x0 * $cos(a) - y0 * $sin(a)), TOL_XY);
            check_value("T1 y", i, sx(w_y[CR]), K * (y0 * $cos(a) + x0 * $sin(a)), TOL_XY);
        end

        // T2: circular vectoring, all four quadrants, magnitudes 0.25 S to 0.7 S.
        for (i = 0; i < 52; i = i + 1) begin
            if (i < 48) begin
                a  = (-180.0 + 7.5 * i + 0.2) * PI / 180.0;
                m  = S * (0.25 + 0.45 * (i % 8) / 7.0);
                x0 = rnd(m * $cos(a));
                y0 = rnd(m * $sin(a));
            end
            else begin                          // the axes: +x, -x, +y, -y
                x0 = (i == 48) ? 8192 : (i == 49) ? -8192 : 0;
                y0 = (i == 50) ? 8192 : (i == 51) ? -8192 : 0;
            end
            run(CV, x0, y0, 0);
            check_value("T2 magnitude", i, sx(w_x[CV]), K * $sqrt(1.0 * x0 * x0 + 1.0 * y0 * y0), TOL_MAG);
            check_bam("T2 phase", i, w_z[CV], bam($atan2(1.0 * y0, 1.0 * x0)));
        end

        // T3: linear rotation, y = y0 + x0 * z0, |z0| <= 1.875.
        for (i = 0; i < 40; i = i + 1) begin
            x0 = rnd(S * (-1.0 + 2.0 * ((i * 7) % 40) / 39.0));
            y0 = rnd(S * 0.1 * ((i % 5) - 2));
            z0 = rnd((-1.875 + 3.75 * i / 39.0) * Q29);
            run(LR, x0, y0, z0);
            check_value("T3 product", i, sx(w_y[LR]), y0 + x0 * (z0 / Q29), TOL_XY);
            check_value("T3 x held", i, sx(w_x[LR]), x0, 0.0);
        end

        // T4: linear vectoring, z = y0 / x0, x0 in 0.5 S..S, |ratio| <= 1.875.
        for (i = 0; i < 40; i = i + 1) begin
            x0    = rnd(S * (0.5 + 0.5 * ((i * 7) % 40) / 39.0));
            ratio = -1.875 + 3.75 * i / 39.0;
            y0    = rnd(ratio * x0);
            run(LV, x0, y0, 0);
            check_value("T4 quotient", i, $signed(w_z[LV]), (1.0 * y0 / x0) * Q29, TOL_Z);
        end

        // T5: hyperbolic rotation, x0 = S/Kh: x = S cosh z, y = S sinh z, |z| <= 1.1.
        for (i = 0; i < 45; i = i + 1) begin
            z0 = rnd((-1.1 + 2.2 * i / 44.0) * Q29);
            zr = z0 / Q29;
            x0 = rnd(S / KH);
            run(HR, x0, 0, z0);
            check_value("T5 cosh", i, sx(w_x[HR]), KH * x0 * $cosh(zr), TOL_XY);
            check_value("T5 sinh", i, sx(w_y[HR]), KH * x0 * $sinh(zr), TOL_XY);
            check_value("T5 exp",  i, sx(w_x[HR]) + sx(w_y[HR]), KH * x0 * $exp(zr), 2.0 * TOL_XY);
        end

        // T6: hyperbolic vectoring: x = Kh sqrt(x0^2 - y0^2), z = atanh(y0/x0).
        for (i = 0; i < 40; i = i + 1) begin
            x0    = rnd(S * (0.5 + 0.5 * ((i * 7) % 40) / 39.0));
            ratio = -0.78 + 1.56 * i / 39.0;
            y0    = rnd(ratio * x0);
            run(HV, x0, y0, 0);
            check_value("T6 magnitude", i, sx(w_x[HV]), KH * $sqrt(1.0 * x0 * x0 - 1.0 * y0 * y0), TOL_MAG);
            check_value("T6 atanh", i, $signed(w_z[HV]), $atanh(1.0 * y0 / x0) * Q29, TOL_Z);
        end
        // sqrt(w): x0 = (w + 1/4) S/2, y0 = (w - 1/4) S/2 gives x = Kh sqrt(w) S/2.
        for (i = 0; i < 5; i = i + 1) begin
            w  = (i == 0) ? 0.25 : (i == 1) ? 0.5 : (i == 2) ? 1.0 : (i == 3) ? 1.5 : 2.0;
            x0 = rnd((w + 0.25) * S / 2.0);
            y0 = rnd((w - 0.25) * S / 2.0);
            run(HV, x0, y0, 0);
            check_value("T6 sqrt", i, sx(w_x[HV]), KH * $sqrt(w) * S / 2.0, TOL_MAG);
        end

        // T7: handshake on the circular rotator.
        @(negedge i_clk);
        r_x = rnd(S / K); r_y = 0; r_z = 32'h2000_0000;        // 45 deg
        r_start[CR] = 1'b1;
        count = 0;
        @(negedge i_clk);
        r_start[CR] = 1'b1;                                    // held high: ignored while busy
        r_z = 32'hC000_0000;                                   // -90 deg, must not be taken
        count = 1;
        while (!w_valid[CR]) begin
            check_value("T7 busy", count, w_busy[CR], 1.0, 0.0);
            @(negedge i_clk);
            count = count + 1;
        end
        check_value("T7 latency", 0, count, N + 1, 0.0);
        check_value("T7 cos45", 0, sx(w_x[CR]), S * $cos(PI / 4.0), TOL_XY);
        check_value("T7 sin45", 0, sx(w_y[CR]), S * $sin(PI / 4.0), TOL_XY);
        // r_start is still high in the o_valid cycle: a back-to-back start, -90 deg.
        @(negedge i_clk);
        r_start[CR] = 1'b0;
        count = 1;
        while (!w_valid[CR]) begin
            @(negedge i_clk);
            count = count + 1;
        end
        check_value("T7 back-to-back", 0, count, N + 1, 0.0);
        check_value("T7 cos-90", 0, sx(w_x[CR]), 0.0, TOL_XY);
        check_value("T7 sin-90", 0, sx(w_y[CR]), -S, TOL_XY);

        $display("cordic_tb: %0d checks, %0d errors", r_test_count, r_error_count);
        if (r_error_count == 0) $display("PASS");
        else                    $display("SIMULATION FAIL");
        $finish;
    end

endmodule

`default_nettype wire
