`ifndef __SHIFTROTATEDRIVER__SVH
    `define __SHIFTROTATEDRIVER__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_driver                                             ║
// ║ Description : UVM driver for the shift_rotate testbench. Receives            ║
// ║               ShiftRotateSequenceItems from the sequencer, drives           ║
// ║               a/shift_direction/shift_amount/shift_type onto the shared     ║
// ║               interface, triggers the capture event for the monitor, and    ║
// ║               publishes the stimulus item to the scoreboard via in_ap.      ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class shift_rotate_driver extends uvm_driver #(shift_rotate_sequence_item);
    typedef shift_rotate_driver this_type_t;
    `uvm_component_utils(shift_rotate_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual shift_rotate_interface                 intf;
    shift_rotate_config                            cfg;
    uvm_analysis_port #(shift_rotate_sequence_item) in_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        in_ap = new("in_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual shift_rotate_interface)::get(this, "", "intf", intf))
            `uvm_fatal("shift_rotate_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(shift_rotate_config)::get(this, "", "shift_rotate_config", cfg))
            `uvm_fatal("shift_rotate_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        shift_rotate_sequence_item item;
        // Initialise interface to known state
        intf.drive_inputs('d0, 1'b0, 'd0, 2'b00);

        forever begin
            seq_item_port.get_next_item(item);

            `uvm_info("shift_rotate_driver", item.sprint(), UVM_HIGH)

            // Drive stimulus
            intf.drive_inputs(item.a, item.shift_direction, item.shift_amount, item.shift_type);

            // Notify monitor that new stimulus is available
            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive

endclass : shift_rotate_driver
`endif // __SHIFTROTATEDRIVER__SVH
