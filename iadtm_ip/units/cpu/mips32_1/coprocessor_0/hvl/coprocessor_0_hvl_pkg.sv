//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_hvl_pkg.sv
// Description:  HVL package for coprocessor_0 UVM verification.
//---------------------------------------------------------------------------
package coprocessor_0_hvl_pkg;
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

    import coprocessor_0_hdl_pkg::*;
    import mips32_1_hdl_pkg::*;

    parameter string  DUT = "coprocessor_0";
    parameter integer D   = 32;
    // CP0 cp0_addr width — 8-bit {rd[4:0], sel[2:0]} composite per MIPS32r2.
    parameter integer O   = 8;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    `include "sequence_items/src/coprocessor_0_sequence_item.svh"
    `include "config/src/coprocessor_0_config.svh"
    `include "sequence/src/coprocessor_0_sequence.svh"
    `include "sequencer/src/coprocessor_0_sequencer.svh"
    `include "monitor/src/coprocessor_0_monitor.svh"
    `include "driver/src/coprocessor_0_driver.svh"
    `include "predictor/src/coprocessor_0_predictor.svh"
    `include "agent/src/coprocessor_0_agent.svh"
    `include "score_board/src/coprocessor_0_score_board.svh"
    `include "environment/src/coprocessor_0_environment.svh"
    `include "test/src/coprocessor_0_test.svh"

endpackage : coprocessor_0_hvl_pkg
