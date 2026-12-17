// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//
//
//
// Input: Dividend N, Divisor D and word length n
// Output: Quotient Q and Remainder R
// 1. Initialization of r0 = N (remainder at current state gets the dividend)
// 2.  ri = 2 * 2ri-1 - D
// 3.  for  i <= 1 to (n - 1) do
// 4.      if i <- 1 to (n-l) do
// 5.          Q(i) = 1
// 6.      else if ri < 0 then
// 7.          Q(i) = 0
// 8.          ri = ri + D
// 9.      end if
// 10. end for
//---------------------------------------------------------------------------------------
`default_nettype none
import math_common_pkg::clog2;
module restoring_divide
#(  //-------------------------------------------//--------------------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//--------------------------------------
    parameter integer   D   = 32,                // Datapath width in bits
    parameter integer   S   = clog2(D)          // Shift amount width
)  (//-------------------------------------------//--------------------------------------
    // Inputs                                    // Descriptions
    //-------------------------------------------//--------------------------------------
    input  wire [D-1:0] i_dividend,              // Dividend (numerator)
    input  wire [D-1:0] i_divisor,               // Divisor (denominator)
    input  wire         i_signed_unsigned,       // 0 = unsigned, 1 = signed
    //-------------------------------------------//--------------------------------------
    // Outputs                                   // Descriptions
    //-------------------------------------------//--------------------------------------
    output wire [D-1:0] o_quotient,              // Quotient
    output wire [D-1:0] o_remainder              // Remainder
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    wire  [D-1:0] abs_dividend;                  // Absolute value of Dividend
    wire  [D-1:0] abs_divisor;                   // Absolute value of Divisor
    logic [D-1:0] u_quotient;                    // Quotient
    logic [D-1:0] u_remainder;                   // Remainder
    wire          dividend_sign;                 // The sign of the Dividend
    wire          divisor_sign;                  // The sign of the Divisor
    wire          quotient_sign;                 // The sign of the Quotient




    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign dividend_sign = i_signed_unsigned & i_dividend[D-1];
    assign divisor_sign  = i_signed_unsigned & i_divisor[D-1];
    assign quotient_sign = dividend_sign ^ divisor_sign;

    assign abs_dividend = dividend_sign ? (~i_dividend + 1'b1) : i_dividend;
    assign abs_divisor  = divisor_sign  ? (~i_divisor  + 1'b1) : i_divisor;

    always_comb begin : DIVIDE_CORE
        automatic logic [D  :0] trial_remainder;
        automatic logic [D  :0] temp_remainder;
        automatic logic [D-1:0] temp_quotient;
        automatic integer       j;
        temp_remainder = '0;
        temp_quotient  = '0;
        trial_remainder = '0;
        j = 0;

        if (abs_divisor == {D{1'b0}}) begin
            u_quotient  = {D{1'b1}};
            u_remainder = abs_dividend;
        end else begin
            for (j = D - 1; j >= 0; j = j - 1) begin
                trial_remainder = {temp_remainder[D-1:0], abs_dividend[j]};

               if (trial_remainder >= {1'b0, abs_divisor}) begin
                    temp_remainder = trial_remainder - {1'b0, abs_divisor};
                    temp_quotient[j] = 1'b1;
                end else begin
                    temp_remainder = trial_remainder;
                    temp_quotient[j] = 1'b0;
                end
            end

            u_quotient  = temp_quotient;
            u_remainder = temp_remainder[D-1:0];
        end
    end : DIVIDE_CORE

    assign o_quotient  = quotient_sign ? (~u_quotient + 1'b1)  : u_quotient;
    assign o_remainder = dividend_sign ? (~u_remainder + 1'b1) : u_remainder;

endmodule : restoring_divide
`default_nettype wire

