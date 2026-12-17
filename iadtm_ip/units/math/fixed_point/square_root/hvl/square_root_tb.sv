// Author: Kyle D. Gilsdorf
//-----------------------------------------------------------------------------
// square_root_tb: every input of an 8-bit and a 16-bit instance is checked against
// floor(sqrt(value)), computed here by search. Prints PASS square_root or FAIL.
//-----------------------------------------------------------------------------
module square_root_tb;
    localparam integer W8   = 8;
    localparam integer RW8  = (W8 + 1) / 2;
    localparam integer W16  = 16;
    localparam integer RW16 = (W16 + 1) / 2;

    reg  [W8-1:0]   value8;
    wire [RW8-1:0]  root8;
    reg  [W16-1:0]  value16;
    wire [RW16-1:0] root16;
    integer         v;
    integer         expected;
    integer         errors;

    square_root #(.WIDTH(W8))  dut8  (.value(value8),  .root(root8));
    square_root #(.WIDTH(W16)) dut16 (.value(value16), .root(root16));

    initial begin
        errors   = 0;
        expected = 0;
        // 8-bit: every input
        for (v = 0; v < (1 << W8); v = v + 1) begin
            value8 = v[W8-1:0];
            #1;
            while ((expected + 1) * (expected + 1) <= v) expected = expected + 1;
            if (root8 !== expected[RW8-1:0]) begin
                errors = errors + 1;
                $display("FAIL W=8 value=%0d root=%0d expected=%0d", v, root8, expected);
            end
        end
        // 16-bit: every input (expected only grows, so the search is cumulative)
        expected = 0;
        for (v = 0; v < (1 << W16); v = v + 1) begin
            value16 = v[W16-1:0];
            #1;
            while ((expected + 1) * (expected + 1) <= v) expected = expected + 1;
            if (root16 !== expected[RW16-1:0]) begin
                errors = errors + 1;
                if (errors < 20)
                    $display("FAIL W=16 value=%0d root=%0d expected=%0d", v, root16, expected);
            end
        end
        if (errors == 0) $display("PASS square_root");
        else             $display("FAIL square_root (%0d mismatches)", errors);
        $finish;
    end
endmodule
