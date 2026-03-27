//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM 
// project_name: basic_combinational_logic
// unit_name:    bit_wise
// design_name:  data_flow_bit_wise_not
// module_name:  data_flow_bit_wise_not
// Dependencies: None
//-----------------------------------------------------------------------------
`default_nettype none
module data_flow_bit_wise_not
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-------------------------------------
    parameter integer n = 8        // Width of input a in bits
)  (//----------------------------------//-------------------------------------
    // Input(s)                         // Description(s)
    //----------------------------------//-------------------------------------
    input  wire  [n-1:0] a,         // Input A
    //----------------------------------//-------------------------------------
    // Output(s)                        // Description(s)
    //----------------------------------//-------------------------------------
    output wire  [n-1:0] c          // Result C
);

    //-------------------------------------------------------------------------
    // Combinational Logic              
    //-------------------------------------------------------------------------
    //   Truth Table
    // .------.------.
    // | a[i] | c[i] |
    // :------+------:
    // |  0   |  1   |
    // |  0   |  0   |
    // '------'------'
    assign c = ~a;

endmodule : data_flow_bit_wise_not
`default_nettype wire
