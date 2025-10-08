//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdor@asu.edu)
//  File:        AXIS_To_FIFO.sv
//  Module:      AXIS_To_FIFO
//  Description: AXI-Stream to FIFO interface. Handles AXI-Stream input and drives FIFO
//               output signals.
//  Date:        2025-07-15
//---------------------------------------------------------------------------------------
`default_nettype none
module AXIS_To_FIFO
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Descriptions 
    //---------------------------------------//------------------------------------------
    parameter integer     AXD = 64           // Read/Write Data bus width in bits
)  (//---------------------------------------//------------------------------------------
    // Global Signals                        // Descriptions
    //---------------------------------------//------------------------------------------
    input  wire           axis_clk,          // AXI Stream clock
    input  wire           axis_rstn,         // AXI Stream reset (active low)    
    //---------------------------------------//------------------------------------------
    // AXI-Stream data                       // Direction, size and descriptions
    //---------------------------------------//------------------------------------------
    output wire           axis_tready,       // AXI Stream ready signal
    input  wire           axis_tvalid,       // AXI Stream valid signal
    input  wire [AXD-1:0] axis_tdata,        // AXI Stream data output
    //---------------------------------------//------------------------------------------
    // FIFO Interface                        // Direction, size and descriptions
    //---------------------------------------//------------------------------------------
    output wire [AXD-1:0] fifo_wdata,        // FIFO data input
    output wire           fifo_wena,         // FIFO write enable signal
    input  wire           fifo_full          // FIFO full signal
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Internal signals and registers
    //-----------------------------------------------------------------------------------
    wire [AXD-1:0] axis_out_data;            // FIFO read data
    wire           axis_out_valid;           // FIFO read valid signal

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign fifo_wdata = axis_out_data;
    assign fifo_wena = axis_out_valid && ~fifo_full;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module instantiation
    //-----------------------------------------------------------------------------------
    // AXIS_Buffer 
    AXIS_Buffer 
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D              ( AXD                   )) // Data bus width in bits
    u_AXIS_Buffer                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // AXI-Stream Global Signals               // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .axis_clk       ( axis_clk              ), // [I][1] AXI Stream clock
        .axis_rstn      ( axis_rstn             ), // [I][1] AXI Stream reset (active low)
        //-----------------------------------------//------------------------------------
        // Ubuffered AXI-Stream data               // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .axis_in_ready  ( axis_tready           ), // [O][1] AXI Stream ready
        .axis_in_valid  ( axis_tvalid           ), // [I][1] AXI Stream valid
        .axis_in_data   ( axis_tdata            ), // [I][D] AXI Stream data
        //-----------------------------------------//------------------------------------
        // Buffered AXI-Stream data                // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .axis_out_ready ( ~fifo_full            ), // [I][1] AXI Stream ready
        .axis_out_valid ( axis_out_valid        ), // [O][1] AXI Stream valid
        .axis_out_data  ( axis_out_data         ));// [O][D] AXI Stream data

endmodule : AXIS_To_FIFO
`default_nettype wire