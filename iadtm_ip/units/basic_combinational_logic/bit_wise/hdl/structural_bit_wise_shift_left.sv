//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM 
// project_name: basic_combinational_logic
// unit_name:    bit_wise
// design_name:  structural_bit_wise_shift_left
// module_name:  structural_bit_wise_shift_left
// Dependencies:
// - bit_wise_shift_mux
//-----------------------------------------------------------------------------
`default_nettype none
module structural_bit_wise_shift_left
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-------------------------------------
    parameter integer n = 8,            // The width in bits of the operand and result.
    parameter integer o = $clog2(n)     //
)  (//----------------------------------//-------------------------------------
    // Input(s)                         // Description(s)
    //----------------------------------//-------------------------------------
    input  wire [n-1:0] a,              // Operand A
    input  wire [o-1:0] b,              // Operand B shft_amt
    //----------------------------------//-------------------------------------
    // Output(s)                        // Description(s)
    //----------------------------------//-------------------------------------
    output wire [n-1:0] c               // Result C
);
    
    //-------------------------------------------------------------------------
    // Local Signals
    //-------------------------------------------------------------------------
    wire [n-1:0] a_sel [o];

    //-------------------------------------------------------------------------
    // Module Instantiations
    //-------------------------------------------------------------------------
    genvar idx;
    generate
        for (idx = 0; idx < o; idx = idx + 1 ) begin : shift_block
            if      (idx == (o-1)) bit_wise_shift_mux #(n) u_mux (c,        b[idx], {a_sel[idx-1][n-(2**idx)-1:0], {(2**idx){1'b0}}}, a_sel[idx-1]);
            else if (idx == 0)     bit_wise_shift_mux #(n) u_mux (a_sel[idx], b[idx], {a[n-(2**idx)-1:0], {(2**idx){1'b0}}}, a);
            else                  bit_wise_shift_mux #(n) u_mux (a_sel[idx], b[idx], {a_sel[idx-1][n-(2**idx)-1:0], {(2**idx){1'b0}}}, a_sel[idx-1]);
        end : shift_block
    endgenerate

endmodule : structural_bit_wise_shift_left
`default_nettype wire
