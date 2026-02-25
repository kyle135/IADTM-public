`ifndef __SHIFTROTATEDRIVER__SVH
    `define __SHIFTROTATEDRIVER__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : ShiftRotateDriver                                             ║
// ║ Description : UVM driver for the ShiftRotate testbench. Receives            ║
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
class ShiftRotateDriver extends uvm_driver #(ShiftRotateSequenceItem);
    typedef ShiftRotateDriver this_type_t;
    `uvm_component_utils(ShiftRotateDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual ShiftRotateInterface                 intf;
    ShiftRotateConfig                            cfg;
    uvm_analysis_port #(ShiftRotateSequenceItem) in_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        in_ap = new("in_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual ShiftRotateInterface)::get(this, "", "intf", intf))
            `uvm_fatal("ShiftRotateDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(ShiftRotateConfig)::get(this, "", "ShiftRotateConfig", cfg))
            `uvm_fatal("ShiftRotateDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        ShiftRotateSequenceItem item;
        // Initialise interface to known state
        intf.drive_inputs('d0, 1'b0, 'd0, 2'b00);

        forever begin
            seq_item_port.get_next_item(item);

            `uvm_info("ShiftRotateDriver", item.sprint(), UVM_HIGH)

            // Drive stimulus
            intf.drive_inputs(item.a, item.shift_direction, item.shift_amount, item.shift_type);

            // Notify monitor that new stimulus is available
            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive

endclass : ShiftRotateDriver
`endif // __SHIFTROTATEDRIVER__SVH
