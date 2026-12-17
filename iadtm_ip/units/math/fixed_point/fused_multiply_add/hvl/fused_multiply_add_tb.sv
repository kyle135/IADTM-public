// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module fused_multiply_add_tb;

    localparam integer D = 8;
    localparam integer R = 2*D;

    reg  [D-1:0] i_multiplicand;
    reg  [D-1:0] i_multiplier;
    reg  [R-1:0] i_addend;
    reg          i_signed_unsigned;
    wire [R-1:0] o_result;
    wire         o_overflow;

    integer r_test_count;
    integer r_error_count;
    integer r_test_index;

    fused_multiply_add
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( D                 )) // Multiplicand width
    u_dut                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Operands                                // Descriptions
        //-----------------------------------------//------------------------------------
        .i_multiplicand     ( i_multiplicand    ), // Multiplicand
        .i_multiplier       ( i_multiplier      ), // Multiplier
        .i_addend           ( i_addend          ), // Product-scale addend
        .i_signed_unsigned  ( i_signed_unsigned ), // Arithmetic mode
        //-----------------------------------------//------------------------------------
        // Results                                 // Descriptions
        //-----------------------------------------//------------------------------------
        .o_result           ( o_result          ), // Fused result
        .o_overflow         ( o_overflow        ));// Overflow indication

    task automatic check_case;
        input reg         mode;
        input reg [D-1:0] multiplicand;
        input reg [D-1:0] multiplier;
        input reg [R-1:0] addend;

        reg signed [D-1:0] signed_multiplicand;
        reg signed [D-1:0] signed_multiplier;
        reg signed [R-1:0] signed_addend;
        reg signed [R-1:0] signed_product;
        reg signed [R:0]   signed_sum;
        reg        [R:0]   unsigned_sum;
        reg        [R-1:0] expected_result;
        reg                expected_overflow;
        begin
            i_signed_unsigned = mode;
            i_multiplicand = multiplicand;
            i_multiplier = multiplier;
            i_addend = addend;

            signed_multiplicand = multiplicand;
            signed_multiplier = multiplier;
            signed_addend = addend;
            signed_product = signed_multiplicand * signed_multiplier;
            signed_sum = {signed_product[R-1], signed_product}
                       + {signed_addend[R-1], signed_addend};
            unsigned_sum = ({1'b0, multiplicand} * {1'b0, multiplier})
                         + {1'b0, addend};

            if (mode) begin
                expected_result = signed_sum[R-1:0];
                expected_overflow = signed_sum[R] ^ signed_sum[R-1];
            end
            else begin
                expected_result = unsigned_sum[R-1:0];
                expected_overflow = unsigned_sum[R];
            end

            #1;
            r_test_count = r_test_count + 1;
            if ((o_result !== expected_result) ||
                (o_overflow !== expected_overflow)) begin
                $error("mode=%0d a=%h b=%h c=%h: got %h/%b expected %h/%b",
                       mode, multiplicand, multiplier, addend, o_result, o_overflow,
                       expected_result, expected_overflow);
                r_error_count = r_error_count + 1;
            end
        end
    endtask

    initial begin : TEST_SEQUENCE
        r_test_count = 0;
        r_error_count = 0;

        check_case(1'b0, 8'h00, 8'h00, 16'h0000);
        check_case(1'b0, 8'hff, 8'hff, 16'h0000);
        check_case(1'b0, 8'hff, 8'hff, 16'hffff);
        check_case(1'b0, 8'h02, 8'h03, 16'hfffa);
        check_case(1'b1, 8'hff, 8'h02, 16'h0003);
        check_case(1'b1, 8'h80, 8'h7f, 16'h0000);
        check_case(1'b1, 8'h7f, 8'h7f, 16'h7fff);
        check_case(1'b1, 8'h80, 8'h80, 16'h4000);

        for (r_test_index = 0; r_test_index < 2000; r_test_index = r_test_index + 1) begin
            check_case($urandom, $urandom, $urandom, $urandom);
        end

        if (r_error_count == 0) begin
            $display("[fused_multiply_add_tb] SIMULATION PASS (%0d cases)", r_test_count);
        end
        else begin
            $fatal(1, "[fused_multiply_add_tb] SIMULATION FAIL (%0d of %0d cases)",
                   r_error_count, r_test_count);
        end
        $finish;
    end : TEST_SEQUENCE

endmodule : fused_multiply_add_tb

`default_nettype wire