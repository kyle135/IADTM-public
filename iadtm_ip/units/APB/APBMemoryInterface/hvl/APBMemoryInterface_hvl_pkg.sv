//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  HVL Package for APBMemoryInterface UVM Testbench.
//               No DPI-C needed — predictor is pure SystemVerilog.
//-----------------------------------------------------------------------------
package APBMemoryInterface_hvl_pkg;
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
    import APB_hdl_pkg::*;

    parameter string  DUT = "APBMemoryInterface";
    parameter integer D   = 32;
    parameter integer N   = 1024;
    parameter integer A   = 10;     // $clog2(N)
    parameter integer B   = 4;      // D / 8
    parameter integer O   = 1;

    // Keep a single strongly-typed virtual interface alias across TB + UVM classes.
    typedef virtual APBMemoryInterface_Interface #(D, A, B, O) apb_vif_t;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    //-------------------------------------------------------------------------
    // Include UVM components in dependency order
    //-------------------------------------------------------------------------
    `include "hvl/SequenceItems/src/APBMemoryInterface_SequenceItem.svh"
    `include "hvl/Config/src/APBMemoryInterface_Config.svh"
    `include "hvl/Sequence/src/APBMemoryInterface_Sequence.svh"
    `include "hvl/Sequencer/src/APBMemoryInterface_Sequencer.svh"
    `include "hvl/Monitor/src/APBMemoryInterface_Monitor.svh"
    `include "hvl/Driver/src/APBMemoryInterface_Driver.svh"
    `include "hvl/Predictor/src/APBMemoryInterface_Predictor.svh"
    `include "hvl/Agent/src/APBMemoryInterface_Agent.svh"
    `include "hvl/ScoreBoard/src/APBMemoryInterface_ScoreBoard.svh"
    `include "hvl/Environment/src/APBMemoryInterface_Environment.svh"
    `include "hvl/Test/src/APBMemoryInterface_Test.svh"

endpackage : APBMemoryInterface_hvl_pkg
