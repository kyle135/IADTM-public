//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  HVL Package for MIPS32_1 top-level UVM Testbench.
//               Imports sub-module verification packages for passive agents
//               (ALU, ProgramCounter, InstructionDecoder, Registers).
//               Includes all MIPS32_1 top-level UVM components.
//-----------------------------------------------------------------------------
package MIPS32_1_hvl_pkg;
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
    // Import HDL package (MIPS32_1 opcodes, function codes, etc.)
    //-------------------------------------------------------------------------
    import MIPS32_1_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Import sub-module verification packages
    // Each sub-module package defines its own SequenceItem, Config, Sequencer,
    // Driver, Monitor, Predictor, Agent, ScoreBoard, Environment, and Test.
    // We import them here so the MIPS32_1 Environment can instantiate passive
    // agents of each type.
    //-------------------------------------------------------------------------
    import ALU_hvl_pkg::*;
    import ProgramCounter_hvl_pkg::*;
    import InstructionDecoder_hvl_pkg::*;
    import Registers_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "MIPS32_1";
    parameter integer D   = 32;
    parameter integer A   = 32;
    parameter integer I   = 16;
    parameter integer T   = 26;
    parameter integer R   = 32;
    parameter integer O   = $clog2(R);

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    //-------------------------------------------------------------------------
    // Include MIPS32_1 top-level UVM components (dependency order)
    //-------------------------------------------------------------------------
    `include "hvl/SequenceItems/src/MIPS32_1_SequenceItem.svh"
    `include "hvl/Config/src/MIPS32_1_Config.svh"
    `include "hvl/Sequence/src/MIPS32_1_Sequence.svh"
    `include "hvl/Sequencer/src/MIPS32_1_Sequencer.svh"
    `include "hvl/Monitor/src/MIPS32_1_Monitor.svh"
    `include "hvl/Driver/src/MIPS32_1_Driver.svh"
    `include "hvl/Predictor/src/MIPS32_1_Predictor.svh"
    `include "hvl/Agent/src/MIPS32_1_Agent.svh"
    `include "hvl/ScoreBoard/src/MIPS32_1_ScoreBoard.svh"
    `include "hvl/Environment/src/MIPS32_1_Environment.svh"
    `include "hvl/Test/src/MIPS32_1_Test.svh"

endpackage : MIPS32_1_hvl_pkg
