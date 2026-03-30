`ifndef __MULTIPLYMONITOR__SVH
    `define __MULTIPLYMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the multiply testbench. Waits for the capture
//              event, samples DUT output (c) after 1 time-unit propagation
//              delay, and publishes to the scoreboard.
//-----------------------------------------------------------------------------
class multiply_monitor extends uvm_monitor;
    typedef multiply_monitor this_type_t;
    `uvm_component_utils(multiply_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual multiply_interface                    intf;
    multiply_config                               cfg;
    uvm_analysis_port #(multiply_sequence_item)    out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "multiply_monitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(multiply_config)::get(this, "", "multiply_config", cfg))
            `uvm_fatal("multiply_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual multiply_interface)::get(this, "", "intf", intf))
            `uvm_fatal("multiply_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        multiply_sequence_item item;

        forever begin
            cfg.capture.wait_trigger();
            item = multiply_sequence_item::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus
            item.a               = intf.a;
            item.b               = intf.b;
            item.signed_unsigned = intf.signed_unsigned;

            // Capture DUT output
            item.c = intf.c;

            `uvm_info("multiply_monitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : multiply_monitor
`endif // __MULTIPLYMONITOR__SVH
