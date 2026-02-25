//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_hvl_pkg
// Description:  UVM verification package for MIPS32 Registers module.
//               Includes all UVM components in dependency order.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_HVL_PKG__SV
    `define __REGISTERS_HVL_PKG__SV
package Registers_hvl_pkg;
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
    `include "Registers_Config.svh"
    `include "Registers_SequenceItem.svh"
    `include "Registers_Sequencer.svh"
    `include "Registers_Driver.svh"
    `include "Registers_Monitor.svh"
    `include "Registers_Predictor.svh"
    `include "Registers_ScoreBoard.svh"
    `include "Registers_Agent.svh"
    `include "Registers_Environment.svh"
    `include "Registers_Sequence.svh"
    `include "Registers_Test.svh"

endpackage : Registers_hvl_pkg
`endif // __REGISTERS_HVL_PKG__SV
