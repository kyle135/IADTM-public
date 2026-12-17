// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module mot_68000_condition_tb;
    logic [3:0] cond;
    logic n;
    logic z;
    logic v;
    logic c;
    logic result;
    integer condition_index;
    integer flag_index;

    mot_68000_condition_unit dut (
        .i_cond ( cond   ),
        .i_n    ( n      ),
        .i_z    ( z      ),
        .i_v    ( v      ),
        .i_c    ( c      ),
        .o_true ( result )
    );

    function automatic logic expected_condition(input logic [3:0] code,
                                                  input logic fn,
                                                  input logic fz,
                                                  input logic fv,
                                                  input logic fc);
        case (code)
            4'h0: expected_condition = 1'b1;
            4'h1: expected_condition = 1'b0;
            4'h2: expected_condition = !fc && !fz;
            4'h3: expected_condition = fc || fz;
            4'h4: expected_condition = !fc;
            4'h5: expected_condition = fc;
            4'h6: expected_condition = !fz;
            4'h7: expected_condition = fz;
            4'h8: expected_condition = !fv;
            4'h9: expected_condition = fv;
            4'hA: expected_condition = !fn;
            4'hB: expected_condition = fn;
            4'hC: expected_condition = (fn == fv);
            4'hD: expected_condition = (fn != fv);
            4'hE: expected_condition = !fz && (fn == fv);
            4'hF: expected_condition = fz || (fn != fv);
            default: expected_condition = 1'b0;
        endcase
    endfunction

    initial begin
        for (flag_index = 0; flag_index < 5; flag_index = flag_index + 1) begin
            {n, z, v, c} = flag_index[3:0];
            for (condition_index = 0; condition_index < 16; condition_index = condition_index + 1) begin
                cond = condition_index[3:0];
                #1;
                if (result !== expected_condition(cond, n, z, v, c))
                    $fatal(1, "condition %h flags N=%b Z=%b V=%b C=%b got %b",
                           cond, n, z, v, c, result);
            end
        end
        $display("[mot_68000_condition_tb] PASS: all 16 conditions across five flag combinations");
        $finish;
    end
endmodule : mot_68000_condition_tb
`default_nettype wire
