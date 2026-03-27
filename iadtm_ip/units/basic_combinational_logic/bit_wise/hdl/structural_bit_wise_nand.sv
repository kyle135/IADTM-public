//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM 
// project_name: basic_combinational_logic
// unit_name:    bit_wise
// design_name:  structural_bit_wise_nand
// module_name:  structural_bit_wise_nand
// Dependencies: 
// - Verilog ['nand']
//-----------------------------------------------------------------------------
`default_nettype none
module structural_bit_wise_nand
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-------------------------------------
    parameter integer n = 8             // The width in bits of the operand and result.
)  (//----------------------------------//-------------------------------------
    // Input(s)                         // Description(s)
    //----------------------------------//-------------------------------------
    input  wire [n-1:0] a,              // Operand A
    input  wire [n-1:0] b,              // Operand B
    //----------------------------------//-------------------------------------
    // Output(s)                        // Description(s)
    //----------------------------------//-------------------------------------
    output reg  [n-1:0] c               // Result C
);

    //-------------------------------------------------------------------------
    // Module instance(s)
    //-------------------------------------------------------------------------
    genvar i;
    generate
        for ( i = 0; i < n; i = i + 1 ) begin : generate_loop
            nand nand_i ( c[i], a[i], b[i] );
        end : generate_loop
    endgenerate

endmodule
`default_nettype wire
