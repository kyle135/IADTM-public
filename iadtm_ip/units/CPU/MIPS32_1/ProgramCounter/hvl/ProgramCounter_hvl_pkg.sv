//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  HVL Package for ProgramCounter UVM Testbench.
//               No DPI-C needed — predictor is pure SystemVerilog.
//-----------------------------------------------------------------------------
package ProgramCounter_hvl_pkg;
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
    // Import HDL package (MIPS32_1 opcodes, function codes, etc.)
    //-------------------------------------------------------------------------
    import MIPS32_1_hdl_pkg::*;

    parameter string  DUT = "ProgramCounter";
    parameter integer A   = 32;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    //-------------------------------------------------------------------------
    // Include UVM components in dependency order
    //-------------------------------------------------------------------------
    `include "hvl/SequenceItems/src/ProgramCounter_SequenceItem.svh"
    `include "hvl/Config/src/ProgramCounter_Config.svh"
    `include "hvl/Sequence/src/ProgramCounter_Sequence.svh"
    `include "hvl/Sequencer/src/ProgramCounter_Sequencer.svh"
    `include "hvl/Monitor/src/ProgramCounter_Monitor.svh"
    `include "hvl/Driver/src/ProgramCounter_Driver.svh"
    `include "hvl/Predictor/src/ProgramCounter_Predictor.svh"
    `include "hvl/Agent/src/ProgramCounter_Agent.svh"
    `include "hvl/ScoreBoard/src/ProgramCounter_ScoreBoard.svh"
    `include "hvl/Environment/src/ProgramCounter_Environment.svh"
    `include "hvl/Test/src/ProgramCounter_Test.svh"

endpackage : ProgramCounter_hvl_pkg
