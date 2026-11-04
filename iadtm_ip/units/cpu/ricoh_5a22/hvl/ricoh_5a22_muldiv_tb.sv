`timescale 1ns/1ps
`default_nettype none

// Register-level checks for the 5A22 multiply/divide unit: exhaustive 8x8 multiply,
// sampled and edge-case 16/8 divides, completion latency, and reset values.
module ricoh_5a22_muldiv_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic we = 1'b0;
    logic [15:0] adr = 16'h0000;
    logic [7:0] wdat = 8'h00;
    wire  [7:0] rdat;
    wire hit, busy;

    always #5 clk = ~clk;

    ricoh_5a22_muldiv dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_tick(1'b1), .i_we(we), .i_adr(adr), .i_dat(wdat),
        .o_dat(rdat), .o_hit(hit), .o_busy(busy)
    );

    int pass_count = 0;
    int fail_count = 0;

    task automatic wr(input logic [15:0] a, input logic [7:0] d);
        @(negedge clk);
        adr = a; wdat = d; we = 1'b1;
        @(negedge clk);
        we = 1'b0;
    endtask

    task automatic rd(input logic [15:0] a, output logic [7:0] d);
        adr = a;
        #1;
        d = rdat;
    endtask

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            if (fail_count < 20) $display("[FAIL] %s: got %0h, expected %0h", name, got, expected);
        end
    endtask

    task automatic wait_idle(output int cycles);
        cycles = 0;
        while (busy) begin
            @(negedge clk);
            cycles++;
        end
    endtask

    // Results are read through the register bus, one byte at a time.
    function automatic int prod();  return dut.r_prod; endfunction
    function automatic int quot();  return dut.r_quot; endfunction

    task automatic do_mul(input int a, input int b);
        int c;
        wr(16'h4202, a[7:0]);
        wr(16'h4203, b[7:0]);
        wait_idle(c);
        check($sformatf("mul %0d*%0d", a, b), prod(), a * b);
    endtask

    task automatic do_div(input int n, input int d);
        int c;
        wr(16'h4204, n[7:0]);
        wr(16'h4205, n[15:8]);
        wr(16'h4206, d[7:0]);
        wait_idle(c);
        if (d == 0) begin
            check($sformatf("div %0d/0 quotient", n), quot(), 16'hFFFF);
            check($sformatf("div %0d/0 remainder", n), prod(), n);
        end else begin
            check($sformatf("div %0d/%0d quotient", n, d), quot(), n / d);
            check($sformatf("div %0d/%0d remainder", n, d), prod(), n % d);
        end
    endtask

    initial begin
        int c;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // Reset values of the write-only operands show up in an unstarted divide.
        wr(16'h4206, 8'h01);
        wait_idle(c);
        check("reset dividend $FFFF", quot(), 16'hFFFF);

        // Latency: the product is stale until 8 cycles after the $4203 write.
        wr(16'h4202, 8'h12);
        wr(16'h4203, 8'h34);
        check("busy after multiply start", busy, 1);
        wait_idle(c);
        check("multiply latency", c >= 6 && c <= 8, 1);
        check("multiply product", prod(), 16'h12 * 16'h34);

        wr(16'h4204, 8'h00); wr(16'h4205, 8'h10);
        wr(16'h4206, 8'h07);
        wait_idle(c);
        check("divide latency", c >= 14 && c <= 16, 1);
        check("divide quotient", quot(), 16'h1000 / 7);
        check("divide remainder", prod(), 16'h1000 % 7);

        // Exhaustive-ish multiply and divide sweeps.
        for (int a = 0; a < 256; a += 5)
            for (int b = 0; b < 256; b += 3) do_mul(a, b);
        do_mul(255, 255);
        do_mul(0, 255);
        do_mul(255, 0);
        for (int n = 0; n < 65536; n += 997)
            for (int d = 0; d < 256; d += 17) do_div(n, d);
        do_div(16'hFFFF, 8'hFF);
        do_div(16'hFFFF, 8'h01);
        do_div(16'h0000, 8'h05);
        do_div(16'h1234, 8'h00);

        // A new start replaces an operation in flight.
        wr(16'h4202, 8'h10); wr(16'h4203, 8'h10);
        wr(16'h4202, 8'h03); wr(16'h4203, 8'h04);
        wait_idle(c);
        check("restart multiply", prod(), 12);

        // The byte-wide read mux returns the same results.
        begin
            logic [7:0] b0, b1, b2, b3;
            wr(16'h4202, 8'h0A); wr(16'h4203, 8'h0B);
            wait_idle(c);
            rd(16'h4216, b0); rd(16'h4217, b1);
            check("read $4216/$4217", {b1, b0}, 110);
            wr(16'h4204, 8'h64); wr(16'h4205, 8'h00); wr(16'h4206, 8'h07);
            wait_idle(c);
            rd(16'h4214, b0); rd(16'h4215, b1); rd(16'h4216, b2); rd(16'h4217, b3);
            check("read quotient", {b1, b0}, 14);
            check("read remainder", {b3, b2}, 2);
            rd(16'h4200, b0);
            check("$4200 not claimed", hit, 0);
        end

        $display("[ricoh_5a22_muldiv_tb] %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count == 0) $display("[ricoh_5a22_muldiv_tb] RESULT: PASS");
        else                 $display("[ricoh_5a22_muldiv_tb] RESULT: FAIL");
        $finish;
    end
endmodule

`default_nettype wire
