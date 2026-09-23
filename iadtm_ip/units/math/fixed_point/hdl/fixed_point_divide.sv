//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   fixed_point_divide
// Modeling:    Structural (wrapper for divide.sv)
// Description: Integration wrapper for the divide IP. Performs D-bit
//              signed or unsigned integer division, producing quotient
//              and remainder.
//
// Parameters:
//   D   — Operand width in bits (default 32)
//   TOP — Architecture selector: "behavioral", "radix4_srt", "restoring", etc.
//         (default "restoring" - the only two of divide.sv's six named
//         architectures that are genuine synthesizable RTL are "restoring" and
//         "non_restoring"; "digit_recurrence", "radix4_srt", "newton_raphson",
//         and "goldschmidt" are all "correctness-first" stubs that just use the
//         raw `/`/`%` operators directly rather than implementing the named
//         algorithm, relying on the synthesis tool's own divider inference.
//         That silently worked on Quartus (which infers a divider from `/`)
//         but XST 14.7 cannot synthesize a variable/variable divide operator
//         at all ("Can not simplify operator DIV") - confirmed while bringing
//         up ml505_xc5vlx50t, the first XST-targeted board to use this core.
//         "restoring" produces numerically identical results via an actual
//         shift-subtract algorithm, portable to any synthesis tool.)
//   RADIX — Radix for digit_recurrence (default 4, ignored for other TOP values)
//
// Ports:
//   dividend [D-1:0]    — Numerator
//   divisor [D-1:0]     — Denominator
//   signed_unsigned     — 0 = unsigned, 1 = signed division
//   quotient [D-1:0]    — Quotient
//   remainder [D-1:0]   — Remainder
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------
`default_nettype wire
module fixed_point_divide
#(  //---------------------------------------//------------------------------------------
    // Parameter(s)                          // Descriptions
    //---------------------------------------//------------------------------------------
    parameter integer D     = 32,            // Data Path width in bits
    parameter TOP = "restoring",             // Architecture selector (see header - only "restoring"/"non_restoring" are real synthesizable RTL)
    parameter integer RADIX = 4              // Radix for digit_recurrence
)  (//---------------------------------------//------------------------------------------
    // Inputs                                // Descriptions
    //---------------------------------------//------------------------------------------
    input  wire [D-1:0] dividend,            // Numerator
    input  wire [D-1:0] divisor,             // Denominator
    input  wire         signed_unsigned,     // 0 = unsigned, 1 = signed
    //---------------------------------------//------------------------------------------
    // Outputs                               // Descriptions
    //---------------------------------------//------------------------------------------
    output wire [D-1:0] quotient,            // Quotient
    output wire [D-1:0] remainder            // Remainder
);

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    divide
    #(  //-----------------------------------//------------------------------------------
        // Parameter(s)                      // Description(s)
        //-----------------------------------//------------------------------------------
        .D              ( D               ), // Data Path width in bits
        .TOP            ( TOP             ), // Architecture selector
        .RADIX          ( RADIX           )) // Radix for digit_recurrence
    u_Divide                                 //------------------------------------------
    (   //-----------------------------------//------------------------------------------
        // Inputs                            // Direction, Size & Descriptions
        //-----------------------------------//------------------------------------------
        .i_dividend     ( dividend        ), // [I][D] Numerator
        .i_divisor      ( divisor         ), // [I][D] Denominator
        .i_signed_unsigned ( signed_unsigned ), // [I][1] Signed/Unsigned flag
        //----------------------------------//-------------------------------------------
        // Outputs                           // Direction, Size & Descriptions
        //-----------------------------------//------------------------------------------
        .o_quotient     ( quotient        ), // [O][D] Quotient
        .o_remainder    ( remainder       ));// [O][D] Remainder

endmodule : fixed_point_divide
`default_nettype wire
