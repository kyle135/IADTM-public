//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM
// project_name: basic_combinational_logic
// unit_name:    bit_wise
// design_name:  bit_wise_shift_mux
// module_name:  bit_wise_shift_mux
// Dependencies:
//-----------------------------------------------------------------------------
`default_nettype none
module bit_wise_shift_mux
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-------------------------------------
    parameter integer n = 8             // The width in bits of the operand and result.
)  (//----------------------------------//-------------------------------------
    // Output(s)                        // Description(s)
    //----------------------------------//-------------------------------------
    output wire [n-1:0] c,              // The output that was selected.
    //----------------------------------//-------------------------------------
    // Input(s)                         // Description(s)
    //----------------------------------//-------------------------------------
    input  wire         sel,            // The selection line
    input  wire [n-1:0] a,              // Operand A
    input  wire [n-1:0] b               // Operand B
);

    assign c = sel ? a : b;

endmodule : bit_wise_shift_mux
`default_nettype wire
