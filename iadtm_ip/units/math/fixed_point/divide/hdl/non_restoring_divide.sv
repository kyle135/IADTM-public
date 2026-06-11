`default_nettype wire
module non_restoring_divide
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

    always @(*) begin
        logic signed [D:0] temp_remainder;
        logic [D-1:0]      temp_quotient;
        logic signed [D:0] divisor_signed;
        integer            j;

        temp_remainder = '0;
        temp_quotient  = '0;
        divisor_signed = {1'b0, abs_divisor};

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
    end

    assign quotient  = quotient_sign ? (~u_quotient + 1'b1)  : u_quotient;
    assign remainder = dividend_sign ? (~u_remainder + 1'b1) : u_remainder;

endmodule
