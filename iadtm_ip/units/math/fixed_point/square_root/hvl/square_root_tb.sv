module square_root_tb;
    localparam integer WIDTH = 8;
    localparam integer RW    = $clog2(WIDTH) + 1;   // square_root's root width

    // root must match the module's port width. It was [4:0] against a 4-bit port, which
    // left bit 4 undriven: Z under xsim, so the check read X and failed (VER-025), while
    // two-state Verilator read 0 and passed.
    reg  [WIDTH-1:0] value;
    wire [RW-1:0]    root;
    integer          v;
    integer          expected;
    integer          errors;

    square_root #(.WIDTH(WIDTH)) dut (.value(value), .root(root));

    initial begin
        errors = 0;
        // Every input: the root is the largest r with r * r <= value.
        for (v = 0; v < (1 << WIDTH); v = v + 1) begin
            value = v[WIDTH-1:0];
            #1;
            expected = 0;
            while ((expected + 1) * (expected + 1) <= v) expected = expected + 1;
            if (root !== expected[RW-1:0]) begin
                errors = errors + 1;
                $display("FAIL value=%0d root=%b expected=%0d", v, root, expected);
            end
        end
        value = 8'd49;
        #1;
        $display("square_root root=%0d", root);
        if (errors == 0 && root === 4'd7) begin
            $display("PASS square_root");
        end else begin
            $display("FAIL square_root (%0d mismatches)", errors);
        end
        $finish;
    end
endmodule
