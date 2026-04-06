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

    `include "config/src/shift_rotate_config.svh"
    `include "sequence_items/src/shift_rotate_sequence_item.svh"
    `include "sequence/src/shift_rotate_sequence.svh"
    `include "sequencer/src/shift_rotate_sequencer.svh"
    `include "monitor/src/shift_rotate_monitor.svh"
    `include "driver/src/shift_rotate_driver.svh"
    `include "agent/src/shift_rotate_agent.svh"
    `include "score_board/src/shift_rotate_score_board.svh"
    `include "environment/src/shift_rotate_environment.svh"
    `include "test/src/shift_rotate_test.svh"

endpackage : shift_rotate_hdl_pkg
