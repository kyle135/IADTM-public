//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  HVL Package for coprocessor_1 UVM Testbench.
//---------------------------------------------------------------------------
package coprocessor_1_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    typedef byte unsigned     uint8_t;
    typedef byte signed       int8_t;
    typedef shortint unsigned uint16_t;
    typedef shortint signed   int16_t;
    typedef int unsigned      uint32_t;
    typedef int signed        int32_t;
    typedef longint unsigned  uint64_t;
    typedef longint signed    int64_t;

    //-------------------------------------------------------------------------
    // Import HDL packages
    //-------------------------------------------------------------------------
    import coprocessor_1_hdl_pkg::*;
    import mips32_1_hdl_pkg::*;

    parameter string  DUT = "coprocessor_1";
    parameter integer D   = 32;
    parameter integer O   = 5;

    //-------------------------------------------------------------------------
    // Include UVM components in dependency order
    //-------------------------------------------------------------------------
    `include "sequence_items/src/coprocessor_1_sequence_item.svh"
    `include "config/src/coprocessor_1_config.svh"
    `include "sequence/src/coprocessor_1_sequence.svh"
    `include "sequencer/src/coprocessor_1_sequencer.svh"
    `include "monitor/src/coprocessor_1_monitor.svh"
    `include "driver/src/coprocessor_1_driver.svh"
    `include "predictor/src/coprocessor_1_predictor.svh"
    `include "agent/src/coprocessor_1_agent.svh"
    `include "score_board/src/coprocessor_1_score_board.svh"
    `include "environment/src/coprocessor_1_environment.svh"
    `include "test/src/coprocessor_1_test.svh"

endpackage : coprocessor_1_hvl_pkg
