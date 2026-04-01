//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  HVL Package for apb_memory_interface UVM Testbench.
//               No DPI-C needed — predictor is pure SystemVerilog.
//-----------------------------------------------------------------------------
package apb_memory_interface_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    typedef byte unsigned       uint8_t;
    typedef byte signed         int8_t;
    typedef shortint unsigned   uint16_t;
    typedef shortint signed     int16_t;
    typedef int unsigned        uint32_t;
    typedef int signed          int32_t;
    typedef longint unsigned    uint64_t;
    typedef longint signed      int64_t;

    //-------------------------------------------------------------------------
    // Import HDL package
    //-------------------------------------------------------------------------
    import apb_hdl_pkg::*;

    parameter string  DUT = "apb_memory_interface";
    parameter integer D   = 32;
    parameter integer N   = 1024;
    parameter integer A   = 10;     // $clog2(N)
    parameter integer B   = 4;      // D / 8
    parameter integer O   = 1;

    // Keep a single strongly-typed virtual interface alias across TB + UVM classes.
    typedef virtual apb_memory_interface_interface #(D, A, B, O) apb_vif_t;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    //-------------------------------------------------------------------------
    // Include UVM components in dependency order
    //-------------------------------------------------------------------------
    `include "hvl/sequence_items/src/apb_memory_interface_sequence_item.svh"
    `include "hvl/config/src/apb_memory_interface_config.svh"
    `include "hvl/sequence/src/apb_memory_interface_sequence.svh"
    `include "hvl/sequencer/src/apb_memory_interface_sequencer.svh"
    `include "hvl/monitor/src/apb_memory_interface_monitor.svh"
    `include "hvl/driver/src/apb_memory_interface_driver.svh"
    `include "hvl/predictor/src/apb_memory_interface_predictor.svh"
    `include "hvl/agent/src/apb_memory_interface_agent.svh"
    `include "hvl/score_board/src/apb_memory_interface_score_board.svh"
    `include "hvl/environment/src/apb_memory_interface_environment.svh"
    `include "hvl/test/src/apb_memory_interface_test.svh"

endpackage : apb_memory_interface_hvl_pkg
