`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   gray_code_encode
// Description:
//   Combinational binary-to-Gray-code converter.
//   Gray = Binary XOR (Binary >> 1)
//---------------------------------------------------------------------------------------
module gray_code_encode
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       P = 11          // Pointer bus width in bits
)  (//----------------------------------//--------------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [P-1:0] i_dptr,         // Binary pointer
    //----------------------------------//--------------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//--------------------------------------------------
    output wire [P-1:0] o_gptr          // Gray-coded pointer
);

    assign o_gptr = i_dptr ^ (i_dptr >> 1);

endmodule : gray_code_encode
`default_nettype wire
