//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdor@asu.edu)
//  File:        gray_code_decode.sv
//  Module:      gray_code_decode
//  Description: Converts a Gray-coded pointer to binary. Parameterizable pointer width.
//               Implements combinational logic for bitwise decoding.
//  Date:        2025-07-24
//---------------------------------------------------------------------------------------
`default_nettype none
module gray_code_decode
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int       P = 11          // Pointer bus width in bits
)  (//----------------------------------//-----------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [P-1:0] gptr,           // Gray coded pointer
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-----------------------------------------------
    output reg  [P-1:0] dptr            // Binary coded decimal pointer
);

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @* begin
        
        dptr[P-1] = gptr[P-1];
    end

    genvar i;
    generate for (i = P-1; i >= 0; i = i - 1) begin : lsb_decode
        if (i == P-1) // MSB of gray code is same as binary code
            always @* dptr[i] = gptr[i];
        else
            always @* dptr[i] = gptr[i] ^ dptr[i+1];
    end
    endgenerate

endmodule : gray_code_decode
`default_nettype wire