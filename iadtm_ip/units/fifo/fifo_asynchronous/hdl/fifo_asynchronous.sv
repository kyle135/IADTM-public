`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   fifo_asynchronous
// Description:
//   Asynchronous FIFO using Gray-coded pointers and two-stage synchronizers to safely
//   pass pointers between the write and read clock domains.
//
//   Architecture:
//     counter -> gray_code_encode -> two_stage_synchronizer -> gray_code_decode
//
//   Full  is computed in the write-clock domain using the synchronized read pointer.
//   Empty is computed in the read-clock  domain using the synchronized write pointer.
//---------------------------------------------------------------------------------------
module fifo_asynchronous
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D = 32,         // Data bus width in bits
    parameter int       N = 1024,       // Number of elements (must be power of 2)
    parameter bit       SYNC_READ = 1'b1// 0 = combinational read, 1 = registered read
)  (//----------------------------------//--------------------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         i_wclk,         // Write clock
    input  wire         i_wrst_n,       // Write reset (active-low, asynchronous)
    input  wire         i_wena,         // Write enable
    input  wire [D-1:0] i_wdat,         // Write data
    output wire         o_full,         // FIFO is full  (write-clock domain)
    //----------------------------------//--------------------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         i_rclk,         // Read clock
    input  wire         i_rrst_n,       // Read reset (active-low, asynchronous)
    input  wire         i_rena,         // Read enable
    output wire [D-1:0] o_rdat,         // Read data
    output wire         o_empty         // FIFO is empty (read-clock domain)
);

    //-----------------------------------------------------------------------------------
    // Derived parameters
    //-----------------------------------------------------------------------------------
    localparam int A = $clog2(N);       // Address bus width in bits
    localparam int P = A + 1;           // Pointer bus width (extra MSB for wrap detect)

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Write-domain signals
    wire [P-1:0] dwptr;                 // Write pointer, binary (wclk domain)
    wire [P-1:0] gwptr;                 // Write pointer, Gray   (wclk domain)
    wire [P-1:0] rclk_gwptr;            // Write pointer, Gray   (synchronized to rclk)
    wire [P-1:0] rclk_dwptr;            // Write pointer, binary (decoded in rclk domain)

    // Read-domain signals
    wire [P-1:0] drptr;                 // Read pointer, binary  (rclk domain)
    wire [P-1:0] grptr;                 // Read pointer, Gray    (rclk domain)
    wire [P-1:0] wclk_grptr;            // Read pointer, Gray    (synchronized to wclk)
    wire [P-1:0] wclk_drptr;            // Read pointer, binary  (decoded in wclk domain)

    //-----------------------------------------------------------------------------------
    // Full / Empty logic
    //   Full  (wclk domain): address bits match, MSBs differ
    //   Empty (rclk domain): entire synchronized pointers match
    //-----------------------------------------------------------------------------------
    assign o_full  = (dwptr[A-1:0]      == wclk_drptr[A-1:0]) & (dwptr[A] ^ wclk_drptr[A]);
    assign o_empty = (rclk_dwptr[P-1:0] == drptr[P-1:0]);

    //===================================================================================
    // Write pointer path:  counter -> gray encode -> sync to rclk -> gray decode
    //===================================================================================
    counter
    #(  .C              ( P              ))
    u_counter_wptr
    (   .i_clk          ( i_wclk         ),
        .i_rst_n        ( i_wrst_n       ),
        .i_inc          ( i_wena & ~o_full ),
        .o_cnt          ( dwptr          ));

    gray_code_encode
    #(  .P              ( P              ))
    u_gray_encode_wptr
    (   .i_dptr         ( dwptr          ),
        .o_gptr         ( gwptr          ));

    two_stage_synchronizer
    #(  .N              ( P              ))
    u_sync_gwptr_to_rclk
    (   .i_sdat         ( gwptr          ),
        .i_dclk         ( i_rclk         ),
        .i_drst_n       ( i_rrst_n       ),
        .o_ddat         ( rclk_gwptr     ));

    gray_code_decode
    #(  .P              ( P              ))
    u_gray_decode_rclk_wptr
    (   .i_gptr         ( rclk_gwptr     ),
        .o_dptr         ( rclk_dwptr     ));

    //===================================================================================
    // Read pointer path:  counter -> gray encode -> sync to wclk -> gray decode
    //===================================================================================
    counter
    #(  .C              ( P              ))
    u_counter_rptr
    (   .i_clk          ( i_rclk         ),
        .i_rst_n        ( i_rrst_n       ),
        .i_inc          ( i_rena & ~o_empty ),
        .o_cnt          ( drptr          ));

    gray_code_encode
    #(  .P              ( P              ))
    u_gray_encode_rptr
    (   .i_dptr         ( drptr          ),
        .o_gptr         ( grptr          ));

    two_stage_synchronizer
    #(  .N              ( P              ))
    u_sync_grptr_to_wclk
    (   .i_sdat         ( grptr          ),
        .i_dclk         ( i_wclk         ),
        .i_drst_n       ( i_wrst_n       ),
        .o_ddat         ( wclk_grptr     ));

    gray_code_decode
    #(  .P              ( P              ))
    u_gray_decode_wclk_rptr
    (   .i_gptr         ( wclk_grptr     ),
        .o_dptr         ( wclk_drptr     ));

    //===================================================================================
    // Dual-clock memory
    //===================================================================================
    (* syn_noprune = 1, syn_preserve = 1 *)
    true_dual_port_memory
    #(  .D              ( D              ),
        .N              ( N              ),
        .SYNC_READ      ( SYNC_READ      ))
    u_true_dual_port_memory
    (   .i_wclk         ( i_wclk         ),
        .i_wadr         ( dwptr[A-1:0]   ),
        .i_wena         ( i_wena & ~o_full ),
        .i_wdat         ( i_wdat         ),
        .i_rclk         ( i_rclk         ),
        .i_radr         ( drptr[A-1:0]   ),
        .i_rena         ( i_rena & ~o_empty ),
        .o_rdat         ( o_rdat         ));

endmodule : fifo_asynchronous
`default_nettype wire
