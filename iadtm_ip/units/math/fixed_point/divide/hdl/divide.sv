//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   divide
// Top:         divide (behavioral reference)
// Modeling:    Combinational (synthesis operators)
// Description: D-bit divider wrapper supporting 6 architectural options.
//              Synthesis-driven: tool selects implementation based on TOP parameter.
//              All architectures support both signed and unsigned modes.
//
// Parameters:
//   D   — Input/output width in bits (default 32)
//   TOP — Architecture selector: "behavioral", "restoring", "non_restoring",
//         "radix4_srt", "newton_raphson", "goldschmidt", "digit_recurrence"
//         (default "behavioral")
//   RADIX — Radix for digit_recurrence only (default 4)
//
// Ports:
//   dividend [D-1:0]      — Dividend (numerator)
//   divisor [D-1:0]       — Divisor (denominator, must != 0)
//   signed_unsigned       — 0 = unsigned, 1 = signed two's complement
//   quotient [D-1:0]      — Quotient output
//   remainder [D-1:0]     — Remainder output
//---------------------------------------------------------------------------------------
`default_nettype none
module divide
#(  //-------------------------------------------//--------------------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//--------------------------------------
    parameter integer     D     = 32,            // Datapath width in bits
    parameter [8*20-1:0] TOP   = "behavioral",  // Architecture selector
    parameter integer     RADIX = 4              // Radix for digit_recurrence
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
    localparam [8*20-1:0] TOP_RESTORING       = "restoring";
    localparam [8*20-1:0] TOP_NON_RESTORING   = "non_restoring";
    localparam [8*20-1:0] TOP_RADIX4_SRT      = "radix4_srt";
    localparam [8*20-1:0] TOP_NEWTON_RAPHSON  = "newton_raphson";
    localparam [8*20-1:0] TOP_GOLDSCHMIDT     = "goldschmidt";
    localparam [8*20-1:0] TOP_DIGIT_RECURRENCE= "digit_recurrence";

    wire [D-1:0] w_restoring_q;
    wire [D-1:0] w_restoring_r;
    wire [D-1:0] w_non_restoring_q;
    wire [D-1:0] w_non_restoring_r;
    wire [D-1:0] w_radix4_srt_q;
    wire [D-1:0] w_radix4_srt_r;
    wire [D-1:0] w_newton_raphson_q;
    wire [D-1:0] w_newton_raphson_r;
    wire [D-1:0] w_goldschmidt_q;
    wire [D-1:0] w_goldschmidt_r;
    wire [D-1:0] w_digit_recurrence_q;
    wire [D-1:0] w_digit_recurrence_r;
    logic [D-1:0] c_q_unsigned;
    logic [D-1:0] c_r_unsigned;
    wire [D-1:0] w_abs_dividend;
    wire [D-1:0] w_abs_divisor;
    wire [D-1:0] w_q_signed;
    wire [D-1:0] w_r_signed;
    wire         w_dividend_sign;
    wire         w_divisor_sign;
    wire         w_quotient_sign;
    wire         w_signed_overflow;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_dividend_sign = i_signed_unsigned & i_dividend[D-1];
    assign w_divisor_sign  = i_signed_unsigned & i_divisor[D-1];
    assign w_quotient_sign = w_dividend_sign ^ w_divisor_sign;

    assign w_abs_dividend = w_dividend_sign ? (~i_dividend + 1'b1) : i_dividend;
    assign w_abs_divisor  = w_divisor_sign  ? (~i_divisor  + 1'b1) : i_divisor;

    assign w_signed_overflow = i_signed_unsigned &&
                               (i_dividend == {1'b1, {(D-1){1'b0}}}) &&
                               (i_divisor  == {D{1'b1}});

    assign w_q_signed = w_signed_overflow ? {1'b1, {(D-1){1'b0}}} :
                        (w_quotient_sign ? (~c_q_unsigned + 1'b1) : c_q_unsigned);

    assign w_r_signed = w_signed_overflow ? {D{1'b0}} :
                        (w_dividend_sign ? (~c_r_unsigned + 1'b1) : c_r_unsigned);

    assign o_quotient = (i_divisor == 0) ? {D{1'b1}} :
                        (i_dividend == 0) ? {D{1'b0}} :
                        (i_signed_unsigned ? w_q_signed : c_q_unsigned);

    assign o_remainder = (i_divisor == 0) ? i_dividend :
                         (i_dividend == 0) ? {D{1'b0}} :
                         (i_signed_unsigned ? w_r_signed : c_r_unsigned);

    restoring_divide
    #(  //--------------------------------------//---------------------------------------
        // Parameters                           // Descriptions
        //--------------------------------------//---------------------------------------
        .D                ( D                )) // Datapath width in bits
    u_restoring                                  //---------------------------------------
    (   //--------------------------------------//---------------------------------------
        // Operands and control                 // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .i_dividend       ( w_abs_dividend   ), // [D] Dividend magnitude
        .i_divisor        ( w_abs_divisor    ), // [D] Divisor magnitude
        .i_signed_unsigned( 1'b0             ), // [1] Force unsigned in leaf
        //--------------------------------------//---------------------------------------
        // Results                              // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .o_quotient       ( w_restoring_q    ), // [D] Quotient
        .o_remainder      ( w_restoring_r    ));// [D] Remainder

    non_restoring_divide
    #(  //--------------------------------------//---------------------------------------
        // Parameters                           // Descriptions
        //--------------------------------------//---------------------------------------
        .D                ( D                )) // Datapath width in bits
    u_non_restoring                              //---------------------------------------
    (   //--------------------------------------//---------------------------------------
        // Operands and control                 // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .i_dividend       ( w_abs_dividend   ), // [D] Dividend magnitude
        .i_divisor        ( w_abs_divisor    ), // [D] Divisor magnitude
        .i_signed_unsigned( 1'b0             ), // [1] Force unsigned in leaf
        //--------------------------------------//---------------------------------------
        // Results                              // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .o_quotient       ( w_non_restoring_q), // [D] Quotient
        .o_remainder      ( w_non_restoring_r));// [D] Remainder

    radix4_srt_divide
    #(  //--------------------------------------//---------------------------------------
        // Parameters                           // Descriptions
        //--------------------------------------//---------------------------------------
        .D                ( D                )) // Datapath width in bits
    u_radix4_srt                                 //---------------------------------------
    (   //--------------------------------------//---------------------------------------
        // Operands and control                 // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .i_dividend       ( w_abs_dividend   ), // [D] Dividend magnitude
        .i_divisor        ( w_abs_divisor    ), // [D] Divisor magnitude
        .i_signed_unsigned( 1'b0             ), // [1] Force unsigned in leaf
        //--------------------------------------//---------------------------------------
        // Results                              // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .o_quotient       ( w_radix4_srt_q   ), // [D] Quotient
        .o_remainder      ( w_radix4_srt_r   ));// [D] Remainder

    newton_raphson_divide
    #(  //--------------------------------------//---------------------------------------
        // Parameters                           // Descriptions
        //--------------------------------------//---------------------------------------
        .D                ( D                )) // Datapath width in bits
    u_newton_raphson                             //---------------------------------------
    (   //--------------------------------------//---------------------------------------
        // Operands and control                 // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .i_dividend       ( w_abs_dividend   ), // [D] Dividend magnitude
        .i_divisor        ( w_abs_divisor    ), // [D] Divisor magnitude
        .i_signed_unsigned( 1'b0             ), // [1] Force unsigned in leaf
        //--------------------------------------//---------------------------------------
        // Results                              // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .o_quotient       ( w_newton_raphson_q),// [D] Quotient
        .o_remainder      ( w_newton_raphson_r));// [D] Remainder

    goldschmidt_divide
    #(  //--------------------------------------//---------------------------------------
        // Parameters                           // Descriptions
        //--------------------------------------//---------------------------------------
        .D                ( D                )) // Datapath width in bits
    u_goldschmidt                                //---------------------------------------
    (   //--------------------------------------//---------------------------------------
        // Operands and control                 // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .i_dividend       ( w_abs_dividend   ), // [D] Dividend magnitude
        .i_divisor        ( w_abs_divisor    ), // [D] Divisor magnitude
        .i_signed_unsigned( 1'b0             ), // [1] Force unsigned in leaf
        //--------------------------------------//---------------------------------------
        // Results                              // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .o_quotient       ( w_goldschmidt_q  ), // [D] Quotient
        .o_remainder      ( w_goldschmidt_r  ));// [D] Remainder

    digit_recurrence_divide
    #(  //--------------------------------------//---------------------------------------
        // Parameters                           // Descriptions
        //--------------------------------------//---------------------------------------
        .D                ( D                ), // Datapath width in bits
        .RADIX            ( RADIX            )) // Radix for digit recurrence
    u_digit_recurrence                            //---------------------------------------
    (   //--------------------------------------//---------------------------------------
        // Operands and control                 // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .i_dividend       ( w_abs_dividend   ), // [D] Dividend magnitude
        .i_divisor        ( w_abs_divisor    ), // [D] Divisor magnitude
        .i_signed_unsigned( 1'b0             ), // [1] Force unsigned in leaf
        //--------------------------------------//---------------------------------------
        // Results                              // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .o_quotient       ( w_digit_recurrence_q),// [D] Quotient
        .o_remainder      ( w_digit_recurrence_r));// [D] Remainder

    always_comb begin
        // The raw `/`/`%` default below is the "behavioral" (TOP unset/unmatched)
        // reference fallback only - every named architecture below unconditionally
        // overrides it. XST 14.7 cannot synthesize a variable/variable divide
        // operator at all ("Can not simplify operator DIV"), so it's guarded out
        // for XST builds only (XILINX_ISE, defined by the ISE board flows). Yosys,
        // Quartus and Vivado infer the divider. Under XST, TOP must be "restoring"
        // or "non_restoring": the behavioral fallback and the four placeholder
        // architectures give zero there.
`ifndef XILINX_ISE
        c_q_unsigned = (w_abs_divisor == 0) ? {D{1'b1}} : (w_abs_dividend / w_abs_divisor);
        c_r_unsigned = (w_abs_divisor == 0) ? w_abs_dividend : (w_abs_dividend % w_abs_divisor);
`else
        c_q_unsigned = {D{1'b0}};
        c_r_unsigned = {D{1'b0}};
`endif

        if (TOP == TOP_RESTORING) begin
            c_q_unsigned = (w_abs_divisor == 0) ? {D{1'b1}} : w_restoring_q;
            c_r_unsigned = (w_abs_divisor == 0) ? w_abs_dividend : w_restoring_r;
        end else if (TOP == TOP_NON_RESTORING) begin
            c_q_unsigned = (w_abs_divisor == 0) ? {D{1'b1}} : w_non_restoring_q;
            c_r_unsigned = (w_abs_divisor == 0) ? w_abs_dividend : w_non_restoring_r;
        end else if (TOP == TOP_RADIX4_SRT) begin
            c_q_unsigned = (w_abs_divisor == 0) ? {D{1'b1}} : w_radix4_srt_q;
            c_r_unsigned = (w_abs_divisor == 0) ? w_abs_dividend : w_radix4_srt_r;
        end else if (TOP == TOP_NEWTON_RAPHSON) begin
            c_q_unsigned = (w_abs_divisor == 0) ? {D{1'b1}} : w_newton_raphson_q;
            c_r_unsigned = (w_abs_divisor == 0) ? w_abs_dividend : w_newton_raphson_r;
        end else if (TOP == TOP_GOLDSCHMIDT) begin
            c_q_unsigned = (w_abs_divisor == 0) ? {D{1'b1}} : w_goldschmidt_q;
            c_r_unsigned = (w_abs_divisor == 0) ? w_abs_dividend : w_goldschmidt_r;
        end else if (TOP == TOP_DIGIT_RECURRENCE) begin
            c_q_unsigned = (w_abs_divisor == 0) ? {D{1'b1}} : w_digit_recurrence_q;
            c_r_unsigned = (w_abs_divisor == 0) ? w_abs_dividend : w_digit_recurrence_r;
        end
    end

endmodule : divide
`default_nettype wire
