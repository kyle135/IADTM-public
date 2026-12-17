// Author: Kyle D. Gilsdorf
`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   fifo_synchronous
// Description:
//   Single-clock synchronous FIFO using binary pointers with an extra MSB for
//   full/empty detection. Wraps a simple dual-port memory.
//---------------------------------------------------------------------------------------
module fifo_synchronous
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D = 32,         // Data bus width in bits
    parameter int       N = 1024,       // Number of elements (must be power of 2)
    parameter bit       REGISTERED = 1'b1 // 1 = registered (1-cycle) read; 0 = combinational read
)  (//----------------------------------//--------------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         i_clk,          // Clock
    input  wire         i_rst_n,        // Reset (active-low, asynchronous)
    //----------------------------------//--------------------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         i_wena,         // Write enable
    input  wire [D-1:0] i_wdat,         // Write data
    output wire         o_full,         // FIFO is full
    //----------------------------------//--------------------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         i_rena,         // Read enable
    output wire [D-1:0] o_rdat,         // Read data
    output wire         o_empty         // FIFO is empty
);

    //-----------------------------------------------------------------------------------
    // Derived parameters
    //-----------------------------------------------------------------------------------
    localparam int A = $clog2(N);       // Address bus width in bits
    localparam int P = A + 1;           // Pointer bus width (extra MSB for wrap detect)

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire [P-1:0] wptr;                  // Write pointer (binary)
    wire [P-1:0] rptr;                  // Read pointer (binary)

    //-----------------------------------------------------------------------------------
    // Full / Empty logic
    //   Full:  address bits match, MSBs differ  (writer has lapped reader)
    //   Empty: entire pointers match
    //-----------------------------------------------------------------------------------
    assign o_full  = (wptr[A-1:0] == rptr[A-1:0]) & (wptr[A] ^ rptr[A]);
    assign o_empty = (wptr[P-1:0] == rptr[P-1:0]);

    //-----------------------------------------------------------------------------------
    // Write pointer counter
    //-----------------------------------------------------------------------------------
    counter
    #(  .C              ( P              ))
    u_counter_wptr
    (   .i_clk          ( i_clk          ),
        .i_rst_n        ( i_rst_n        ),
        .i_inc          ( i_wena & ~o_full ),
        .o_cnt          ( wptr           ));

    //-----------------------------------------------------------------------------------
    // Read pointer counter
    //-----------------------------------------------------------------------------------
    counter
    #(  .C              ( P              ))
    u_counter_rptr
    (   .i_clk          ( i_clk          ),
        .i_rst_n        ( i_rst_n        ),
        .i_inc          ( i_rena & ~o_empty ),
        .o_cnt          ( rptr           ));

    //-----------------------------------------------------------------------------------
    // Memory
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory
    #(  .D              ( D              ),
        .N              ( N              ),
        .A              ( A              ),
        .REGISTERED     ( REGISTERED     ))
    u_simple_dual_port_memory
    (   .i_clk          ( i_clk          ),
        .i_rst_n        ( i_rst_n        ),
        .i_wadr         ( wptr[A-1:0]    ),
        .i_wena         ( i_wena & ~o_full ),
        .i_wstrb        ( {((D+7)/8){1'b1}} ),
        .i_wdat         ( i_wdat         ),
        .i_radr         ( rptr[A-1:0]    ),
        .i_rena         ( i_rena & ~o_empty ),
        .i_rstrb        ( {((D+7)/8){1'b1}} ),
        .i_einj_mask    ( {D{1'b0}}      ),
        .o_rdat         ( o_rdat         ));

endmodule : fifo_synchronous
`default_nettype wire
