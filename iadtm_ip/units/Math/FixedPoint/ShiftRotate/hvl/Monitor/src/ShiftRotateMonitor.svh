`ifndef __SHIFTROTATEMONITOR__SVH
    `define __SHIFTROTATEMONITOR__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : ShiftRotateMonitor                                            ║
// ║ Description : UVM monitor for the ShiftRotate testbench. Waits for the      ║
// ║               capture event from the driver, allows 1 time-unit for         ║
// ║               combinational propagation, then samples outputs from the DUT  ║
// ║               via the shared interface and publishes a ShiftRotateSeq­Item  ║
// ║               (with results filled in) to the scoreboard.                   ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class ShiftRotateMonitor extends uvm_monitor;
    typedef ShiftRotateMonitor this_type_t;
    `uvm_component_utils(ShiftRotateMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual ShiftRotateInterface                 intf;
    ShiftRotateConfig                            cfg;
    uvm_analysis_port #(ShiftRotateSequenceItem) out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ShiftRotateMonitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(ShiftRotateConfig)::get(this, "", "ShiftRotateConfig", cfg))
            `uvm_fatal("ShiftRotateMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual ShiftRotateInterface)::get(this, "", "intf", intf))
            `uvm_fatal("ShiftRotateMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        ShiftRotateSequenceItem item;

        forever begin
            cfg.capture.wait_trigger();
            item = ShiftRotateSequenceItem::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus
            item.a               = intf.a;
            item.shift_direction = intf.shift_direction;
            item.shift_amount    = intf.shift_amount;
            item.shift_type      = intf.shift_type;

            // Capture DUT output
            item.c = intf.c;

            `uvm_info("ShiftRotateMonitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : ShiftRotateMonitor
`endif // __SHIFTROTATEMONITOR__SVH
