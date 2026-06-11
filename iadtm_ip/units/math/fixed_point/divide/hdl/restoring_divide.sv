`default_nettype wire
module restoring_divide
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D   = 32,               // Datapath width in bits
    parameter integer   S   = $clog2(D)         // Shift amount width
)  (//-------------------------------------------//----------------------------
    // Inputs                                    // Descriptions
    //-------------------------------------------//----------------------------
    input  wire [D-1:0] dividend,               // Dividend (numerator)
    input  wire [D-1:0] divisor,                // Divisor (denominator)
    input  wire         signed_unsigned,        // 0 = unsigned, 1 = signed
    //-------------------------------------------//----------------------------
    // Outputs                                   // Descriptions
    //-------------------------------------------//----------------------------
    output wire [D-1:0] quotient,               // Quotient
    output wire [D-1:0] remainder               // Remainder
);

    wire [D-1:0] abs_dividend;
    wire [D-1:0] abs_divisor;
    logic [D-1:0] u_quotient;
    logic [D-1:0] u_remainder;
    wire         dividend_sign;
    wire         divisor_sign;
    wire         quotient_sign;

    assign dividend_sign = signed_unsigned & dividend[D-1];
    assign divisor_sign  = signed_unsigned & divisor[D-1];
    assign quotient_sign = dividend_sign ^ divisor_sign;

    assign abs_dividend = dividend_sign ? (~dividend + 1'b1) : dividend;
    assign abs_divisor  = divisor_sign  ? (~divisor  + 1'b1) : divisor;

    always_comb begin
        logic [D:0] trial_remainder;
        logic [D:0] temp_remainder;
        logic [D-1:0] temp_quotient;
        integer j;

        temp_remainder = '0;
        temp_quotient  = '0;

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
    end

    assign quotient  = quotient_sign ? (~u_quotient + 1'b1)  : u_quotient;
    assign remainder = dividend_sign ? (~u_remainder + 1'b1) : u_remainder;

endmodule
