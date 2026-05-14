//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Monitor
//-----------------------------------------------------------------------------
`ifndef __UNARY_MONITOR_SVH__
    `define __UNARY_MONITOR_SVH__

class unary_monitor extends uvm_monitor;
    typedef unary_monitor this_type_t;
    `uvm_component_utils(unary_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual unary_interface                    intf;
    unary_config                               cfg;
    // The monitor is a publisher: it broadcasts the output of the DUT.
    uvm_analysis_port #(unary_sequence_item)   out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new (string name = "unary_monitor", uvm_component parent);
        super.new (name, parent);
        out_ap = new ("out_ap", this);
    endfunction : new

    function void build_phase (uvm_phase phase);
        super.build_phase (phase);
        if (!uvm_config_db#(unary_config)::get(this, "", "cfg", cfg))
            `uvm_fatal ("unary_monitor", {"Configuration object must be set for ", get_full_name(), ".cfg"});
        if (!uvm_config_db#(virtual unary_interface)::get(this, "", "intf", intf))
            `uvm_fatal ("unary_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"});
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor ();
        unary_sequence_item item;
        item = unary_sequence_item::type_id::create("item");

        forever begin
            // Wait for the driver to ping us that inputs are stable.
            cfg.capture.wait_trigger ();

            // Allow combinational paths to settle before sampling.
            #1 intf.capture_outputs (item.c);
            `uvm_info ("unary_monitor", item.sprint(), UVM_LOW);
            // Forward sampled output to the scoreboard.
            out_ap.write (item);
        end
    endtask : monitor

endclass : unary_monitor

`endif // __UNARY_MONITOR_SVH__

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Captures DUT output 1
//                                   time unit after the driver's capture ping.
//-----------------------------------------------------------------------------
