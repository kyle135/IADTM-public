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
    output wire [N-1:0] o_ddat          // Synchronized data (driven from preserved stage-2 reg)
);

    // Xilinx/Vivado: async_reg prevents the two flops from being merged or
    // placed far apart, and suppresses multi-cycle-path false-positive warnings.
    (* async_reg = "true" *)
    // Altera/Quartus: force synchronizer recognition so TimeQuest inserts the
    // correct MTBF-based slack and does not report this as a non-synchronizer
    // CDC path.  PRESERVE_REGISTER and DONT_MERGE_REGISTER prevent the fitter
    // from absorbing stage1 into a different logic cell.
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS; -name PRESERVE_REGISTER ON; -name DONT_MERGE_REGISTER ON" *)
    reg [N-1:0] sync_stage1;

    // Stage 2 (output flop) must also be preserved so Quartus keeps a
    // dedicated flop between the synchronizer capture stage and downstream
    // logic.  Without this, retiming can eliminate the pipeline register.
    // Xilinx/Vivado: ASYNC_REG on stage 2 as well, so it is not replicated or retimed.
    (* async_reg = "true" *)
    (* altera_attribute = "-name PRESERVE_REGISTER ON; -name DONT_MERGE_REGISTER ON" *)
    reg [N-1:0] o_ddat_r2;

    always @(posedge i_dclk or negedge i_drst_n) begin
        if (~i_drst_n) begin
            sync_stage1 <= {N{1'b0}};
            o_ddat_r2   <= {N{1'b0}};
        end else begin
            sync_stage1 <= i_sdat;
            o_ddat_r2   <= sync_stage1;
        end
    end

    assign o_ddat = o_ddat_r2;

endmodule : two_stage_synchronizer
`default_nettype wire
