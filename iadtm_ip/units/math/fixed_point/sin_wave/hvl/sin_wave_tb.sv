module sin_wave_tb;
    reg [7:0] phase = 8'h00;
    wire [7:0] sample;

    sin_wave #(.WIDTH(8)) dut (.phase(phase), .sample(sample));

    initial begin
        phase = 8'h40;
        #1;
        $display("sin_wave sample=%h", sample);
        if (sample == 8'h60) begin
            $display("PASS sin_wave");
        end else begin
            $display("FAIL sin_wave");
        end
        $finish;
    end
endmodule
