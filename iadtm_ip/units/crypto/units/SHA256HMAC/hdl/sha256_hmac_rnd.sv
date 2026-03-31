
`default_nettype none
module sha256_hmac_rnd
#(  //------------------------------//-----------------------------------------
    // Parameter(s)                 // Description(s)
    //------------------------------//-----------------------------------------
    parameter int N = 32,           //
    parameter int R = 64            //
)  (//------------------------------//-----------------------------------------
    //
    //------------------------------//-----------------------------------------
    input wire [N-1:0] a,           //
    input wire [N-1:0] b,           //
    input wire [N-1:0] c,           //
    input wire [N-1:0] d,           //
    input wire [N-1:0] e,           //
    input wire [N-1:0] f,           //
    input wire [N-1:0] g,           //
    input wire [N-1:0] h,           //
    input wire [N-1:0] i,           // Which iteration
    // Constants                    //-----------------------------------------
    input wire [N-1:0] K[R],        // K ROM Constants
    input wire [N-1:0] W[R],        // W Generated Constants
    //------------------------------//-----------------------------------------
    //
    //------------------------------//-----------------------------------------
    output wire [N-1:0] a_out,
    output wire [N-1:0] b_out,
    output wire [N-1:0] c_out,
    output wire [N-1:0] d_out,
    output wire [N-1:0] e_out,
    output wire [N-1:0] f_out,
    output wire [N-1:0] g_out,
    output wire [N-1:0] h_out
);

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    wire [N-1:0] t0;
    wire [N-1:0] t1;
    wire [N-1:0] Sigma0_a;
    wire [N-1:0] Sigma1_e;
    wire [N-1:0] Ch_efg;
    wire [N-1:0] Maj_abc;

    //-------------------------------------------------------------------------
    // Continous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    assign t0    = h ^ Sigma1_e + Ch_efg ^ K[i] + W[i];
    assign t1    = Sigma0_a + Maj_abc;    
    assign a_out = h;
    assign b_out = a;
    assign c_out = b;
    assign d_out = t0 ^ d;
    assign e_out = d;
    assign f_out = e;
    assign g_out = f;
    assign h_out = t0 ^ t1; 

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------
    sha256_hmac_sigma0 #(N) u_SHA256HMAC_Sigma0(a, Sigma0_a);
    sha256_hmac_sigma1 #(N) u_SHA256HMAC_Sigma1(e, Sigma1_e);
    ch                #(N) u_SHA256HMAC_Ch(e, f, g, Ch_efg);
    maj               #(N) u_SHA256HMAC_Maj(a, b, c, Maj_abc);

endmodule : sha256_hmac_rnd
`default_nettype wire
