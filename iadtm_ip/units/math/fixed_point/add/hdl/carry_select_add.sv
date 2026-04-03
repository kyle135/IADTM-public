//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   carry_select_add
// Modeling:    Structural
// Description: D-bit carry-select adder. The datapath is divided into blocks
//              of B bits. For each block two parallel ripple-carry adders are
//              instantiated — one assumes carry-in = 0, the other carry-in = 1.
//              When the actual carry-in arrives, a mux selects the correct sum
//              and carry-out, avoiding the ripple delay across the block.
//
//              Timing:   O(D/B + B)  (select delay + intra-block ripple).
//              Area:     2*D full_add cells + NUM_BLOCKS 2:1 muxes.
//              Default:  B = 4.
//-----------------------------------------------------------------------------
`default_nettype none
module carry_select_add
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

    wire [NUM_BLOCKS:0] block_carry;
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
        for (blk = 0; blk < NUM_BLOCKS; blk = blk + 1) begin : SELECT_BLOCK
            localparam integer LO    = blk * B;
            localparam integer BSIZE = (LO + B > D) ? (D - LO) : B;

            // ── Dual ripple-carry chains ────────────────────────────
            wire [BSIZE:0]   ripple_0, ripple_1;
            wire [BSIZE-1:0] sum_0,    sum_1;

            assign ripple_0[0] = 1'b0;
            assign ripple_1[0] = 1'b1;

            for (j = 0; j < BSIZE; j = j + 1) begin : BIT
                full_add u_fa_0 (
                    .a  ( a[LO + j]     ),
                    .b  ( b[LO + j]     ),
                    .ci ( ripple_0[j]   ),
                    .c  ( sum_0[j]      ),
                    .co ( ripple_0[j+1] )
                );
                full_add u_fa_1 (
                    .a  ( a[LO + j]     ),
                    .b  ( b[LO + j]     ),
                    .ci ( ripple_1[j]   ),
                    .c  ( sum_1[j]      ),
                    .co ( ripple_1[j+1] )
                );
            end : BIT

            // ── Carry-select mux ────────────────────────────────────
            assign c[LO +: BSIZE]      = block_carry[blk] ? sum_1    : sum_0;
            assign block_carry[blk + 1] = block_carry[blk] ? ripple_1[BSIZE]
                                                           : ripple_0[BSIZE];
        end : SELECT_BLOCK
    endgenerate

    assign co = block_carry[NUM_BLOCKS];

endmodule : carry_select_add
`default_nettype wire
