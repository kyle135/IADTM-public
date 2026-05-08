`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   two_stage_synchronizer
// Description:
//   Two-flop synchronizer for safely passing multi-bit Gray-coded signals across
//   clock domains. Only safe for Gray-coded (single-bit-change) inputs.
//---------------------------------------------------------------------------------------
module two_stage_synchronizer
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       N = 11          // Data bus width in bits
)  (//----------------------------------//--------------------------------------------------
    // Source data                       // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [N-1:0] i_sdat,         // Source data to be synchronized
    //----------------------------------//--------------------------------------------------
    // Destination domain               // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         i_dclk,         // Destination clock
    input  wire         i_drst_n,       // Destination reset (active-low, asynchronous)
    output reg  [N-1:0] o_ddat          // Synchronized data
);

    (* async_reg = "true" *) reg [N-1:0] sync_stage1;

    always @(posedge i_dclk or negedge i_drst_n) begin
        if (~i_drst_n) begin
            sync_stage1 <= {N{1'b0}};
            o_ddat      <= {N{1'b0}};
        end else begin
            sync_stage1 <= i_sdat;
            o_ddat      <= sync_stage1;
        end
    end

endmodule : two_stage_synchronizer
`default_nettype wire
