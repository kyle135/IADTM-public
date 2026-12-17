// Author: Kyle D. Gilsdorf
`default_nettype none
module axis_buffer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int       D = 32                  // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // AXI stream globals                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         axis_clk,               // AXI-Stream core clock
    input  wire         axis_rst_n,              // AXI-Stream core reset (active-low)
    //------------------------------------------//---------------------------------------
    // AXI stream to be buffered                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         axis_in_ready,          // Ready for AXI stream data
    input  wire         axis_in_valid,          // AXI stream data is valid
    input  wire [D-1:0] axis_in_data,           // AXI stream data
    //------------------------------------------//---------------------------------------
    // Buffered AXI stream                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         axis_out_ready,         // Ready for buffered data
    output reg          axis_out_valid,         // Buffered data is valid
    output reg  [D-1:0] axis_out_data           // Buffered data
);
    //-----------------------------------------------------------------------------------
    // One-entry pipeline register. axis_out_valid/axis_out_data are registered; the
    // register takes a new beat (or empties) whenever it is empty or its beat is being
    // accepted downstream this clock, so the stage runs at one beat per clock and a beat
    // is held, unchanged, until axis_out_ready takes it. axis_out_valid never waits for
    // axis_out_ready. axis_in_ready is combinational from axis_out_ready (this is not a
    // skid buffer, so it does not cut the ready path).
    //
    // Until 2026-12-07 this was a two-register FSM that (1) only moved a beat to the
    // output in a clock where axis_out_ready was already high, so a sink that waits for
    // TVALID before raising TREADY deadlocked, and (2) cleared axis_out_valid on the next
    // clock whether or not the beat had been accepted, losing it under back-pressure.
    //-----------------------------------------------------------------------------------
    assign axis_in_ready = ~axis_out_valid | axis_out_ready;

    always @(posedge axis_clk or negedge axis_rst_n) begin
        if (~axis_rst_n) begin
            axis_out_valid <= 1'b0;
            axis_out_data  <= {D{1'b0}};
        end
        else if (axis_in_ready) begin
            axis_out_valid <= axis_in_valid;
            if (axis_in_valid)
                axis_out_data <= axis_in_data;
        end
    end

endmodule : axis_buffer
`default_nettype wire