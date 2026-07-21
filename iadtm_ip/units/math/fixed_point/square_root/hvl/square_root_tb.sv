module square_root_tb;
    reg [7:0] value = 8'd49;
    wire [4:0] root;

    square_root #(.WIDTH(8)) dut (.value(value), .root(root));

    initial begin
        value = 8'd49;
        #1;
        $display("square_root root=%0d", root);
        if (root == 4'd7) begin
            $display("PASS square_root");
        end else begin
            $display("FAIL square_root");
        end
        $finish;
    end
endmodule
