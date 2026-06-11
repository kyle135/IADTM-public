//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_bus_interface.sv
//  Module:      mos_6502_bus_interface
//  Description:
//      External bus pin mapping for the MOS 6502 skeleton. Converts internal
//      memory-control signals and data/address buses into top-level bus pins.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_bus_interface
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address width in bits
    parameter integer D = 8                     // Data width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [A-1:0] i_addr,                // Effective address to drive
    input  wire  [D-1:0] i_write_data,          // Data to write during store
    input  wire          i_mem_read,            // Read request (currently unused)
    input  wire          i_mem_write,           // Write request
    input  wire  [D-1:0] i_read_data,           // Data returned from memory
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [A-1:0] o_addr,                // External address bus
    output logic [D-1:0] o_write_data,          // External write-data bus
    output logic         o_rd_wr_n,             // 1=read/idle, 0=write
    output logic [D-1:0] o_data_to_cpu          // Data forwarded to CPU datapath
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Wire / connectivity signals (pass-through assigns)
    logic w_mem_read_unused;            // Sink for unused read-request input

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_mem_read_unused = i_mem_read;
    assign o_addr            = i_addr;
    assign o_write_data      = i_write_data;
    assign o_rd_wr_n         = ~i_mem_write;
    assign o_data_to_cpu     = i_read_data;

endmodule : mos_6502_bus_interface
`default_nettype wire
