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
    `include "registers_config.svh"
    `include "registers_sequence_item.svh"
    `include "registers_sequencer.svh"
    `include "registers_driver.svh"
    `include "registers_monitor.svh"
    `include "registers_predictor.svh"
    `include "registers_score_board.svh"
    `include "registers_agent.svh"
    `include "registers_environment.svh"
    `include "registers_sequence.svh"
    `include "registers_test.svh"

endpackage : registers_hvl_pkg
`endif // __REGISTERS_HVL_PKG__SV
