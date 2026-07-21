module square_root_tb;
    reg [7:0] value = 8'd49;
    wire [4:0] root;

    square_root #(.WIDTH(8)) dut (.value(value), .root(root));

    initial begin
        #1;
        if (root == 5'd7) begin
            $display("PASS square_root");
        end else begin
            $display("FAIL square_root");
        end
        $finish;
    end
endmodule
