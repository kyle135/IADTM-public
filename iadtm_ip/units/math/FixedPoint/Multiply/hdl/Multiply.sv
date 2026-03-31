//-----------------------------------------------------------------------------
// multiply.sv
// Parameterized multiplier module supporting signed and unsigned operations.
// - N: Data path width in bits
// - R: Result width in bits (default 2*N)
// - TOP: Modeling technique (default "RTL")
// Inputs:
//   a, b: Operands (N bits)
//   signed_unsigned: 1 for signed, 0 for unsigned multiplication
// Output:
//   c: Result (R bits)
//-----------------------------------------------------------------------------

`default_nettype none
module multiply
#(  //-----------------------------//------------------------------------------
    // Parameter(s)                // Description(s)
    //-----------------------------//------------------------------------------
    parameter integer D   = 32,    // Data path width in bits
    parameter integer R   = 2*D,   // Result width in bits
    parameter string  TOP = "RTL"  // Modeling Technique
)  (//-----------------------------//------------------------------------------
    // Inputs                      // Description(s)
    //-----------------------------//------------------------------------------
    input  wire [D-1:0] a,         // Operand A
    input  wire [D-1:0] b,         // Operand B
    input  wire signed_unsigned,   // Signed/Unsigned flag
    //-----------------------------//------------------------------------------
    // Outputs                     // Description(s)
    //-----------------------------//------------------------------------------
    output reg  [R-1:0] c          // Result output
);

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Type Definitions
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-------------------------------------------------------------------------
    always_comb
        if (signed_unsigned) begin : SIGNED_MULTIPLICATION
            c = $signed(a) * $signed(b);
        end : SIGNED_MULTIPLICATION
        else begin : UNSIGNED_MULTIPLICATION
            c = a * b;
        end : UNSIGNED_MULTIPLICATION
    
    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------

endmodule : multiply
`default_nettype wire

