// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

//---------------------------------------------------------------------------------------
// One PIPELINE = 1 unit at width D, given a new operation every clock. The expected values
// are worked out at 2*D+2 bits from the operands three clocks back.
//---------------------------------------------------------------------------------------
module fused_multiply_add_pipe_check
#(  parameter integer D = 8
)(  input  wire i_clk,
    output reg  o_done,
    output int  o_checks,
    output int  o_errors
);
    localparam integer CASES   = 20000;
    localparam integer LATENCY = 3;
    localparam integer E       = 2*D + 2;

    typedef struct packed {
        logic           mode;
        logic [D-1:0]   a;
        logic [D-1:0]   b;
        logic [2*D-1:0] c;
    } op_t;

    op_t                r_op;
    op_t                r_sent [0:LATENCY-1];
    int                 r_count;
    wire [2*D-1:0]      w_result;
    wire                w_overflow;

    fused_multiply_add #( .D ( D ), .PIPELINE ( 1'b1 ) ) u_dut
    (   .i_clk             ( i_clk      ),
        .i_multiplicand    ( r_op.a     ),
        .i_multiplier      ( r_op.b     ),
        .i_addend          ( r_op.c     ),
        .i_signed_unsigned ( r_op.mode  ),
        .o_result          ( w_result   ),
        .o_overflow        ( w_overflow ));

    // Half the operands are a boundary value: 0, 1, all ones, the most negative, the most
    // positive
    function automatic logic [2*D-1:0] pick(input int width);
        logic [2*D-1:0] v, mask;
        mask = {(2*D){1'b1}} >> (2*D - width);
        for (int k = 0; k < 2*D; k++) v[k] = 1'($urandom);
        case ($urandom_range(9))
            0:       v = '0;
            1:       v = (2*D)'(1);
            2:       v = '1;
            3:       v = (2*D)'(1) << (width-1);
            4:       v = ~((2*D)'(1) << (width-1));
            default: ;
        endcase
        return v & mask;
    endfunction

    function automatic logic signed [E-1:0] extend(input logic [2*D-1:0] v, input int width, input logic mode);
        logic [E-1:0] x;
        x = E'(v);
        if (mode && v[width-1]) x |= {E{1'b1}} << width;
        return x;
    endfunction

    initial begin
        o_done = 1'b0; o_checks = 0; o_errors = 0; r_count = 0; r_op = '0;
    end

    always @(posedge i_clk) if (!o_done) begin
        if (r_count >= LATENCY) begin
            op_t                 op;
            logic signed [E-1:0] sum;
            logic                overflow;
            op       = r_sent[LATENCY-1];
            sum      = extend((2*D)'(op.a), D, op.mode) * extend((2*D)'(op.b), D, op.mode)
                     + extend(op.c, 2*D, op.mode);
            overflow = op.mode ? (sum[2*D] ^ sum[2*D-1]) : sum[2*D];
            o_checks = o_checks + 1;
            if (w_result !== sum[2*D-1:0] || w_overflow !== overflow) begin
                o_errors = o_errors + 1;
                if (o_errors < 5)
                    $display("D=%0d mode=%0d a=%h b=%h c=%h: got %h/%b expected %h/%b", D, op.mode,
                             op.a, op.b, op.c, w_result, w_overflow, sum[2*D-1:0], overflow);
            end
        end
        r_sent[0] <= r_op;
        for (int k = 1; k < LATENCY; k++) r_sent[k] <= r_sent[k-1];
        r_op    <= '{mode: 1'($urandom), a: D'(pick(D)), b: D'(pick(D)), c: pick(2*D)};
        r_count <= r_count + 1;
        if (o_checks == CASES) o_done <= 1'b1;
    end
endmodule : fused_multiply_add_pipe_check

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
        .i_clk              ( 1'b0              ), // Not used by the combinational version
        .i_multiplicand     ( i_multiplicand    ), // Multiplicand
        .i_multiplier       ( i_multiplier      ), // Multiplier
        .i_addend           ( i_addend          ), // Product-scale addend
        .i_signed_unsigned  ( i_signed_unsigned ), // Arithmetic mode
        //-----------------------------------------//------------------------------------
        // Results                                 // Descriptions
        //-----------------------------------------//------------------------------------
        .o_result           ( o_result          ), // Fused result
        .o_overflow         ( o_overflow        ));// Overflow indication

    //-----------------------------------------------------------------------------------
    // PIPELINE = 1: a new operation every clock, at several widths
    //-----------------------------------------------------------------------------------
    localparam integer WIDTHS = 6;
    localparam integer WIDTH [0:WIDTHS-1] = '{1, 2, 5, 8, 32, 40};

    reg                 r_clk = 1'b0;
    wire [WIDTHS-1:0]   w_done;
    integer             r_pipe_errors [0:WIDTHS-1];
    integer             r_pipe_checks [0:WIDTHS-1];

    always #5 r_clk = ~r_clk;

    for (genvar gw = 0; gw < WIDTHS; gw++) begin : gen_width
        fused_multiply_add_pipe_check #( .D ( WIDTH[gw] ) ) u_check
        (   .i_clk    ( r_clk             ),
            .o_done   ( w_done[gw]        ),
            .o_checks ( r_pipe_checks[gw] ),
            .o_errors ( r_pipe_errors[gw] ));
    end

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

        wait (&w_done);
        for (int k = 0; k < WIDTHS; k++) begin
            $display("[fused_multiply_add_tb] pipeline, D = %0d: %0d cases, %0d errors",
                     WIDTH[k], r_pipe_checks[k], r_pipe_errors[k]);
            r_test_count  = r_test_count  + r_pipe_checks[k];
            r_error_count = r_error_count + r_pipe_errors[k];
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