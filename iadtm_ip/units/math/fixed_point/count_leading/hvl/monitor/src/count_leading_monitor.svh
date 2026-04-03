`ifndef __COUNTLEADINGMONITOR__SVH
    `define __COUNTLEADINGMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the count_leading testbench. Waits for the
//              capture event from the driver, allows 1 time-unit for
//              combinational propagation, then samples outputs from both
//              DUT instances via the shared interface and publishes a
//              count_leading_sequence_item to the scoreboard.
//-----------------------------------------------------------------------------
class count_leading_monitor extends uvm_monitor;
    typedef count_leading_monitor this_type_t;
    `uvm_component_utils(count_leading_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual count_leading_interface                 intf;
    count_leading_config                            cfg;
    uvm_analysis_port #(count_leading_sequence_item) out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "count_leading_monitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(count_leading_config)::get(this, "", "count_leading_config", cfg))
            `uvm_fatal("count_leading_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual count_leading_interface)::get(this, "", "intf", intf))
            `uvm_fatal("count_leading_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        count_leading_sequence_item item;

        forever begin
            cfg.capture.wait_trigger();
            item = count_leading_sequence_item::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus (useful for debug / printing)
            item.a = intf.a;

            // Capture outputs from both modules
            item.c_clz = intf.c_clz;   // count_leading_zeros
            item.c_clo = intf.c_clo;   // count_leading_ones

            `uvm_info("count_leading_monitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : count_leading_monitor
`endif // __COUNTLEADINGMONITOR__SVH
