//-----------------------------------------------------------------------------
//
//
//
//
//-----------------------------------------------------------------------------
`default_nettype none
module sha256_hmac_k
#(  //--------------------------------------//---------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//---------------------------------
    parameter int N  = 32,                  // Datapath width in bits
    parameter int R  = 64,                  // Rounds per hash
    parameter int Rs = $clog2(R)            // Iterator width in bits
)  (//--------------------------------------//---------------------------------
    // Output(s)                            // Description(s)
    //--------------------------------------//---------------------------------
    output wire [N-1:0] K[R]                //
);

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Continous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    assign K[ 0] = 32'h428A2F98;
    assign K[ 1] = 32'h71374491;
    assign K[ 2] = 32'hB5C0FBCF;
    assign K[ 3] = 32'hE9B5DBA5;
    assign K[ 4] = 32'h3956C25B;
    assign K[ 5] = 32'h59F111F1;
    assign K[ 6] = 32'h923F82A4;
    assign K[ 7] = 32'hAB1C5ED5;
    assign K[ 8] = 32'hD807AA98;
    assign K[ 9] = 32'h12835B01;
    assign K[10] = 32'h243185BE;
    assign K[11] = 32'h550C7DC3;
    assign K[12] = 32'h72BE5D74;
    assign K[13] = 32'h80DEB1FE;
    assign K[14] = 32'h9BDC06A7;
    assign K[15] = 32'hC19BF174;
    assign K[16] = 32'hE49B69C1;
    assign K[17] = 32'hEFBE4786;
    assign K[18] = 32'h0FC19DC6;
    assign K[19] = 32'h240CA1CC;
    assign K[20] = 32'h2DE92C6F;
    assign K[21] = 32'h4A7484AA;
    assign K[22] = 32'h5CB0A9DC;
    assign K[23] = 32'h76F988DA;
    assign K[24] = 32'h983E5152;
    assign K[25] = 32'hA831C66D;
    assign K[26] = 32'hB00327C8;
    assign K[27] = 32'hBF597FC7;
    assign K[28] = 32'hC6E00BF3;
    assign K[29] = 32'hD5A79147;
    assign K[30] = 32'h06CA6351;
    assign K[31] = 32'h14292967;
    assign K[32] = 32'h27B70A85;
    assign K[33] = 32'h2E1B2138;
    assign K[34] = 32'h4D2C6DFC;
    assign K[35] = 32'h53380D13;
    assign K[36] = 32'h650A7354;
    assign K[37] = 32'h766A0ABB;
    assign K[38] = 32'h81C2C92E;
    assign K[39] = 32'h92722C85;
    assign K[40] = 32'hA2BFE8A1;
    assign K[41] = 32'hA81A664B;
    assign K[42] = 32'hC24B8B70;
    assign K[43] = 32'hC76C51A3;
    assign K[44] = 32'hD192E819;
    assign K[45] = 32'hD6990624;
    assign K[46] = 32'hF40E3585;
    assign K[47] = 32'h106AA070;
    assign K[48] = 32'h19A4C116;
    assign K[49] = 32'h1E376C08;
    assign K[50] = 32'h2748774C;
    assign K[51] = 32'h34B0BCB5;
    assign K[52] = 32'h391C0CB3;
    assign K[53] = 32'h4ED8AA4A;
    assign K[54] = 32'h5B9CCA4F;
    assign K[55] = 32'h682E6FF3;
    assign K[56] = 32'h748F82EE;
    assign K[57] = 32'h78A5636F;
    assign K[58] = 32'h84C87814;
    assign K[59] = 32'h8CC70208;
    assign K[60] = 32'h90BEFFFA;
    assign K[61] = 32'hA4506CEB;
    assign K[62] = 32'hBEF9A3F7;
    assign K[63] = 32'hC67178F2;

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------


    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------

endmodule : sha256_hmac_k
`default_nettype wire