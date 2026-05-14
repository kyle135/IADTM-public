//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Driver
//-----------------------------------------------------------------------------
`ifndef __UNARY_DRIVER_SVH__
    `define __UNARY_DRIVER_SVH__

class unary_driver extends uvm_driver #(unary_sequence_item);
    typedef unary_driver this_type_t;
    `uvm_component_utils(unary_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual unary_interface                    intf;
    unary_config                               cfg;
    uvm_analysis_port #(unary_sequence_item)   in_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new (string name = "unary_driver", uvm_component parent);
        super.new (name, parent);
        in_ap = new ("in_ap", this);
    endfunction : new

    function void build_phase (uvm_phase phase);
        super.build_phase (phase);

        if (!uvm_config_db#(virtual unary_interface)::get (this, "", "intf", intf))
            `uvm_fatal ("unary_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(unary_config)::get (this, "", "cfg", cfg))
            `uvm_fatal ("unary_driver", {"Configuration object must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase (uvm_phase phase);
        drive ();
    endtask : run_phase

    virtual task drive ();
        unary_sequence_item item;
        intf.drive_inputs ('0);

        forever begin
            seq_item_port.get_next_item (item);

            `uvm_info ("unary_driver", item.sprint(), UVM_LOW);
            intf.drive_inputs (item.a);

            // Trigger so the monitor knows to capture the output.
            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive

endclass : unary_driver

`endif // __UNARY_DRIVER_SVH__

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Drives a single input
//                                   vector and pings the capture event.
//-----------------------------------------------------------------------------
