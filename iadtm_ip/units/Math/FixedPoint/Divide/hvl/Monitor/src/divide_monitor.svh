`ifndef __DIVIDEMONITOR__SVH
    `define __DIVIDEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the divide testbench. Waits for the capture
//              event, samples DUT output (c) after 1 time-unit propagation
//              delay, and publishes to the scoreboard.
//-----------------------------------------------------------------------------
class divide_monitor extends uvm_monitor;
    typedef divide_monitor this_type_t;
    `uvm_component_utils(divide_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual divide_interface                    intf;
    divide_config                               cfg;
    uvm_analysis_port #(divide_sequence_item)    out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "divide_monitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(divide_config)::get(this, "", "divide_config", cfg))
            `uvm_fatal("divide_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual divide_interface)::get(this, "", "intf", intf))
            `uvm_fatal("divide_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        divide_sequence_item item;

        forever begin
            cfg.capture.wait_trigger();
            item = divide_sequence_item::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus
            item.a               = intf.a;
            item.b               = intf.b;
            item.signed_unsigned = intf.signed_unsigned;

            // Capture DUT output
            item.c = intf.c;

            `uvm_info("divide_monitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : divide_monitor
`endif // __DIVIDEMONITOR__SVH
