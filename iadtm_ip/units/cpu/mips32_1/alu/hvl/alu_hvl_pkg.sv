//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
//-----------------------------------------------------------------------------
package alu_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import mips32_1_hdl_pkg::*;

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
        input int32_t gpr_a,
        input int32_t gpr_b,
        input int32_t gpr_c,
        input int32_t SPR_h,
        input int32_t SPR_l,
        inout int32_t gpr_a_result,
        inout int32_t gpr_b_result,
        inout int32_t gpr_c_result,
        inout int32_t SPR_h_result,
        inout int32_t SPR_l_result,
        inout int32_t SPR_o_result,
        inout int32_t SPR_z_result,
        inout int32_t write_enables     // bit 0 GPR, bit 1 Hi, bit 2 Lo
    );
    parameter string  DUT = "alu";  // Name of DUT
    parameter integer D   = 32;     // Data path bit width   

    import alu_hdl_pkg::*;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    `include "sequence_items/src/alu_sequence_item.svh"
    `include "config/src/alu_config.svh"
    `include "sequence/src/alu_sequence.svh"
    `include "sequencer/src/alu_sequencer.svh"
    `include "monitor/src/alu_monitor.svh"
    `include "driver/src/alu_driver.svh"
    `include "predictor/src/alu_predictor.svh"
    `include "agent/src/alu_agent.svh"
    `include "score_board/src/alu_score_board.svh"
    `include "environment/src/alu_environment.svh"
    `include "test/src/alu_test.svh"

endpackage : alu_hvl_pkg
