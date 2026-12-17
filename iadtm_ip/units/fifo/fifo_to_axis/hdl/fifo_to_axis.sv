// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        fifo_to_axis.sv
//  Module:      fifo_to_axis
//  Description: Bridges a FIFO to an AXI-Stream interface. Reads data from FIFO and
//               outputs it on AXI-Stream with ready/valid handshake. Uses axis_buffer
//               for pipelining and supports configurable data width.
//  Date:        2025-07-24
//---------------------------------------------------------------------------------------
`default_nettype none
module fifo_to_axis
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int         AXD = 32              // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           clk,                  // Core clock
    input  wire           rst_n,                 // Core reset (active-low)
    //------------------------------------------//---------------------------------------
    // FIFO Interface                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           fifo_rena,            // FIFO Read enable
    input  wire [AXD-1:0] fifo_rdata,           // FIFO Read data
    input  wire           fifo_empty,           // FIFO No more read data.
    //------------------------------------------//---------------------------------------
    // AXI-Stream Interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           axis_tready,          // Target is ready for AXI-Stream data. 
    output wire           axis_tvalid,          // The AXI-Stream data is valid.
    output wire [AXD-1:0] axis_tdata            // the AXI-Stream data.
);
    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    wire fifo_ready;
    wire axis_tvalid_c;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign fifo_rena  = ~fifo_empty & fifo_ready;
    assign axis_tvalid = axis_tvalid_c;
    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    axis_buffer
    #(  //-----------------------------------//------------------------------------------
        // Parameters                        // Descriptions
        //-----------------------------------//------------------------------------------
        .D              ( AXD             )) // AXI Stream Data bus width in bits
    u_AXIS_Buffer                            //------------------------------------------
    (   //-----------------------------------//------------------------------------------
        // Global Signals                    // Direction, size and descriptions
        //-----------------------------------//------------------------------------------
        .axis_clk       ( clk             ), // [I][1] AXI Stream clock
        .axis_rst_n      ( rst_n            ), // [I][1] AXI Stream reset (active low)
        //-----------------------------------//------------------------------------------
        // Unbuffered AXI Stream Interface   // Direction, size and descriptions
        //-----------------------------------//------------------------------------------
        .axis_in_ready  ( fifo_ready      ), // [O][1] AXI Stream input ready
        .axis_in_valid  (~fifo_empty      ), // [I][1] AXI Stream input valid
        .axis_in_data   ( fifo_rdata      ), // [I][D] AXI Stream input data
        //-----------------------------------//------------------------------------------
        // Buffered AXI Stream Interface     // Direction, size and descriptions
        //-----------------------------------//------------------------------------------
        .axis_out_ready ( axis_tready     ), // [I][1] AXI Stream output ready
        .axis_out_valid ( axis_tvalid_c   ), // [O][1] AXI Stream output valid
        .axis_out_data  ( axis_tdata      ));// [O][D] AXI Stream output data

endmodule : fifo_to_axis
`default_nettype wire
