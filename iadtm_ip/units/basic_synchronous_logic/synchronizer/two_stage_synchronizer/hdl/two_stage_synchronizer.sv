`default_nettype none
module two_stage_synchronizer
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int       N = 32          //
)  (//----------------------------------//-----------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [N-1:0] sdat,           // Source data to be synchronized
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         dclk,           // Clock to synchronize data to
    input  wire         drst_n,         // Destination reset (active-low, asynchronous)
    output wire [N-1:0] ddat            // Synchronized data
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    (* async_reg = "true" *)
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS; -name PRESERVE_REGISTER ON; -name DONT_MERGE_REGISTER ON" *)
    reg [N-1:0] din_r1;   // Stage 1 capture (async domain boundary)

    (* altera_attribute = "-name PRESERVE_REGISTER ON; -name DONT_MERGE_REGISTER ON" *)
    reg [N-1:0] din_r2;   // Stage 2 (feeds downstream logic)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign ddat = din_r2;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge dclk or negedge drst_n) begin
        if (!drst_n) begin
            din_r1 <= {N{1'b0}};
            din_r2 <= {N{1'b0}};
        end else begin
            din_r1 <= sdat;
            din_r2 <= din_r1;
        end
    end

endmodule : two_stage_synchronizer
`default_nettype wire
