//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_hvl_pkg
// Description:  UVM verification package for MIPS32 registers module.
//               Includes all UVM components in dependency order.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_HVL_PKG__SV
    `define __REGISTERS_HVL_PKG__SV
package registers_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import mips32_1_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    parameter integer D = 32;
    parameter integer A = 32;
    parameter integer I = 16;
    parameter integer T = 26;
    parameter integer R = 32;
    parameter integer O = $clog2(R);

    //-------------------------------------------------------------------------
    // UVM Component Includes (dependency order)
    //-------------------------------------------------------------------------
    `include "sequence_items/src/registers_sequence_item.svh"
    `include "config/src/registers_config.svh"
    `include "sequencer/src/registers_sequencer.svh"
    `include "driver/src/registers_driver.svh"
    `include "monitor/src/registers_monitor.svh"
    `include "predictor/src/registers_predictor.svh"
    `include "score_board/src/registers_score_board.svh"
    `include "agent/src/registers_agent.svh"
    `include "environment/src/registers_environment.svh"
    `include "sequence/src/registers_sequence.svh"
    `include "test/src/registers_test.svh"

endpackage : registers_hvl_pkg
`endif // __REGISTERS_HVL_PKG__SV
