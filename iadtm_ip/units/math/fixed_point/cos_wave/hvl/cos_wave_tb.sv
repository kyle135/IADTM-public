module cos_wave_tb;
    reg [7:0] phase = 8'h00;
    wire [7:0] sample;

    cos_wave #(.WIDTH(8)) dut (.phase(phase), .sample(sample));

    initial begin
        phase = 8'h80;
        #1;
        $display("cos_wave sample=%h", sample);
        if (sample == 8'hE0) begin
            $display("PASS cos_wave");
        end else begin
            $display("FAIL cos_wave");
        end
        $finish;
    end
endmodule
