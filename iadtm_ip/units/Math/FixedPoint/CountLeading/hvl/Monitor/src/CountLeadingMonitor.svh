`ifndef __COUNTLEADINGMONITOR__SVH
    `define __COUNTLEADINGMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the CountLeading testbench. Waits for the
//              capture event from the driver, allows 1 time-unit for
//              combinational propagation, then samples outputs from both
//              DUT instances via the shared interface and publishes a
//              CountLeadingSequenceItem to the scoreboard.
//-----------------------------------------------------------------------------
class CountLeadingMonitor extends uvm_monitor;
    typedef CountLeadingMonitor this_type_t;
    `uvm_component_utils(CountLeadingMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual CountLeadingInterface                 intf;
    CountLeadingConfig                            cfg;
    uvm_analysis_port #(CountLeadingSequenceItem) out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "CountLeadingMonitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(CountLeadingConfig)::get(this, "", "CountLeadingConfig", cfg))
            `uvm_fatal("CountLeadingMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual CountLeadingInterface)::get(this, "", "intf", intf))
            `uvm_fatal("CountLeadingMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        CountLeadingSequenceItem item;

        forever begin
            cfg.capture.wait_trigger();
            item = CountLeadingSequenceItem::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus (useful for debug / printing)
            item.a = intf.a;

            // Capture outputs from both modules
            item.c_clz = intf.c_clz;   // CountLeadingZeros
            item.c_clo = intf.c_clo;   // CountLeadingOnes

            `uvm_info("CountLeadingMonitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : CountLeadingMonitor
`endif // __COUNTLEADINGMONITOR__SVH
