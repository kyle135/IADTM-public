`ifndef __MULTIPLYMONITOR__SVH
    `define __MULTIPLYMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the Multiply testbench. Waits for the capture
//              event, samples DUT output (c) after 1 time-unit propagation
//              delay, and publishes to the scoreboard.
//-----------------------------------------------------------------------------
class MultiplyMonitor extends uvm_monitor;
    typedef MultiplyMonitor this_type_t;
    `uvm_component_utils(MultiplyMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual MultiplyInterface                    intf;
    MultiplyConfig                               cfg;
    uvm_analysis_port #(MultiplySequenceItem)    out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "MultiplyMonitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(MultiplyConfig)::get(this, "", "MultiplyConfig", cfg))
            `uvm_fatal("MultiplyMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual MultiplyInterface)::get(this, "", "intf", intf))
            `uvm_fatal("MultiplyMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        MultiplySequenceItem item;

        forever begin
            cfg.capture.wait_trigger();
            item = MultiplySequenceItem::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus
            item.a               = intf.a;
            item.b               = intf.b;
            item.signed_unsigned = intf.signed_unsigned;

            // Capture DUT output
            item.c = intf.c;

            `uvm_info("MultiplyMonitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : MultiplyMonitor
`endif // __MULTIPLYMONITOR__SVH
