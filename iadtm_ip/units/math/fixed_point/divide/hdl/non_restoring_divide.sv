//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     non_restoring_divide
// File:        non_restoring_divide.sv
// Version:     1.0
//
// Description: Non-Restoring Division
// Algorithm:
// 1. Initialize the remainder to 0 and the quotient to 0.
// 2. For each bit position from the most significant to the least significant:
//    a. Shift the remainder left by 1 bit and bring down the next bit of the dividend.
//    b. If the remainder is non-negative, subtract the divisor from the remainder and set the corresponding bit of the quotient to 1.
//    c. If the remainder is negative, add the divisor to the remainder and set the corresponding bit of the quotient to 0.
// 3. After processing all bits, if the remainder is negative, add the divisor to the remainder to obtain the final remainder.
// 4. The quotient and remainder are now available as outputs.
//
// Let = N 0 0.5 (0.100) and D = 0.75 (0.110)
//
// r0 = N          = 0.100
//    = 2 * r0     = 1.000
//    = 2 * r0 - D = 1.000 - 0.110 = 0.010
// ───────────────────────────────────────────
// r1 = 
//
// ───────────────────────────────────────────
//
//---------------------------------------------------------------------------------------
`default_nettype none
import math_common_pkg::clog2;
module non_restoring_divide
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
    // Internal signals
    //-----------------------------------------------------------------------------------
    wire  [D-1:0] abs_dividend;                 // Absolute value of the dividend
    wire  [D-1:0] abs_divisor;                  // Absolute value of the divisor
    logic [D-1:0] u_quotient;                   // Un-signed quotient
    logic [D-1:0] u_remainder;                  // Un-signed remainder
    wire          dividend_sign;                // Sign of the dividend
    wire          divisor_sign;                 // Sign of the divisor
    wire          quotient_sign;                // Sign of the quotient

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign dividend_sign = i_signed_unsigned & i_dividend[D-1];
    assign divisor_sign  = i_signed_unsigned & i_divisor[D-1];
    assign quotient_sign = dividend_sign ^ divisor_sign;

    assign abs_dividend = dividend_sign ? (~i_dividend + 1'b1) : i_dividend;
    assign abs_divisor  = divisor_sign  ? (~i_divisor  + 1'b1) : i_divisor;

    always_comb begin : DIVIDE_CORE
        automatic logic signed [D:0] temp_remainder;
        automatic logic [D-1:0]      temp_quotient;
        automatic logic signed [D:0] divisor_signed;
        automatic integer            j;
        temp_remainder = '0;
        temp_quotient  = '0;
        divisor_signed = {1'b0, abs_divisor};
        j = 0;

        if (abs_divisor == {D{1'b0}}) begin
            u_quotient  = {D{1'b1}};
            u_remainder = abs_dividend;
        end else begin
            for (j = D - 1; j >= 0; j = j - 1) begin
                if (temp_remainder >= 0) begin
                    temp_remainder = ({temp_remainder[D-1:0], abs_dividend[j]} - divisor_signed);
                end else begin
                    temp_remainder = ({temp_remainder[D-1:0], abs_dividend[j]} + divisor_signed);
                end

                temp_quotient[j] = (temp_remainder >= 0);
            end

            if (temp_remainder < 0) begin
                temp_remainder = temp_remainder + divisor_signed;
            end

            u_quotient  = temp_quotient;
            u_remainder = temp_remainder[D-1:0];
        end
    end : DIVIDE_CORE

    assign o_quotient  = quotient_sign ? (~u_quotient + 1'b1)  : u_quotient;
    assign o_remainder = dividend_sign ? (~u_remainder + 1'b1) : u_remainder;

endmodule : non_restoring_divide
`default_nettype wire
