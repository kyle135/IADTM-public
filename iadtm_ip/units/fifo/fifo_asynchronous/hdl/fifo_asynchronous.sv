// Author: Kyle D. Gilsdorf
`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   fifo_asynchronous
// Description:
//   Asynchronous FIFO using Gray-coded pointers and two-stage synchronizers to safely
//   pass pointers between the write and read clock domains.
//
//   Architecture:
//     counter -> gray_code_encode -> register -> two_stage_synchronizer -> gray_code_decode
//   The Gray pointer is registered in its own domain before it crosses, so the
//   synchronizer never sees the encoder's glitches; the other domain sees a pointer
//   move one source clock later, so full and empty clear one clock later.
//
//   Full  is computed in the write-clock domain using the synchronized read pointer.
//   Empty is computed in the read-clock  domain using the synchronized write pointer.
//---------------------------------------------------------------------------------------
module fifo_asynchronous
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D  = 32,        // Data bus width in bits
    parameter int       N  = 1024,      // Number of elements (must be power of 2)
    parameter int       WL = N - 1,     // Almost-full watermark (wclk-domain occupancy >= WL)
    parameter int       RL = 1          // Almost-empty watermark (rclk-domain occupancy <= RL)
)  (//----------------------------------//--------------------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         i_wclk,         // Write clock
    input  wire         i_wrst_n,       // Write reset (active-low, asynchronous)
    input  wire         i_wena,         // Write enable
    input  wire [D-1:0] i_wdat,         // Write data
    output wire         o_full,         // FIFO is full         (write-clock domain)
    output wire         o_almost_full,  // FIFO occupancy >= WL (write-clock domain)
    //----------------------------------//--------------------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         i_rclk,         // Read clock
    input  wire         i_rrst_n,       // Read reset (active-low, asynchronous)
    input  wire         i_rena,         // Read enable
    output wire [D-1:0] o_rdat,         // Read data
    output wire         o_empty,        // FIFO is empty        (read-clock domain)
    output wire         o_almost_empty  // FIFO occupancy <= RL (read-clock domain)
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
    wire [P-1:0] gwptr;                 // Write pointer, Gray   (wclk domain, combinational)
    reg  [P-1:0] r_gwptr;               // Write pointer, Gray   (wclk domain, registered: crosses to rclk)
    wire [P-1:0] rclk_gwptr;            // Write pointer, Gray   (synchronized to rclk)
    wire [P-1:0] rclk_dwptr;            // Write pointer, binary (decoded in rclk domain)

    // Read-domain signals
    wire [P-1:0] drptr;                 // Read pointer, binary  (rclk domain)
    wire [P-1:0] grptr;                 // Read pointer, Gray    (rclk domain, combinational)
    reg  [P-1:0] r_grptr;               // Read pointer, Gray    (rclk domain, registered: crosses to wclk)
    wire [P-1:0] wclk_grptr;            // Read pointer, Gray    (synchronized to wclk)
    wire [P-1:0] wclk_drptr;            // Read pointer, binary  (decoded in wclk domain)

    //-----------------------------------------------------------------------------------
    // Full / Empty logic
    //   Full  (wclk domain): address bits match, MSBs differ
    //   Empty (rclk domain): entire synchronized pointers match
    //-----------------------------------------------------------------------------------
    assign o_full  = (dwptr[A-1:0]      == wclk_drptr[A-1:0]) & (dwptr[A] ^ wclk_drptr[A]);
    assign o_empty = (rclk_dwptr[P-1:0] == drptr[P-1:0]);

    //-----------------------------------------------------------------------------------
    // Almost-full / almost-empty watermarks. P-bit unsigned subtraction wraps
    // modulo 2^P, and o_full enforces occupancy <= N <= 2^A < 2^P, so the
    // difference is exactly the live occupancy in each clock domain.
    //-----------------------------------------------------------------------------------
    wire [P-1:0] wclk_level = dwptr      - wclk_drptr;
    wire [P-1:0] rclk_level = rclk_dwptr - drptr;
    assign o_almost_full  = (wclk_level >= P'(WL));
    assign o_almost_empty = (rclk_level <= P'(RL));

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

    // The Gray pointer crosses from a register, not from the encoder: while the binary
    // pointer steps over several bits the XOR outputs can glitch, and the synchronizer
    // could capture a value that is neither the old pointer nor the new one.
    always_ff @(posedge i_wclk or negedge i_wrst_n) begin : GWPTR_REG
        if (!i_wrst_n) r_gwptr <= '0;
        else           r_gwptr <= gwptr;
    end : GWPTR_REG

    two_stage_synchronizer
    #(  .N              ( P              ))
    u_sync_gwptr_to_rclk
    (   .i_sdat         ( r_gwptr        ),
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

    // Registered for the same reason as r_gwptr
    always_ff @(posedge i_rclk or negedge i_rrst_n) begin : GRPTR_REG
        if (!i_rrst_n) r_grptr <= '0;
        else           r_grptr <= grptr;
    end : GRPTR_REG

    two_stage_synchronizer
    #(  .N              ( P              ))
    u_sync_grptr_to_wclk
    (   .i_sdat         ( r_grptr        ),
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
    // Port A = write port: i_aena=1, i_awena=1 when caller asks for a non-full write;
    //                       i_awstrb tied all-ones (no byte-merge in a FIFO).
    // Port B = read port:  i_bena=1 when caller asks for a non-empty read;
    //                       i_bwena tied 0 (the read side never writes).
    // RESET_RDAT=0 — async wrst_n/rrst_n live in the surrounding pointer logic,
    // not in the TDPRAM read register. Tie sync resets high.
    (* syn_noprune = 1, syn_preserve = 1 *)
    true_dual_port_memory
    #(  .D              ( D                  ),
        .N              ( N                  ),
        .A              ( A                  ),
        .REGISTERED     ( 1                  ),
        .RESET_RDAT     ( 0                  ),
        .MEM_INIT_FILE  ( ""                 ))
    u_true_dual_port_memory
    (   //-------- Port A: write side --------
        .i_aclk         ( i_wclk             ),
        .i_arst_n        ( 1'b1               ),
        .i_aadr         ( dwptr[A-1:0]       ),
        .i_aena         ( i_wena & ~o_full   ),
        .i_awena        ( 1'b1               ),
        .i_awstrb       ( {((D+7)/8){1'b1}}  ),
        .i_awdat        ( i_wdat             ),
        .o_ardat        ( /* unused */       ),
        //-------- Port B: read side ---------
        .i_bclk         ( i_rclk             ),
        .i_brst_n        ( 1'b1               ),
        .i_badr         ( drptr[A-1:0]       ),
        .i_bena         ( i_rena & ~o_empty  ),
        .i_bwena        ( 1'b0               ),
        .i_bwstrb       ( {((D+7)/8){1'b0}}  ),
        .i_bwdat        ( {D{1'b0}}          ),
        .o_brdat        ( o_rdat             ));

endmodule : fifo_asynchronous
`default_nettype wire
