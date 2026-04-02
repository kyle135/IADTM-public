//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Top:         carry_skip_add
// Modeling:    Structural
// Description: D-bit carry-skip (carry-bypass) adder. The datapath is divided
//              into blocks of B bits. Each block contains a ripple-carry chain
//              of full_add cells plus a "block propagate" signal (AND of all
//              per-bit propagates). When every bit in a block propagates, the
//              carry-in to the block bypasses the ripple chain and goes
//              directly to the next block, reducing worst-case delay from
//              O(D) to O(D/B + B).
//
//              Timing:   O(sqrt(D)) when B ~ sqrt(D).
//              Area:     D full_add cells + NUM_BLOCKS skip muxes.
//              Default:  B = 4  (good for D = 8..64).
//-----------------------------------------------------------------------------
`default_nettype none
module carry_skip_add
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter integer D     = 32,           // Datapath width in bits.
    parameter integer B     = 4             // Block size in bits.
)  (//--------------------------------------//---------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//---------------------------------
    input  wire [D-1:0] a,                  // Operand A
    input  wire [D-1:0] b,                  // Operand B
    input  wire         ci,                 // Carry in
    //--------------------------------------//---------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//---------------------------------
    output wire [D-1:0] c,                  // Result C
    output wire         co                  // Carry out
);

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    localparam integer NUM_BLOCKS = (D + B - 1) / B;

    wire [D-1:0]        p;                  // Per-bit propagate (XOR)
    wire [NUM_BLOCKS:0]  block_carry;        // Inter-block carry chain

    assign p = a ^ b;
    assign block_carry[0] = ci;

    //-------------------------------------------------------------------------
    // Combinational Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    genvar blk, j;
    generate
        for (blk = 0; blk < NUM_BLOCKS; blk = blk + 1) begin : SKIP_BLOCK
            localparam integer LO    = blk * B;
            localparam integer BSIZE = (LO + B > D) ? (D - LO) : B;

            // ── Intra-block ripple carry ────────────────────────────
            wire [BSIZE:0] ripple;
            assign ripple[0] = block_carry[blk];

            for (j = 0; j < BSIZE; j = j + 1) begin : BIT
                full_add u_fa (
                    .a  ( a[LO + j]   ),
                    .b  ( b[LO + j]   ),
                    .ci ( ripple[j]   ),
                    .c  ( c[LO + j]   ),
                    .co ( ripple[j+1] )
                );
            end : BIT

            // ── Block propagate & carry skip ────────────────────────
            wire block_prop;
            assign block_prop = &p[LO +: BSIZE];

            // If all bits propagate, carry-in bypasses ripple chain.
            // Functionally equivalent to ripple_cout when prop=1,
            // but the bypass path is combinationally shorter.
            assign block_carry[blk + 1] = block_prop ? block_carry[blk]
                                                     : ripple[BSIZE];
        end : SKIP_BLOCK
    endgenerate

    assign co = block_carry[NUM_BLOCKS];

endmodule : carry_skip_add
`default_nettype wire