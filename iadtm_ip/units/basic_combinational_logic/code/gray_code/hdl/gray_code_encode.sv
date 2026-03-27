//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdor@asu.edu)
//  File:        gray_code_encode.sv
//  Module:      gray_code_encode
//  Description: Converts a binary pointer to Gray code. Parameterizable pointer width.
//               Implements combinational logic for bitwise encoding.
//  Date:        2025-07-24
//---------------------------------------------------------------------------------------
`default_nettype none
module gray_code_encode
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int       P = 11          // Pointer bus width in bits
)  (//----------------------------------//-----------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [P-1:0] dptr,           // Gray coded pointer
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-----------------------------------------------
    output reg  [P-1:0] gptr            // Binary coded decimal pointer
);

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @* begin : msb_encode
        
        gptr[P-1] = dptr[P-1];
    end : msb_encode

    genvar i;
    generate for (i = 0; i < P-1; i = i + 1) begin : lsb_encode
        if (i < P-1)
            // Compute remaining bits, next bit is computed by doing XOR of previous and 
            // current in Binary 
            always @* gptr[i] = dptr[i] ^ dptr[i+1];
        else // MSB of gray code is same as binary code
            always @* gptr[i] = dptr[i];
    end
    endgenerate

endmodule : gray_code_encode
`default_nettype wire