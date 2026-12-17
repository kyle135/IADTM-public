// Author: Kyle D. Gilsdorf
// sin_wave_tb: checks all 16 table points (phase = k * 16) and prints PASS sin_wave.
module sin_wave_tb;
    reg  [7:0] phase;
    wire [7:0] sample;
    reg  [7:0] expected [0:15];
    integer    k;
    integer    errors;

    sin_wave #(.WIDTH(8)) dut (.phase(phase), .sample(sample));

    initial begin
        {expected[0], expected[1], expected[2], expected[3], expected[4], expected[5],
          expected[6], expected[7], expected[8], expected[9], expected[10], expected[11],
          expected[12], expected[13], expected[14], expected[15]} =
         {8'h00, 8'h31, 8'h5A, 8'h75, 8'h7F, 8'h75, 8'h5A, 8'h31, 8'h00, 8'hCF, 8'hA6, 8'h8B, 8'h81, 8'h8B, 8'hA6, 8'hCF};
        errors = 0;
        for (k = 0; k < 16; k = k + 1) begin
            phase = k * 16 + 7;   // any low nibble selects the same point
            #1;
            if (sample !== expected[k]) begin
                errors = errors + 1;
                $display("FAIL sin_wave k=%0d sample=%h expected=%h", k, sample, expected[k]);
            end
        end
        if (errors == 0) $display("PASS sin_wave");
        else             $display("FAIL sin_wave (%0d mismatches)", errors);
        $finish;
    end
endmodule
