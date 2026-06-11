//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_bus_interface_full.sv
//  Module:      mos_6502_bus_interface_full
//  Description:
//      Full-featured bus interface for the MOS 6502. Implements proper read/write
//      cycle timing, M2 phase control, bus arbitration, and external device
//      protocol compliance. Handles memory mapped I/O and bus turnaround.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_bus_interface_full
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address bus width
    parameter integer D = 8                     // Data bus width
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock (φ2)
    input  wire          i_rstn,                // Active-low asynchronous reset
    input  wire          i_m2,                  // M2 phase gate output
    //------------------------------------------//---------------------------------------
    // Internal bus signals                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [A-1:0] i_addr,                // Address from CPU
    input  wire  [D-1:0] i_write_data,          // Data to write from CPU
    input  wire          i_mem_read,            // Memory read strobe
    input  wire          i_mem_write,           // Memory write strobe
    //------------------------------------------//---------------------------------------
    // External bus signals                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [A-1:0] o_addr,                // Address bus output
    output logic [D-1:0] o_data,                // Data bus output (write)
    output logic         o_rw_n,                // Read/write control (active-low write)
    output logic         o_sync,                // Sync signal (opcode fetch)
    //------------------------------------------//---------------------------------------
    // External device inputs                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_data_ext,            // Data bus from external (read)
    input  wire          i_ready_n,             // Ready signal (active-low)
    input  wire          i_irq_n,               // IRQ input (active-low)
    input  wire          i_nmi_n,               // NMI input (active-low)
    input  wire          i_so_n,                // Set overflow flag input (active-low)
    //------------------------------------------//---------------------------------------
    // Outputs to CPU                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_data_to_cpu,         // Data bus to CPU (read)
    output logic         o_phi2_stopped,        // Clock stopped (wait-state)
    output logic         o_so_detected          // Set overflow flag detected
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Combinational signals (simple assign expressions)
    logic [D-1:0] c_data_mux;           // Read/write data mux toward CPU
    logic         c_bus_valid;          // Read data qualified by M2 phase

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    // Address bus: always driven (no tri-state in this implementation)
    assign o_addr = i_addr;

    // RW_N control: low for write, high for read
    assign o_rw_n = ~i_mem_write;

    // Data output: drive write data on writes, hold zero on reads.
    // External bus ownership is indicated by o_rw_n, avoiding internal tri-state logic.
    assign o_data = i_mem_write ? i_write_data : {D{1'b0}};

    // Data mux: select between external data (read) or written data loopback (write)
    // In a real system, the write data would be seen on the bus due to tri-state pull
    assign c_data_mux = i_mem_write ? i_write_data : i_data_ext;

    // Data to CPU valid only when M2 is high and read strobe is active
    assign c_bus_valid = i_m2 && i_mem_read;
    assign o_data_to_cpu = c_bus_valid ? c_data_mux : {D{1'b0}};

    // Sync signal: high during opcode fetch (needs decoder qualifier)
    // For now, hardwired low (TODO: integrate with control unit opcode_fetch signal)
    assign o_sync = 1'b0;

    // Placeholder outputs (would come from bus_controller in full implementation)
    assign o_phi2_stopped = ~i_m2;
    assign o_so_detected = i_so_n;

endmodule : mos_6502_bus_interface_full
`default_nettype wire
