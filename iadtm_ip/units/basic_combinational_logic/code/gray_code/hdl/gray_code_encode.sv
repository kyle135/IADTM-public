//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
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
    input  wire [P-1:0] i_dptr,         // Binary pointer
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-----------------------------------------------
    output reg  [P-1:0] o_gptr          // Gray-coded pointer
);

    //-----------------------------------------------------------------------------------
    // Combinational encode: o_gptr[P-1] = i_dptr[P-1]; o_gptr[i] = i_dptr[i] ^ i_dptr[i+1].
    //-----------------------------------------------------------------------------------
    always @* o_gptr[P-1] = i_dptr[P-1];

    genvar i;
    generate for (i = 0; i < P-1; i = i + 1) begin : lsb_encode
        always @* o_gptr[i] = i_dptr[i] ^ i_dptr[i+1];
    end
    endgenerate

endmodule : gray_code_encode
`default_nettype wire