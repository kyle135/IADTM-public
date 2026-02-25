`ifndef __FIXEDPOINTCOUNTLEADINGMONITOR__SVH
    `define __FIXEDPOINTCOUNTLEADINGMONITOR__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeadingMonitor                                 ║
// ║ Description : UVM monitor for the FixedPointCountLeading testbench. Waits   ║
// ║               for the capture event from the driver, allows 1 time-unit     ║
// ║               for combinational propagation, then samples outputs from      ║
// ║               both DUT wrapper instances via the shared interface and       ║
// ║               publishes a FixedPointCountLeadingSequenceItem to the         ║
// ║               scoreboard.                                                   ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointCountLeadingMonitor extends uvm_monitor;
    typedef FixedPointCountLeadingMonitor this_type_t;
    `uvm_component_utils(FixedPointCountLeadingMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FixedPointCountLeadingInterface                 intf;
    FixedPointCountLeadingConfig                            cfg;
    uvm_analysis_port #(FixedPointCountLeadingSequenceItem) out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FixedPointCountLeadingMonitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FixedPointCountLeadingConfig)::get(this, "", "FixedPointCountLeadingConfig", cfg))
            `uvm_fatal("FixedPointCountLeadingMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual FixedPointCountLeadingInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FixedPointCountLeadingMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        FixedPointCountLeadingSequenceItem item;

        forever begin
            cfg.capture.wait_trigger();
            item = FixedPointCountLeadingSequenceItem::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus (useful for debug / printing)
            item.a = intf.a;

            // Capture outputs from both wrapper modules
            item.c_clz = intf.c_clz;   // FixedPointCountLeadingZeros
            item.c_clo = intf.c_clo;   // FixedPointCountLeadingOnes

            `uvm_info("FixedPointCountLeadingMonitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : FixedPointCountLeadingMonitor
`endif // __FIXEDPOINTCOUNTLEADINGMONITOR__SVH
