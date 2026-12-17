//---------------------------------------------------------------------------------------
// Company: It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:   Kyle D. Gilsdorf
// Create Date: 11/25/2020, 3:23:29 PM
//---------------------------------------------------------------------------------------
`default_nettype none
module structural_counter
#(  //------------------------------------------------------------------------------------
    // Parameters                       // Descriptions
    //------------------------------------------------------------------------------------
    parameter int WIDTH = 8             // Counter width in bits
)  (//------------------------------------------------------------------------------------
    // Global Signals                   // Descriptions
    //------------------------------------------------------------------------------------
    input  wire             clk,        // Core clock
    input  wire             rst_n,       // Asynchronous reset (Active-Low)
    input  wire             enable,     // Count enable
    output wire [WIDTH-1:0] count       // Counter value
);

    //-----------------------------------------------------------------------------------
    // Structural principle: ripple-carry binary counter.
    //   Stage 0 toggles on every enabled edge.
    //   Stage i toggles when enable AND all lower stages are 1 (carry chain).
    //   Each stage instantiates a behavioural_toggle_flip_flop with active-low
    //   async reset converted to the active-high reset the T-FF expects.
    //-----------------------------------------------------------------------------------
    wire             rst_n_b;        // Active-high version of reset
    wire [WIDTH-1:0] toggle_in;     // Toggle enable per stage

    assign rst_n_b = ~rst_n;

    // Stage 0: toggles directly on enable
    assign toggle_in[0] = enable;

    // Stages 1..WIDTH-1: toggle when all lower bits are 1 and enable is set
    genvar i;
    generate
        for (i = 1; i < WIDTH; i = i + 1) begin : CARRY_CHAIN
            assign toggle_in[i] = enable & (&count[i-1:0]);
        end : CARRY_CHAIN
    endgenerate

    // Instantiate one T flip-flop per bit
    genvar j;
    generate
        for (j = 0; j < WIDTH; j = j + 1) begin : TFF_STAGE
            behavioural_toggle_flip_flop u_tff (
                .clock  (clk          ),
                .reset  (rst_n_b       ),  // T-FF uses active-high reset
                .toggle (toggle_in[j] ),
                .dataOut(count[j]     )
            );
        end : TFF_STAGE
    endgenerate

endmodule : structural_counter
`default_nettype wire
