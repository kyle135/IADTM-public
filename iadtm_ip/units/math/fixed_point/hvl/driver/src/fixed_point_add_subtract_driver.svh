`ifndef __FIXEDPOINTADDSUBTRACTDRIVER__SVH
    `define __FIXEDPOINTADDSUBTRACTDRIVER__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_add_subtract_driver                                   ║
// ║ Description : UVM driver for the fixed_point_add_subtract testbench. Receives  ║
// ║               FixedPointAddSubtractSequenceItems from the sequencer, drives ║
// ║               subtract/a/b/ci/signed_unsigned onto the shared interface,    ║
// ║               triggers the capture event for the monitor, and publishes the ║
// ║               stimulus item to the scoreboard via in_ap.                    ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class fixed_point_add_subtract_driver extends uvm_driver #(fixed_point_add_subtract_sequence_item);
    typedef fixed_point_add_subtract_driver this_type_t;
    `uvm_component_utils(fixed_point_add_subtract_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fixed_point_add_subtract_interface                          intf;
    fixed_point_add_subtract_config                                     cfg;
    uvm_analysis_port #(fixed_point_add_subtract_sequence_item)          in_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        in_ap = new("in_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual fixed_point_add_subtract_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fixed_point_add_subtract_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(fixed_point_add_subtract_config)::get(this, "", "fixed_point_add_subtract_config", cfg))
            `uvm_fatal("fixed_point_add_subtract_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        fixed_point_add_subtract_sequence_item item;
        // Initialise interface to known state
        intf.drive_inputs(1'b0, 'd0, 'd0, 1'b0, 1'b0);

        forever begin
            seq_item_port.get_next_item(item);

            `uvm_info("fixed_point_add_subtract_driver", item.sprint(), UVM_HIGH)

            // Drive stimulus
            intf.drive_inputs(item.subtract, item.a, item.b, item.ci, item.signed_unsigned);

            // Notify monitor that new stimulus is available
            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive

endclass : fixed_point_add_subtract_driver
`endif // __FIXEDPOINTADDSUBTRACTDRIVER__SVH
