`ifndef __ADDDRIVER__SVH
    `define __ADDDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the adder testbench. Receives AddSequenceItems
//              from the sequencer, drives a/b/ci onto the shared interface
//              (which feeds all 7 adder instances), triggers the capture
//              event for the monitor, and publishes the stimulus item to the
//              scoreboard via in_ap.
//
//              signed_unsigned is always driven to 0 (unsigned mode) so that
//              all 7 adders produce comparable raw carry-out on co.
//-----------------------------------------------------------------------------
class add_driver extends uvm_driver #(add_sequence_item);
    typedef add_driver this_type_t;
    `uvm_component_utils(add_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual add_interface                 intf;
    add_config                            cfg;
    uvm_analysis_port #(add_sequence_item) in_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        in_ap = new("in_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual add_interface)::get(this, "", "intf", intf))
            `uvm_fatal("add_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(add_config)::get(this, "", "cfg", cfg))
            `uvm_fatal("add_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        add_sequence_item item;
        // Initialise interface to known state
        intf.drive_inputs('d0, 'd0, 1'b0, 1'b0);

        forever begin
            seq_item_port.get_next_item(item);

            `uvm_info("add_driver", item.sprint(), UVM_HIGH)

            // Drive stimulus — signed_unsigned held at 0 (unsigned mode)
            intf.drive_inputs(item.a, item.b, item.ci, 1'b0);

            // Notify monitor that new stimulus is available
            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive

endclass : add_driver
`endif // __ADDDRIVER__SVH
