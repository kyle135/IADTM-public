// Author: Kyle D. Gilsdorf
//-----------------------------------------------------------------------------
// multiply.sv
// Top-level wrapper for multiplier micro-architectures.
//-----------------------------------------------------------------------------

`default_nettype wire
module multiply
#(  //-----------------------------//------------------------------------------
    // Parameter(s)                // Description(s)
    //-----------------------------//------------------------------------------
    parameter integer D   = 32,    // Data path width in bits
    parameter integer R   = 2*D,   // Result width in bits
    parameter TOP = "behavioral"   // Architecture selector
)  (//-----------------------------//------------------------------------------
    // Inputs                      // Description(s)
    //-----------------------------//------------------------------------------
    input  wire [D-1:0] a,         // Operand A
    input  wire [D-1:0] b,         // Operand B
    input  wire signed_unsigned,   // Signed/Unsigned flag
    //-----------------------------//------------------------------------------
    // Outputs                     // Description(s)
    //-----------------------------//------------------------------------------
    output wire [R-1:0] c          // Result output
);

    generate
        if (TOP == "behavioral") begin : G_BEHAVIORAL
            behavioral_multiply
            #(  //-----------------------------------//----------------------------------
	        	// Parameters                        // Descriptions
				//-----------------------------------//----------------------------------
                .D               ( D              ), // Data path width in bits
                .R               ( R              )) // Result width in bits
            u_m                                      //----------------------------------
            (   //-----------------------------------//----------------------------------
                // Operands                          // Size & Descriptions
                //-----------------------------------//----------------------------------
                .a               ( a              ), // [D] Operand A
                .b               ( b              ), // [D] Operand B
                .signed_unsigned ( signed_unsigned), // [1] Sign or Un-Signed
                //-----------------------------------//----------------------------------
                // Result                            // Size & Descriptions
                //-----------------------------------//----------------------------------
                .c               ( c              ));// [R] Result
        end else if (TOP == "array") begin : G_ARRAY
            array_multiplier
            #(  //-----------------------------------//----------------------------------
                // Parameters                        // Descriptions
                //-----------------------------------//----------------------------------
                .D               ( D              ), // Data path width in bits
                .R               ( R              )) // Result width in bits
            u_m                                      //----------------------------------
            (   //-----------------------------------//----------------------------------
                // Operands                          // Size & Descriptions
                //-----------------------------------//----------------------------------
                .a               ( a              ), // [D] Operand A
                .b               ( b              ), // [D] Operand B
                .signed_unsigned ( signed_unsigned), // [1] Sign or Unsigned
                //-----------------------------------//----------------------------------
                // Result                            // Size & Descriptions
                //-----------------------------------//----------------------------------
                .c               ( c              ));// [R] Result
        end else if (TOP == "shift_add") begin : G_SHIFT_ADD
            shift_add_multiplier
            #(  //-----------------------------------//----------------------------------
                // Parameters                        // Descriptions
                //-----------------------------------//----------------------------------
                .D               ( D              ), // Data path width in bits
                .R               ( R              )) // Result width in bits
            u_m                                      //----------------------------------
            (   //-----------------------------------//----------------------------------
                // Operands                          // Size & Descriptions
                //-----------------------------------//----------------------------------
                .a               ( a              ), // [D] Operand A
                .b               ( b              ), // [D] Operand B
                .signed_unsigned ( signed_unsigned), // [1] Sign or Un-Signed
                //-----------------------------------//----------------------------------
                // Result                            // Size & Descriptions
                //-----------------------------------//----------------------------------
                .c               ( c              ));// [R] Result
        end else if (TOP == "booth") begin : G_BOOTH
            booth_multiplier
            #(  //-----------------------------------//----------------------------------
                // Parameters                        // Descriptions
                //-----------------------------------//----------------------------------
                .D               ( D              ), // Data path width in bits
                .R               ( R              )) // Result width in bits
            u_m                                      //----------------------------------
            (   //-----------------------------------//----------------------------------
                // Operands                          // Size & Descriptions
                //-----------------------------------//----------------------------------
                .a               ( a              ), // [D] Operand A
                .b               ( b              ), // [D] Operand B
                .signed_unsigned ( signed_unsigned), // [1] Sign or Unsigned
                //-----------------------------------//----------------------------------
                // Result                            // Size & Descriptions
                //-----------------------------------//----------------------------------
                .c               ( c              ));// [R] Result
        end else if (TOP == "wallace") begin : G_WALLACE
            wallace_multiplier
            #(  //-----------------------------------//----------------------------------
                // Parameters                        // Descriptions
                //-----------------------------------//----------------------------------
                .D               ( D              ), // Data path width in bits
                .R               ( R              )) // Result width in bits
                u_m
            (   //-----------------------------------//----------------------------------
                // Operands                          // Size & Descriptions
                //-----------------------------------//----------------------------------
                .a               ( a              ), // [D] Operand A
                .b               ( b              ), // [D] Operand B
                .signed_unsigned ( signed_unsigned), // [1] Sign or Unsigned
                //-----------------------------------//----------------------------------
                // Result                            // Size & Descriptions
                //-----------------------------------//----------------------------------
                .c               ( c              ));// [R] Result
        end else if (TOP == "dadda") begin : G_DADDA
            dadda_multiplier
            #(  //-----------------------------------//----------------------------------
                // Parameters                        // Descriptions
                //-----------------------------------//----------------------------------
                .D               ( D              ), // Data path width in bits
                .R               ( R              )) // Result width in bits
            u_m
            (   //-----------------------------------//----------------------------------
                // Operands                          // Size & Descriptions
                //-----------------------------------//----------------------------------
                .a               ( a              ), // [D] Operand A
                .b               ( b              ), // [D] Operand B
                .signed_unsigned ( signed_unsigned), // [1] Sign or Unsigned
                //-----------------------------------//----------------------------------
                // Result                            // Size & Descriptions
                //-----------------------------------//----------------------------------
                .c               ( c              ));// [R] Result
        end else if (TOP == "karatsuba") begin : G_KARATSUBA
            karatsuba_multiplier
            #(  //-----------------------------------//----------------------------------
                // Parameters                        // Descriptions
                //-----------------------------------//----------------------------------
                .D               ( D              ), // Data path width in bits
                .R               ( R              )) // Result width in bits
            u_m
            (   //-----------------------------------//----------------------------------
                // Operands                          // Size & Descriptions
                //-----------------------------------//----------------------------------
                .a               ( a              ), // [D] Operand A
                .b               ( b              ), // [D] Operand B
                .signed_unsigned ( signed_unsigned), // [1] Sign or Unsigned
                //-----------------------------------//----------------------------------
                // Result                            // Size & Descriptions
                //-----------------------------------//----------------------------------
                .c               ( c              ));// [R] Result
        end else begin : G_FALLBACK
            behavioral_multiply
            #(  //-----------------------------------//----------------------------------
                // Parameters                        // Descriptions
                //-----------------------------------//----------------------------------
                .D               ( D              ), // Data path width in bits
                .R               ( R              )) // Result width in bits
            u_m
            (   //-----------------------------------//----------------------------------
                // Operands                          // Size & Descriptions
                //-----------------------------------//----------------------------------
                .a               ( a              ), // [D] Operand A
                .b               ( b              ), // [D] Operand B
                .signed_unsigned ( signed_unsigned), // [1] Sign or Unsigned
                //-----------------------------------//----------------------------------
                // Result                            // Size & Descriptions
                //-----------------------------------//----------------------------------
                .c               ( c              ));// [R] Result
        end
    endgenerate

endmodule : multiply
`default_nettype wire

