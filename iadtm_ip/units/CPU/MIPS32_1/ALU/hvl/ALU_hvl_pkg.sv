//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
//-----------------------------------------------------------------------------
package ALU_hvl_pkg;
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
    // DPI Functions
    //-------------------------------------------------------------------------
    import "DPI-C" function int32_t c_alu(
        input int32_t instruction,
        input int32_t program_counter,
        input int32_t GPR_a,
        input int32_t GPR_b,
        input int32_t GPR_c,
        input int32_t SPR_h,
        input int32_t SPR_l,
        inout int32_t GPR_a_result,
        inout int32_t GPR_b_result,
        inout int32_t GPR_c_result,
        inout int32_t SPR_h_result,
        inout int32_t SPR_l_result,
        inout int32_t SPR_o_result,
        inout int32_t SPR_z_result
    );   
    parameter string  DUT = "ALU";  // Name of DUT
    parameter integer N   = 32;     // Data path bit width   

    import ALU_hdl_pkg::*;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    `include "hvl/SequenceItems/src/ALU_SequenceItem.svh"
    `include "hvl/Config/src/ALU_Config.svh"
    `include "hvl/Sequence/src/ALU_Sequence.svh"
    `include "hvl/Sequencer/src/ALU_Sequencer.svh"
    `include "hvl/Monitor/src/ALU_Monitor.svh"
    `include "hvl/Driver/src/ALU_Driver.svh"
    `include "hvl/Predictor/src/ALU_Predictor.svh"
    `include "hvl/Agent/src/ALU_Agent.svh"
    `include "hvl/ScoreBoard/src/ALU_ScoreBoard.svh"
    `include "hvl/Environment/src/ALU_Environment.svh"
    `include "hvl/Test/src/ALU_Test.svh"

endpackage : ALU_hvl_pkg
