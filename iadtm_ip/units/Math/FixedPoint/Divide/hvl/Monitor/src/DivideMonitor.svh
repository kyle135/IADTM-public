`ifndef __DIVIDEMONITOR__SVH
    `define __DIVIDEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the Divide testbench. Waits for the capture
//              event, samples DUT output (c) after 1 time-unit propagation
//              delay, and publishes to the scoreboard.
//-----------------------------------------------------------------------------
class DivideMonitor extends uvm_monitor;
    typedef DivideMonitor this_type_t;
    `uvm_component_utils(DivideMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual DivideInterface                    intf;
    DivideConfig                               cfg;
    uvm_analysis_port #(DivideSequenceItem)    out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "DivideMonitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(DivideConfig)::get(this, "", "DivideConfig", cfg))
            `uvm_fatal("DivideMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual DivideInterface)::get(this, "", "intf", intf))
            `uvm_fatal("DivideMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        DivideSequenceItem item;

        forever begin
            cfg.capture.wait_trigger();
            item = DivideSequenceItem::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus
            item.a               = intf.a;
            item.b               = intf.b;
            item.signed_unsigned = intf.signed_unsigned;

            // Capture DUT output
            item.c = intf.c;

            `uvm_info("DivideMonitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : DivideMonitor
`endif // __DIVIDEMONITOR__SVH
