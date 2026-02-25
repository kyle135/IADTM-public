`ifndef __COMPAREMONITOR__SVH
    `define __COMPAREMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the Compare testbench. Waits for the capture
//              event, samples DUT outputs (gt, eq, lt) after 1 time-unit
//              propagation delay, and publishes to the scoreboard.
//-----------------------------------------------------------------------------
class CompareMonitor extends uvm_monitor;
    typedef CompareMonitor this_type_t;
    `uvm_component_utils(CompareMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual CompareInterface                    intf;
    CompareConfig                               cfg;
    uvm_analysis_port #(CompareSequenceItem)    out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "CompareMonitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(CompareConfig)::get(this, "", "CompareConfig", cfg))
            `uvm_fatal("CompareMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual CompareInterface)::get(this, "", "intf", intf))
            `uvm_fatal("CompareMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        CompareSequenceItem item;

        forever begin
            cfg.capture.wait_trigger();
            item = CompareSequenceItem::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus
            item.a               = intf.a;
            item.b               = intf.b;
            item.signed_unsigned = intf.signed_unsigned;

            // Capture DUT outputs
            item.gt = intf.gt;
            item.eq = intf.eq;
            item.lt = intf.lt;

            `uvm_info("CompareMonitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : CompareMonitor
`endif // __COMPAREMONITOR__SVH
