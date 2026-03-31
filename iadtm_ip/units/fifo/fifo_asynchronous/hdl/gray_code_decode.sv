`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   gray_code_decode
// Description:
//   Combinational Gray-code-to-binary converter.
//   binary[i] = XOR of gray[P-1 : i]
//---------------------------------------------------------------------------------------
module gray_code_decode
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       P = 11          // Pointer bus width in bits
)  (//----------------------------------//--------------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [P-1:0] i_gptr,         // Gray-coded pointer
    //----------------------------------//--------------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//--------------------------------------------------
    output wire [P-1:0] o_dptr          // Binary pointer
);

    genvar gi;
    generate
        for (gi = 0; gi < P; gi++) begin : gen_decode
            assign o_dptr[gi] = ^(i_gptr >> gi);
        end
    endgenerate

endmodule : gray_code_decode
`default_nettype wire
