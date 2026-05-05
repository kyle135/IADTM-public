//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  HVL Package for mips32_1 top-level UVM Testbench.
//               Imports sub-module verification packages for passive agents
//               (alu, program_counter, instruction_decoder, registers,
//                memory_management_unit, coprocessor_0, coprocessor_1).
//               Includes all mips32_1 top-level UVM components.
//-----------------------------------------------------------------------------
package mips32_1_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    //-------------------------------------------------------------------------
    // C-type definitions
    //-------------------------------------------------------------------------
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

    //-------------------------------------------------------------------------
    // Import sub-module verification packages
    // Each sub-module package defines its own SequenceItem, Config, Sequencer,
    // Driver, Monitor, Predictor, Agent, ScoreBoard, Environment, and Test.
    // We import them here so the mips32_1 Environment can instantiate passive
    // agents of each type.
    //-------------------------------------------------------------------------
    import alu_hvl_pkg::*;
    import program_counter_hvl_pkg::*;
    import instruction_decoder_hvl_pkg::*;
    import registers_hvl_pkg::*;
    import memory_management_unit_hvl_pkg::*;
    import coprocessor_0_hvl_pkg::*;
    import coprocessor_1_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "mips32_1";
    parameter integer D   = 32;
    parameter integer A   = 32;
    parameter integer I   = 16;
    parameter integer T   = 26;
    parameter integer R   = 32;
    parameter integer O   = $clog2(R);

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    //-------------------------------------------------------------------------
    // Include mips32_1 top-level UVM components (dependency order)
    //-------------------------------------------------------------------------
    `include "sequence_items/src/mips32_1_sequence_item.svh"
    `include "config/src/mips32_1_config.svh"
    `include "sequence/src/mips32_1_sequence.svh"
    `include "sequencer/src/mips32_1_sequencer.svh"
    `include "monitor/src/mips32_1_monitor.svh"
    `include "driver/src/mips32_1_driver.svh"
    `include "predictor/src/mips32_1_predictor.svh"
    `include "agent/src/mips32_1_agent.svh"
    `include "score_board/src/mips32_1_score_board.svh"
    `include "environment/src/mips32_1_environment.svh"
    `include "test/src/mips32_1_test.svh"

endpackage : mips32_1_hvl_pkg
