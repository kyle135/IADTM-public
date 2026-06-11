//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   compare
// Top:         compare (wrapper)
// Modeling:    Structural (generate-based topology selection)
// Description: Top-level comparator wrapper. The TOP string parameter selects
//              which comparator micro-architecture is instantiated:
//
//                TOP Value                | Module
//                -------------------------+---------------------------
//                "behavioral"             | behavioral_compare
//                "subtraction"            | subtraction_compare
//                "parallel_prefix"        | parallel_prefix_compare  ★ default
//
//              All three produce gt/eq/lt for unsigned (signed_unsigned=0)
//              and signed two's-complement (signed_unsigned=1) modes.
//
//              Default is "parallel_prefix" — O(log₂ D) critical-path depth.
//-----------------------------------------------------------------------------
`default_nettype wire
module compare
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D   = 32,               // Datapath width in bits
    parameter TOP = "parallel_prefix"            // Architecture selector
)  (//-------------------------------------------//----------------------------
    // Inputs                                    // Descriptions
    //-------------------------------------------//----------------------------
    input  wire [D-1:0] a,                       // First  input operand
    input  wire [D-1:0] b,                       // Second input operand
    input  wire         signed_unsigned,         // 0 = unsigned, 1 = signed
    //-------------------------------------------//----------------------------
    // Outputs                                   // Descriptions
    //-------------------------------------------//----------------------------
    output wire         gt,                      // Greater-than flag
    output wire         eq,                      // Equal flag
    output wire         lt                       // Less-than flag
);

    generate
        if (TOP == "behavioral") begin : BEHAVIORAL_INSTANTIATION
            behavioral_compare
            #(  .D  ( D  ))
            u_BehavioralCompare
            (   .a               ( a               ),
                .b               ( b               ),
                .signed_unsigned ( signed_unsigned ),
                .gt              ( gt              ),
                .eq              ( eq              ),
                .lt              ( lt              ));
        end : BEHAVIORAL_INSTANTIATION
        else if (TOP == "subtraction") begin : SUBTRACTION_INSTANTIATION
            subtraction_compare
            #(  .D  ( D  ))
            u_SubtractionCompare
            (   .a               ( a               ),
                .b               ( b               ),
                .signed_unsigned ( signed_unsigned ),
                .gt              ( gt              ),
                .eq              ( eq              ),
                .lt              ( lt              ));
        end : SUBTRACTION_INSTANTIATION
        else if (TOP == "parallel_prefix") begin : PARALLELPREFIX_INSTANTIATION
            parallel_prefix_compare
            #(  .D  ( D  ))
            u_ParallelPrefixCompare
            (   .a               ( a               ),
                .b               ( b               ),
                .signed_unsigned ( signed_unsigned ),
                .gt              ( gt              ),
                .eq              ( eq              ),
                .lt              ( lt              ));
        end : PARALLELPREFIX_INSTANTIATION
    endgenerate

endmodule : compare
`default_nettype wire
