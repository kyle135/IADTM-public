`ifndef __COMPAREDRIVER__SVH
    `define __COMPAREDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the compare testbench. Receives sequence items,
//              drives a/b/signed_unsigned onto the interface, triggers the
//              capture event for the monitor, and publishes stimulus to the
//              scoreboard via in_ap.
//-----------------------------------------------------------------------------
class compare_driver extends uvm_driver #(compare_sequence_item);
    typedef compare_driver this_type_t;
    `uvm_component_utils(compare_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual compare_interface                    intf;
    compare_config                               cfg;
    uvm_analysis_port #(compare_sequence_item)    in_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        in_ap = new("in_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual compare_interface)::get(this, "", "intf", intf))
            `uvm_fatal("compare_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(compare_config)::get(this, "", "compare_config", cfg))
            `uvm_fatal("compare_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        compare_sequence_item item;
        intf.drive_inputs('d0, 'd0, 1'b0);

        forever begin
            seq_item_port.get_next_item(item);
            `uvm_info("compare_driver", item.sprint(), UVM_HIGH)

            intf.drive_inputs(item.a, item.b, item.signed_unsigned);

            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive

endclass : compare_driver
`endif // __COMPAREDRIVER__SVH
