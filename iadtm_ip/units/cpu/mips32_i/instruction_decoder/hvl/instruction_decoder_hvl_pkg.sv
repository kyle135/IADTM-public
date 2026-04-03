//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  HVL Package for instruction_decoder UVM Testbench.
//               No DPI-C needed — predictor is pure SystemVerilog.
//-----------------------------------------------------------------------------
package instruction_decoder_hvl_pkg;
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
    // Import HDL package (mips32_1 opcodes, function codes, etc.)
    //-------------------------------------------------------------------------
    import mips32_1_hdl_pkg::*;

    parameter string  DUT = "instruction_decoder";
    parameter integer D   = 32;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    //-------------------------------------------------------------------------
    // Include UVM components in dependency order
    //-------------------------------------------------------------------------
    `include "hvl/sequenceitems/src/instruction_decoder_sequence_item.svh"
    `include "hvl/config/src/instruction_decoder_config.svh"
    `include "hvl/sequence/src/instruction_decoder_sequence.svh"
    `include "hvl/sequencer/src/instruction_decoder_sequencer.svh"
    `include "hvl/monitor/src/instruction_decoder_monitor.svh"
    `include "hvl/driver/src/instruction_decoder_driver.svh"
    `include "hvl/predictor/src/instruction_decoder_predictor.svh"
    `include "hvl/agent/src/instruction_decoder_agent.svh"
    `include "hvl/scoreboard/src/instruction_decoder_scoreboard.svh"
    `include "hvl/environment/src/instruction_decoder_environment.svh"
    `include "hvl/test/src/instruction_decoder_test.svh"

endpackage : instruction_decoder_hvl_pkg
