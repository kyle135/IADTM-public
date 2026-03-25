`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   counter
// Description:
//   Simple incrementing counter with synchronous reset. Used as the binary pointer
//   generator for FIFO read/write pointers.
//---------------------------------------------------------------------------------------
module counter
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       C = 11          // Width of counter bus in bits
)  (//----------------------------------//--------------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         i_clk,          // Clock
    input  wire         i_rst_n,        // Reset (active-low, asynchronous)
    input  wire         i_inc,          // Increment enable
    //----------------------------------//--------------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//--------------------------------------------------
    output reg  [C-1:0] o_cnt           // Counter value
);

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n)
            o_cnt <= {C{1'b0}};
        else if (i_inc)
            o_cnt <= o_cnt + 1'b1;
    end

endmodule : counter
`default_nettype wire
