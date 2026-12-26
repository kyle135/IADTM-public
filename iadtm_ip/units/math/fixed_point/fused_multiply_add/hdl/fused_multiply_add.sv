// Author: Kyle D. Gilsdorf
`default_nettype none

module fused_multiply_add
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D        = 32,            // Multiplicand width in bits
    parameter bit     PIPELINE = 1'b0           // 1 = three clocks, one operation per clock
)
(   //------------------------------------------//---------------------------------------
    // Clock                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Used with PIPELINE = 1 only
    //------------------------------------------//---------------------------------------
    // Operands                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [D-1:0]   i_multiplicand,       // Multiplicand in the selected mode
    input  wire [D-1:0]   i_multiplier,         // Multiplier in the selected mode
    input  wire [2*D-1:0] i_addend,             // Addend at the product binary-point scale
    input  wire           i_signed_unsigned,    // 0 = unsigned, 1 = signed two's complement
    //------------------------------------------//---------------------------------------
    // Results                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [2*D-1:0] o_result,             // Low 2*D bits of multiplicand*multiplier+addend
    output wire           o_overflow            // Unsigned carry or signed overflow
);

    // Carry-save tree (PIPELINE = 1): rows left after a number of 3:2 levels
    function automatic integer rows_after(input integer levels);
        rows_after = D + 2;                      // Partial products and the addend
        for (int k = 0; k < levels; k++) rows_after = 2*(rows_after/3) + rows_after%3;
    endfunction

    // Carry-save tree: levels needed to come down to two rows
    function automatic integer count_levels();
        integer rows;
        rows         = D + 2;
        count_levels = 0;
        while (rows > 2) begin
            rows         = 2*(rows/3) + rows%3;
            count_levels = count_levels + 1;
        end
    endfunction

    if (PIPELINE) begin : gen_pipeline
        //-------------------------------------------------------------------------------
        // The addend is one more row of the multiplier's carry-save tree, so there is one
        // carry-propagating adder instead of two. Clock 1: partial products and the first
        // half of the tree; clock 2: the rest of the tree; clock 3: the adder.
        //
        // Both operands get one more bit (the sign in signed mode, else 0), so one signed
        // (Baugh-Wooley) array serves both modes. Sums are kept to 2*D+1 bits, which holds
        // every result exactly and gives the overflow.
        //-------------------------------------------------------------------------------
        localparam integer N    = D + 1;        // Extended operand width
        localparam integer W    = 2*D + 1;      // Exact sum width
        localparam integer ROWS = N + 1;        // Partial products and the addend

        localparam integer LEVELS = count_levels();
        localparam integer SPLIT  = LEVELS/2;   // The first register follows this level

        wire [N-1:0]                    w_a, w_b;
        wire [LEVELS:0][ROWS-1:0][W-1:0] w_out; // Rows out of each level; [0] = tree input
        wire [LEVELS:0][ROWS-1:0][W-1:0] w_in;  // The same rows after the register, if any
        logic [ROWS-1:0][W-1:0]         r_mid;  // Clock 1
        logic [1:0][W-1:0]              r_red;  // Clock 2: the two rows left
        logic                           r_signed_mid, r_signed_red;
        wire  [W-1:0]                   w_sum;
        logic [2*D-1:0]                 r_result;
        logic                           r_overflow;

        assign w_a = {i_signed_unsigned & i_multiplicand[D-1], i_multiplicand};
        assign w_b = {i_signed_unsigned & i_multiplier[D-1],   i_multiplier};

        // Partial products: a bit with exactly one operand's top bit is inverted, and the
        // correction 2**N sits in a free position of row 0 (its other term, 2**(2*N-1), is
        // above the sum)
        for (genvar gr = 0; gr < N; gr++) begin : gen_partial_product
            wire [N-1:0] w_bits = {N{w_b[gr]}} & w_a;
            wire [N-1:0] w_inv  = (gr == N-1) ? {1'b0, {(N-1){1'b1}}} : {1'b1, {(N-1){1'b0}}};
            assign w_out[0][gr] = (W'(w_bits ^ w_inv) << gr) | ((gr == 0) ? (W'(1) << N) : '0);
        end
        assign w_out[0][N] = {i_signed_unsigned & i_addend[2*D-1], i_addend};

        // 3:2 levels
        for (genvar gl = 0; gl <= LEVELS; gl++) begin : gen_level
            assign w_in[gl] = (gl == SPLIT) ? r_mid : w_out[gl];
            if (gl < LEVELS) begin : gen_reduce
                localparam integer GROUPS = rows_after(gl)/3;
                localparam integer REST   = rows_after(gl)%3;
                for (genvar gg = 0; gg < ROWS; gg++) begin : gen_row
                    if (gg < GROUPS) begin : gen_adder
                        wire [W-1:0] w_x = w_in[gl][3*gg];
                        wire [W-1:0] w_y = w_in[gl][3*gg+1];
                        wire [W-1:0] w_z = w_in[gl][3*gg+2];
                        assign w_out[gl+1][2*gg]   = w_x ^ w_y ^ w_z;
                        assign w_out[gl+1][2*gg+1] = ((w_x & w_y) | (w_z & (w_x | w_y))) << 1;
                    end
                    if (gg < REST) begin : gen_pass
                        assign w_out[gl+1][2*GROUPS+gg] = w_in[gl][3*GROUPS+gg];
                    end
                    if (gg >= 2*GROUPS + REST) begin : gen_unused
                        assign w_out[gl+1][gg] = '0;
                    end
                end
            end
        end

        // The adder. kogge_stone_add reaches 64 bits; the top bit of the sum is outside it
        if (2*D <= 64) begin : gen_prefix_add
            wire w_carry;
            kogge_stone_add
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .D          ( 2*D               )) // Datapath width
            u_add                                 //------------------------------------
            (   //---------------------------------//------------------------------------
                // Operands                        // Descriptions
                //---------------------------------//------------------------------------
                .a          ( r_red[0][2*D-1:0] ), // Tree row 0
                .b          ( r_red[1][2*D-1:0] ), // Tree row 1
                .ci         ( 1'b0              ), // No carry input
                //---------------------------------//------------------------------------
                // Results                         // Descriptions
                //---------------------------------//------------------------------------
                .c          ( w_sum[2*D-1:0]    ), // Sum
                .co         ( w_carry           ));// Carry into the top bit
            assign w_sum[2*D] = r_red[0][2*D] ^ r_red[1][2*D] ^ w_carry;
        end
        else begin : gen_plain_add
            assign w_sum = r_red[0] + r_red[1];
        end

        // Data only, so no reset: a result is valid three clocks after its operands
        always_ff @(posedge i_clk) begin
            r_mid        <= w_out[SPLIT];
            r_signed_mid <= i_signed_unsigned;
            r_red        <= w_in[LEVELS][1:0];
            r_signed_red <= r_signed_mid;
            r_result     <= w_sum[2*D-1:0];
            r_overflow   <= w_sum[2*D] ^ (r_signed_red & w_sum[2*D-1]);
        end

        assign o_result   = r_result;
        assign o_overflow = r_overflow;
    end
    else begin : gen_combinational
        wire [2*D-1:0] w_product;

        multiply
        #(  //-----------------------------------------//------------------------------------
            // Parameters                              // Descriptions
            //-----------------------------------------//------------------------------------
            .D                  ( D                 ), // Multiplicand width
            .R                  ( 2*D               ), // Full product width
            .TOP                ( "behavioral"      )) // Existing multiplier architecture
        u_multiply                                    //------------------------------------
        (   //-----------------------------------------//------------------------------------
            // Operands                                // Descriptions
            //-----------------------------------------//------------------------------------
            .a                  ( i_multiplicand    ), // Multiplicand
            .b                  ( i_multiplier      ), // Multiplier
            .signed_unsigned    ( i_signed_unsigned ), // Arithmetic mode
            //-----------------------------------------//------------------------------------
            // Result                                  // Descriptions
            //-----------------------------------------//------------------------------------
            .c                  ( w_product         ));// Full-width product

        add
        #(  //-----------------------------------------//------------------------------------
            // Parameters                              // Descriptions
            //-----------------------------------------//------------------------------------
            .D                  ( 2*D               ), // Product and addend width
            .TOP                ( "ripple_carry_add")) // Mode-correct overflow architecture
        u_add                                         //------------------------------------
        (   //-----------------------------------------//------------------------------------
            // Operands                                // Descriptions
            //-----------------------------------------//------------------------------------
            .a                  ( w_product         ), // Full-width product
            .b                  ( i_addend          ), // Product-scale addend
            .ci                 ( 1'b0              ), // No carry input
            .signed_unsigned    ( i_signed_unsigned ), // Arithmetic mode
            //-----------------------------------------//------------------------------------
            // Results                                 // Descriptions
            //-----------------------------------------//------------------------------------
            .c                  ( o_result          ), // Fused result
            .co                 ( o_overflow        ));// Carry or signed overflow
    end

endmodule : fused_multiply_add

`default_nettype wire
