//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM 
// project_name: basic_combinational_logic
// unit_name:    bit_wise
// design_name:  bit_wise_and
// module_name:  bit_wise_and
// Dependencies: 
// - structural_bit_wise_and
// - behavioral_bit_wise_and
// - data_flow_bit_wise_and
//-----------------------------------------------------------------------------
`default_nettype none
module bit_wise_and #(
    //--------------------------------------//---------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//---------------------------------
    parameter integer n     = 32,           // n of data in bits.
    parameter string  model = "structural"  // "structural", "behavioral", or "data_flow"
)  (//--------------------------------------//---------------------------------
    // Data Input(s)                        // Description(s)
    //--------------------------------------//---------------------------------
    input  wire [n-1:0] a,                  // Operand A
    input  wire [n-1:0] b,                  // Operand B
    //--------------------------------------//---------------------------------
    // Output(s)                            // Description(s)
    //--------------------------------------//---------------------------------
    output wire [n-1:0] c                   // Result C
);

    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------
    generate
        if (model == "structural") begin
            structural_bit_wise_and
            #(  //--------------------------//---------------------------------
                // Parameter(s)             // Description(s)
                //--------------------------//---------------------------------
                .n ( n                    ) // The width in bits of the operands and result.
            )                               //
            u_structural_bit_wise_and          //
            (   //--------------------------//---------------------------------
                // Input(s)                 // Direction, Size & Description(s)
                //--------------------------//---------------------------------
                .a ( a                   ), // [I][n] Operand A
                .b ( b                   ), // [I][n] Operand B
                //--------------------------//---------------------------------
                // Output(s)                // Direction, Size & Description(s)
                //--------------------------//---------------------------------
                .c  ( c                  )  // [O][n] Result C
            );
        end
        else if (model == "behavioral") begin
            behavioral_bit_wise_and
            #(  //---------------------------//--------------------------------
                // Parameter(s)              // Description(s)
                //---------------------------//--------------------------------
                .n ( n                    )  // The width in bits of the operands and result.
            )                               //
            u_behavioral_bit_wise_and         //
            (   //---------------------------//--------------------------------
                // Input(s)                 // Direction, Size & Description(s)
                //---------------------------//--------------------------------
                .a ( a                   ), // [I][n] Operand A
                .b ( b                   ), // [I][n] Operand B
                //---------------------------//--------------------------------
                // Output(s)                // Direction, Size & Description(s)
                //---------------------------//--------------------------------
                .c  ( c                  )  // [O][n] Result C
            );
        end
        else if (model == "data_flow") begin
            data_flow_bit_wise_and
            #(  //---------------------------//--------------------------------
                // Parameter(s)              // Description(s)
                //---------------------------//--------------------------------
                .n ( n                    )  // The width in bits of the operands and result.
            )                               //
            u_data_flow_bit_wise_and         //
            (   //---------------------------//--------------------------------
                // Input(s)                 // Direction, Size & Description(s)
                //---------------------------//--------------------------------
                .a ( a                   ), // [I][n] Operand A
                .b ( b                   ), // [I][n] Operand B
                //---------------------------//--------------------------------
                // Output(s)                // Direction, Size & Description(s)
                //---------------------------//--------------------------------
                .c  ( c                  )  // [O][n] Result C
            );
        end
    endgenerate

endmodule : bit_wise_and
`default_nettype wire
