//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     math
// Unit Name:   cordic_function_tb
// Description: Self-checking bench for cordic_function: one instance of each
//              FUNCTION, W = 32, F = 16 (Q16.16), ITERATIONS = 24, checked
//              against real-number math.
//
//                T1 SIN_COS: 64 angles over a full turn
//                T2 POLAR:   60 vectors, magnitudes 2^-6 to 2^13, all angles;
//                            (3, 4); (0, 0); (-32768, 0) saturates
//                T3 EXP:     41 points in -10..10 (exp, sinh, cosh); 0;
//                            overflow at 11; underflow at -32768
//                T4 LN:      62 points 2^-16 to 2^14.6; 1.0; 0 and -1 (error)
//                T5 SQRT:    62 points; 0; -1 (error); the largest input
//                T6 DIVIDE:  80 quotients over both signs and 2^-15..2^15,
//                            saturating ones flagged; x = 0 (error); y = 0
//                T7 handshake: latency ITERATIONS+2 negedges, o_busy low
//                            with o_valid
//
//              Tolerance: 2 LSB plus |expected| * 2^-16; atan2 within 2^14
//              BAM counts for |v| >= 1. A bit-exact model of the RTL stays
//              within 1 LSB plus |expected| * 2^-17 and 1,540 counts.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module cordic_function_tb;

    localparam integer W           = 32;
    localparam integer F           = 16;
    localparam integer N           = 24;
    localparam real    S           = 65536.0;
    localparam real    PI          = 3.14159265358979323846;
    localparam real    BAM_PER_RAD = 683565275.5764316;   // 2^31 / pi
    localparam integer MAXV        = 32'h7FFF_FFFF;
    localparam integer MINV        = 32'h8000_0000;

    localparam integer SC = 0, PO = 1, EX = 2, LN = 3, SQ = 4, DV = 5;

    reg              i_clk;
    reg              i_rst_n;
    reg  [5:0]       r_start;
    reg  [W-1:0]     r_a;
    reg  [W-1:0]     r_b;
    reg  [31:0]      r_angle;
    wire [5:0]       w_busy;
    wire [5:0]       w_valid;
    wire [5:0]       w_error;
    wire [W-1:0]     w_a     [0:5];
    wire [W-1:0]     w_b     [0:5];
    wire [W-1:0]     w_c     [0:5];
    wire [31:0]      w_angle [0:5];

    integer r_test_count;
    integer r_error_count;

    always #5 i_clk = ~i_clk;

    //-----------------------------------------------------------------------------------
    // Devices under test
    //-----------------------------------------------------------------------------------
    genvar g;
    generate
        for (g = 0; g < 6; g = g + 1) begin : g_dut
            localparam FN = (g == SC) ? "SIN_COS" : (g == PO) ? "POLAR" : (g == EX) ? "EXP"
                          : (g == LN) ? "LN"      : (g == SQ) ? "SQRT"  :              "DIVIDE";
            cordic_function #(.FUNCTION(FN), .W(W), .F(F), .ITERATIONS(N)) u_dut (
                .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(r_start[g]),
                .o_busy(w_busy[g]), .o_valid(w_valid[g]),
                .i_a(r_a), .i_b(r_b), .i_angle(r_angle),
                .o_a(w_a[g]), .o_b(w_b[g]), .o_c(w_c[g]),
                .o_angle(w_angle[g]), .o_error(w_error[g]));
        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    function automatic integer rnd;             // round half away from zero
        input real value;
        begin
            rnd = (value >= 0.0) ? $rtoi(value + 0.5) : -$rtoi(-value + 0.5);
        end
    endfunction

    function automatic [31:0] bam;              // radians to BAM
        input real radians;
        real       counts;
        begin
            counts = radians * BAM_PER_RAD;
            if (counts >= 2147483647.5) counts = counts - 4294967296.0;
            if (counts <= -2147483647.5) bam = 32'h8000_0000;
            else                         bam = rnd(counts);
        end
    endfunction

    function automatic real rabs;
        input real value;
        begin
            rabs = (value < 0.0) ? -value : value;
        end
    endfunction

    // Value check: expected is in LSBs (already scaled by S).
    task automatic check;
        input [8*16-1:0] name;
        input integer    index;
        input [W-1:0]    actual;
        input real       expected;
        real             tolerance;
        begin
            tolerance    = 2.0 + rabs(expected) / 65536.0;
            r_test_count = r_test_count + 1;
            if (rabs($itor($signed(actual)) - expected) > tolerance) begin
                r_error_count = r_error_count + 1;
                $display("[FAIL] %0s[%0d] actual %0d expected %f", name, index, $signed(actual), expected);
            end
        end
    endtask

    task automatic check_exact;
        input [8*16-1:0] name;
        input integer    index;
        input [W-1:0]    actual;
        input [W-1:0]    expected;
        begin
            r_test_count = r_test_count + 1;
            if (actual !== expected) begin
                r_error_count = r_error_count + 1;
                $display("[FAIL] %0s[%0d] actual %h expected %h", name, index, actual, expected);
            end
        end
    endtask

    task automatic check_bam;
        input integer index;
        input [31:0]  actual;
        input [31:0]  expected;
        reg   [31:0]  difference;
        begin
            difference   = actual - expected;
            r_test_count = r_test_count + 1;
            if ($signed(difference) > 16384 || $signed(difference) < -16384) begin
                r_error_count = r_error_count + 1;
                $display("[FAIL] T2 phase[%0d] actual %h expected %h", index, actual, expected);
            end
        end
    endtask

    task automatic run;
        input integer m;
        input integer a;
        input integer b;
        input [31:0]  angle;
        begin
            @(negedge i_clk);
            r_a        = a;
            r_b        = b;
            r_angle    = angle;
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
    integer x;
    integer y;
    integer count;
    real    a;
    real    e;
    real    m;
    real    v;
    real    q;

    initial begin
        i_clk         = 1'b0;
        i_rst_n       = 1'b0;
        r_start       = '0;
        r_a           = '0;
        r_b           = '0;
        r_angle       = '0;
        r_test_count  = 0;
        r_error_count = 0;
        repeat (4) @(negedge i_clk);
        i_rst_n = 1'b1;

        // T1: SIN_COS.
        for (i = 0; i < 64; i = i + 1) begin
            a = (-180.0 + 5.625 * i + 0.37) * PI / 180.0;
            run(SC, 0, 0, bam(a));
            check("T1 cos", i, w_a[SC], S * $cos(a));
            check("T1 sin", i, w_b[SC], S * $sin(a));
        end

        // T2: POLAR.
        for (i = 0; i < 60; i = i + 1) begin
            e = -6.0 + (i % 20);
            m = $pow(2.0, e) * S;
            a = (-180.0 + 6.1 * i + 0.5) * PI / 180.0;
            x = rnd(m * $cos(a));
            y = rnd(m * $sin(a));
            run(PO, x, y, 0);
            check("T2 magnitude", i, w_a[PO], $sqrt(1.0 * x * x + 1.0 * y * y));
            check_exact("T2 error", i, w_error[PO], 0);
            if (e >= 0.0) check_bam(i, w_angle[PO], bam($atan2(1.0 * y, 1.0 * x)));
        end
        run(PO, 3 * 65536, 4 * 65536, 0);
        check("T2 3-4-5", 0, w_a[PO], 5.0 * S);
        run(PO, 0, 0, 0);
        check_exact("T2 zero", 0, w_a[PO], 0);
        check_exact("T2 zero angle", 0, w_angle[PO], 0);
        run(PO, MINV, 0, 0);
        check_exact("T2 saturate", 0, w_a[PO], MAXV);
        check_exact("T2 sat error", 0, w_error[PO], 1);

        // T3: EXP, sinh, cosh.
        for (i = 0; i < 41; i = i + 1) begin
            x = rnd((-10.0 + 0.5 * i + 0.013) * S);
            v = x / S;
            run(EX, x, 0, 0);
            check("T3 exp",  i, w_a[EX], S * $exp(v));
            check("T3 sinh", i, w_b[EX], S * $sinh(v));
            check("T3 cosh", i, w_c[EX], S * $cosh(v));
            check_exact("T3 error", i, w_error[EX], 0);
        end
        run(EX, 0, 0, 0);
        check("T3 exp(0)", 0, w_a[EX], S);
        run(EX, 11 * 65536, 0, 0);
        check_exact("T3 overflow", 0, w_a[EX], MAXV);
        check_exact("T3 over error", 0, w_error[EX], 1);
        run(EX, MINV, 0, 0);
        check_exact("T3 underflow", 0, w_a[EX], 0);
        check_exact("T3 cosh sat", 0, w_c[EX], MAXV);
        check_exact("T3 under error", 0, w_error[EX], 1);

        // T4: LN and T5: SQRT on the same inputs.
        for (i = 0; i < 62; i = i + 1) begin
            x = rnd($pow(2.0, -16.0 + 0.5 * i + 0.07) * S);
            v = x / S;
            run(LN, x, 0, 0);
            check("T4 ln", i, w_a[LN], S * $ln(v));
            check_exact("T4 error", i, w_error[LN], 0);
            run(SQ, x, 0, 0);
            check("T5 sqrt", i, w_a[SQ], S * $sqrt(v));
            check_exact("T5 error", i, w_error[SQ], 0);
        end
        run(LN, 65536, 0, 0);
        check("T4 ln(1)", 0, w_a[LN], 0.0);
        run(LN, 0, 0, 0);
        check_exact("T4 ln(0)", 0, w_a[LN], MINV);
        check_exact("T4 ln(0) error", 0, w_error[LN], 1);
        run(LN, -65536, 0, 0);
        check_exact("T4 ln(-1) error", 0, w_error[LN], 1);
        run(SQ, 0, 0, 0);
        check_exact("T5 sqrt(0)", 0, w_a[SQ], 0);
        check_exact("T5 sqrt(0) err", 0, w_error[SQ], 0);
        run(SQ, -1, 0, 0);
        check_exact("T5 sqrt(-) err", 0, w_error[SQ], 1);
        check_exact("T5 sqrt(-)", 0, w_a[SQ], 0);
        run(SQ, MAXV, 0, 0);
        check("T5 sqrt(max)", 0, w_a[SQ], S * $sqrt(2147483647.0 / S));

        // T6: DIVIDE, y / x.
        for (i = 0; i < 80; i = i + 1) begin
            y = rnd($pow(2.0, -8.0 + ((i * 7) % 16) + 0.3) * S);
            x = rnd($pow(2.0, -8.0 + ((i * 5) % 16) + 0.6) * S);
            if (i % 2 == 1) y = -y;
            if (i % 4 >= 2) x = -x;
            q = S * y / x;
            run(DV, y, x, 0);
            if (rabs(q) < 2147483646.0) begin
                check("T6 quotient", i, w_a[DV], q);
                check_exact("T6 error", i, w_error[DV], 0);
            end
            else begin
                check_exact("T6 saturate", i, w_a[DV], (q > 0.0) ? MAXV : MINV);
                check_exact("T6 sat error", i, w_error[DV], 1);
            end
        end
        run(DV, 30000 * 65536, 32768, 0);       // 30000 / 0.5 does not fit
        check_exact("T6 overflow", 0, w_a[DV], MAXV);
        check_exact("T6 over error", 0, w_error[DV], 1);
        run(DV, -3 * 65536, 0, 0);
        check_exact("T6 div0", 0, w_a[DV], MINV);
        check_exact("T6 div0 error", 0, w_error[DV], 1);
        run(DV, 0, 7 * 65536, 0);
        check_exact("T6 zero", 0, w_a[DV], 0);
        check_exact("T6 zero error", 0, w_error[DV], 0);

        // T7: handshake.
        @(negedge i_clk);
        r_a = 2 * 65536;
        r_start[SQ] = 1'b1;
        @(negedge i_clk);
        r_start[SQ] = 1'b0;
        count = 1;
        while (!w_valid[SQ]) begin
            check_exact("T7 busy", count, w_busy[SQ], 1);
            @(negedge i_clk);
            count = count + 1;
        end
        check_exact("T7 latency", 0, count, N + 2);
        check_exact("T7 not busy", 0, w_busy[SQ], 0);
        check("T7 sqrt(2)", 0, w_a[SQ], S * $sqrt(2.0));

        $display("cordic_function_tb: %0d checks, %0d errors", r_test_count, r_error_count);
        if (r_error_count == 0) $display("PASS");
        else                    $display("SIMULATION FAIL");
        $finish;
    end

endmodule

`default_nettype wire
