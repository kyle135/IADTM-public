`ifndef __SHIFTROTATEMONITOR__SVH
    `define __SHIFTROTATEMONITOR__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_monitor                                            ║
// ║ Description : UVM monitor for the shift_rotate testbench. Waits for the      ║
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
class shift_rotate_monitor extends uvm_monitor;
    typedef shift_rotate_monitor this_type_t;
    `uvm_component_utils(shift_rotate_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual shift_rotate_interface                 intf;
    shift_rotate_config                            cfg;
    uvm_analysis_port #(shift_rotate_sequence_item) out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "shift_rotate_monitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(shift_rotate_config)::get(this, "", "shift_rotate_config", cfg))
            `uvm_fatal("shift_rotate_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual shift_rotate_interface)::get(this, "", "intf", intf))
            `uvm_fatal("shift_rotate_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        shift_rotate_sequence_item item;

        forever begin
            cfg.capture.wait_trigger();
            item = shift_rotate_sequence_item::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus
            item.a               = intf.a;
            item.shift_direction = intf.shift_direction;
            item.shift_amount    = intf.shift_amount;
            item.shift_type      = intf.shift_type;

            // Capture DUT output
            item.c = intf.c;

            `uvm_info("shift_rotate_monitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : shift_rotate_monitor
`endif // __SHIFTROTATEMONITOR__SVH
