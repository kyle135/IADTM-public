// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_hdl_pkg                                            ║
// ║ Description : UVM verification-environment package for the shift_rotate IP.  ║
// ║               Includes all UVM class files in dependency order.             ║
// ║               The shift_rotate_interface (SystemVerilog interface) is compiled ║
// ║               as a separate source file — it cannot live inside a package.  ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
package shift_rotate_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/shift_rotate_config.svh"
    `include "hvl/SequenceItems/src/shift_rotate_sequence_item.svh"
    `include "hvl/Sequence/src/shift_rotate_sequence.svh"
    `include "hvl/Sequencer/src/shift_rotate_sequencer.svh"
    `include "hvl/Monitor/src/shift_rotate_monitor.svh"
    `include "hvl/Driver/src/shift_rotate_driver.svh"
    `include "hvl/Agent/src/shift_rotate_agent.svh"
    `include "hvl/ScoreBoard/src/shift_rotate_score_board.svh"
    `include "hvl/Environment/src/shift_rotate_environment.svh"
    `include "hvl/Test/src/shift_rotate_test.svh"

endpackage : shift_rotate_hdl_pkg
