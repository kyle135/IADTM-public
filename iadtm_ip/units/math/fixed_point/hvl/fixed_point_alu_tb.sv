//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Directed smoke testbench for fixed_point_alu.
//              Ensures each fixed_point_* wrapper is exercised at least once.
// Date:        2026-06-20
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype wire
module fixed_point_alu_tb;

    //-----------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------
    localparam int D = 32;
    localparam int S = $clog2(D);
    localparam int C = $clog2(D+1);
    localparam int R = 2 * D;

    localparam logic [3:0] ALU_OP_ADD_SUB  = 4'h0;
    localparam logic [3:0] ALU_OP_MUL_LO   = 4'h1;
    localparam logic [3:0] ALU_OP_MUL_HI   = 4'h2;
    localparam logic [3:0] ALU_OP_DIV_Q    = 4'h3;
    localparam logic [3:0] ALU_OP_DIV_R    = 4'h4;
    localparam logic [3:0] ALU_OP_SHIFT    = 4'h5;
    localparam logic [3:0] ALU_OP_CLZ      = 4'h6;
    localparam logic [3:0] ALU_OP_CLO      = 4'h7;
    localparam logic [3:0] ALU_OP_COMPARE  = 4'h8;

    //-----------------------------------------------------------------------------
    // DUT Signals
    //-----------------------------------------------------------------------------
    reg  [3:0]   t_operation;
    reg          t_subtract;
    reg          t_carry_in;
    reg          t_signed_unsigned;
    reg          t_shift_direction;
    reg  [S-1:0] t_shift_amount;
    reg  [1:0]   t_shift_type;
    reg  [D-1:0] t_a;
    reg  [D-1:0] t_b;

    wire [D-1:0] t_result;
    wire [D+3:0] t_opcode_out;
    wire [R-1:0] t_multiply_result;
    wire [D-1:0] t_divide_quotient;
    wire [D-1:0] t_divide_remainder;
    wire         t_add_sub_carry_out;
    wire         t_compare_gt;
    wire         t_compare_eq;
    wire         t_compare_lt;
    wire [C-1:0] t_count_leading_zeros;
    wire [C-1:0] t_count_leading_ones;

    integer      t_fail_count;

    //-----------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------
    fixed_point_alu
    #(
        .D ( D ),
        .S ( S ),
        .C ( C ),
        .R ( R )
    )
    u_fixed_point_alu
    (
        .i_operation            ( t_operation            ),
        .i_subtract             ( t_subtract             ),
        .i_carry_in             ( t_carry_in             ),
        .i_signed_unsigned      ( t_signed_unsigned      ),
        .i_shift_direction      ( t_shift_direction      ),
        .i_shift_amount         ( t_shift_amount         ),
        .i_shift_type           ( t_shift_type           ),
        .i_a                    ( t_a                    ),
        .i_b                    ( t_b                    ),
        .o_opcode_out           ( t_opcode_out           ),
        .o_result               ( t_result               ),
        .o_multiply_result      ( t_multiply_result      ),
        .o_divide_quotient      ( t_divide_quotient      ),
        .o_divide_remainder     ( t_divide_remainder     ),
        .o_add_sub_carry_out    ( t_add_sub_carry_out    ),
        .o_compare_gt           ( t_compare_gt           ),
        .o_compare_eq           ( t_compare_eq           ),
        .o_compare_lt           ( t_compare_lt           ),
        .o_count_leading_zeros  ( t_count_leading_zeros  ),
        .o_count_leading_ones   ( t_count_leading_ones   )
    );

    //-----------------------------------------------------------------------------
    // Reference Functions
    //-----------------------------------------------------------------------------
    function automatic [C-1:0] f_ref_clz(input [D-1:0] i_val);
        integer i;
        reg found;
        begin
            f_ref_clz = {C{1'b0}};
            found = 1'b0;
            for (i = D-1; i >= 0; i = i - 1) begin
                if (!found) begin
                    if (i_val[i] == 1'b0)
                        f_ref_clz = f_ref_clz + {{(C-1){1'b0}}, 1'b1};
                    else
                        found = 1'b1;
                end
            end
        end
    endfunction

    function automatic [C-1:0] f_ref_clo(input [D-1:0] i_val);
        integer i;
        reg found;
        begin
            f_ref_clo = {C{1'b0}};
            found = 1'b0;
            for (i = D-1; i >= 0; i = i - 1) begin
                if (!found) begin
                    if (i_val[i] == 1'b1)
                        f_ref_clo = f_ref_clo + {{(C-1){1'b0}}, 1'b1};
                    else
                        found = 1'b1;
                end
            end
        end
    endfunction

    task automatic p_check_d(
        input [255:0] i_name,
        input [D-1:0] i_got,
        input [D-1:0] i_exp
    );
        begin
            if (i_got !== i_exp) begin
                t_fail_count = t_fail_count + 1;
                $display("[FAIL] %0s got=0x%08h exp=0x%08h", i_name, i_got, i_exp);
            end else begin
                $display("[PASS] %0s", i_name);
            end
        end
    endtask

    task automatic p_check_1(
        input [255:0] i_name,
        input         i_got,
        input         i_exp
    );
        begin
            if (i_got !== i_exp) begin
                t_fail_count = t_fail_count + 1;
                $display("[FAIL] %0s got=%0b exp=%0b", i_name, i_got, i_exp);
            end else begin
                $display("[PASS] %0s", i_name);
            end
        end
    endtask

    task automatic p_check_flags_nzcv(
        input [255:0] i_name,
        input         i_n,
        input         i_z,
        input         i_c,
        input         i_v
    );
        begin
            p_check_d(i_name, {{(D-4){1'b0}}, t_opcode_out[D+3:D]}, {28'h0, i_n, i_z, i_c, i_v});
        end
    endtask

    //-----------------------------------------------------------------------------
    // Directed Stimulus
    //-----------------------------------------------------------------------------
    initial begin
        t_fail_count       = 0;
        t_operation        = 4'h0;
        t_subtract         = 1'b0;
        t_carry_in         = 1'b0;
        t_signed_unsigned  = 1'b0;
        t_shift_direction  = 1'b0;
        t_shift_amount     = {S{1'b0}};
        t_shift_type       = 2'b00;
        t_a                = {D{1'b0}};
        t_b                = {D{1'b0}};

        // 1) Add/Sub wrapper
        t_a         = 32'd5;
        t_b         = 32'd7;
        t_subtract  = 1'b0;
        t_carry_in  = 1'b0;
        t_operation = ALU_OP_ADD_SUB;
        #1;
        p_check_d("add_result", t_result, 32'd12);
        p_check_d("add_opcode_out_result", t_opcode_out[D-1:0], 32'd12);
        p_check_d("add_opcode_out_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]}, 32'h0000_0000);

        t_a         = 32'd10;
        t_b         = 32'd3;
        t_subtract  = 1'b1;
        t_carry_in  = 1'b0;
        t_operation = ALU_OP_ADD_SUB;
        #1;
        p_check_d("subtract_result", t_result, 32'd7);
        p_check_d("subtract_opcode_out_result", t_opcode_out[D-1:0], 32'd7);
        p_check_d("subtract_opcode_out_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]}, 32'h0000_0002);

        // 2) Multiply wrapper
        t_a               = 32'd6;
        t_b               = 32'd7;
        t_subtract        = 1'b0;
        t_operation       = ALU_OP_MUL_LO;
        #1;
        p_check_d("multiply_low", t_result, 32'd42);
        p_check_d("multiply_hi_zero", t_multiply_result[63:32], 32'd0);
        p_check_d("multiply_low_opcode_out", t_opcode_out[D-1:0], 32'd42);
        p_check_d("multiply_low_opcode_out_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]}, 32'h0000_0000);

        // 2b) Multiply high result selection
        t_a               = 32'hFFFF_0000;
        t_b               = 32'h0001_0000;
        t_operation       = ALU_OP_MUL_HI;
        #1;
        p_check_d("multiply_high_select", t_result, t_multiply_result[63:32]);
        p_check_flags_nzcv("multiply_high_flags_nzcv", t_result[D-1], (t_result == {D{1'b0}}), 1'b0, 1'b0);

        // 3) Divide wrapper
        t_a         = 32'd20;
        t_b         = 32'd3;
        t_operation = ALU_OP_DIV_Q;
        #1;
        p_check_d("divide_quotient_mux", t_result, t_divide_quotient);
        p_check_d("divide_quotient_opcode_out", t_opcode_out[D-1:0], t_divide_quotient);
        p_check_d("divide_quotient_opcode_out_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]},
            {28'h0, t_divide_quotient[D-1], (t_divide_quotient == {D{1'b0}}), 1'b0, 1'b0});

        t_operation = ALU_OP_DIV_R;
        #1;
        p_check_d("divide_remainder_mux", t_result, t_divide_remainder);
        p_check_d("divide_remainder_opcode_out", t_opcode_out[D-1:0], t_divide_remainder);
        p_check_d("divide_remainder_opcode_out_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]},
            {28'h0, t_divide_remainder[D-1], (t_divide_remainder == {D{1'b0}}), 1'b0, 1'b0});

        // 3b) Divide-by-zero condition should raise C in packed NZCV
        t_a         = 32'h1234_5678;
        t_b         = 32'h0000_0000;
        t_operation = ALU_OP_DIV_Q;
        #1;
        p_check_1("divide_by_zero_flag_c", t_opcode_out[D+1], 1'b1);

        // 4) Shift/Rotate wrapper (logical left shift)
        t_a               = 32'h0000_0001;
        t_shift_direction = 1'b0;
        t_shift_amount    = 5'd3;
        t_shift_type      = 2'b00;
        t_operation       = ALU_OP_SHIFT;
        #1;
        p_check_d("shift_left_logical", t_result, 32'h0000_0008);
        p_check_d("shift_opcode_out", t_opcode_out[D-1:0], 32'h0000_0008);
        p_check_d("shift_opcode_out_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]}, 32'h0000_0000);

        // 5) CLZ wrapper
        t_a         = 32'h00F0_0000;
        t_operation = ALU_OP_CLZ;
        #1;
        p_check_d("count_leading_zeros", t_result, {{(D-C){1'b0}}, f_ref_clz(t_a)});
        p_check_d("clz_opcode_out", t_opcode_out[D-1:0], {{(D-C){1'b0}}, f_ref_clz(t_a)});
        p_check_d("clz_opcode_out_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]}, 32'h0000_0000);

        // 6) CLO wrapper
        t_a         = 32'hFFF0_0000;
        t_operation = ALU_OP_CLO;
        #1;
        p_check_d("count_leading_ones", t_result, {{(D-C){1'b0}}, f_ref_clo(t_a)});
        p_check_d("clo_opcode_out", t_opcode_out[D-1:0], {{(D-C){1'b0}}, f_ref_clo(t_a)});
        p_check_d("clo_opcode_out_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]}, 32'h0000_0000);

        // 7) Compare wrapper
        t_a         = 32'd9;
        t_b         = 32'd11;
        t_operation = ALU_OP_COMPARE;
        #1;
        p_check_1("compare_gt", t_compare_gt, 1'b0);
        p_check_1("compare_eq", t_compare_eq, 1'b0);
        p_check_1("compare_lt", t_compare_lt, 1'b1);
        p_check_d("compare_encode", t_result, 32'h0000_0001);
        p_check_d("compare_opcode_out_result", t_opcode_out[D-1:0], 32'h0000_0001);
        p_check_d("compare_opcode_out_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]}, 32'h0000_0008);

        // 8) Invalid opcode defaults to zeroed output
        t_operation = 4'hF;
        #1;
        p_check_d("invalid_opcode_result", t_result, 32'h0000_0000);
        p_check_d("invalid_opcode_flags", {{(D-4){1'b0}}, t_opcode_out[D+3:D]}, 32'h0000_0000);

        if (t_fail_count == 0) begin
            $display("[fixed_point_alu_tb] SIMULATION PASS");
        end else begin
            $display("[fixed_point_alu_tb] SIMULATION FAIL count=%0d", t_fail_count);
            $fatal(1);
        end
    end

endmodule : fixed_point_alu_tb
`default_nettype wire
