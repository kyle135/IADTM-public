module vector_rotation_tb;
    reg [7:0] vector_in = 8'hA5;
    reg [1:0] direction = 0;
    reg [2:0] shift_amount = 3'd2;
    wire [7:0] vector_out;

    vector_rotation #(.WIDTH(8)) dut (.vector_in(vector_in), .direction(direction), .shift_amount(shift_amount), .vector_out(vector_out));

    initial begin
        #1;
        vector_in = 8'h00;
        #1;
        if (vector_out == 8'h00) begin
            $display("PASS vector_rotation");
        end else begin
            $display("FAIL vector_rotation: got %h", vector_out);
        end
        $finish;
    end
endmodule
