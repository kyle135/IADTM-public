`ifndef __ADDMONITOR__SVH
    `define __ADDMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the adder testbench. Waits for the capture
//              event from the driver, allows 1 time-unit for combinational
//              propagation, then samples outputs from all 7 DUT instances
//              via the shared interface and publishes an add_sequence_item
//              (with results filled in) to the scoreboard.
//-----------------------------------------------------------------------------
class add_monitor extends uvm_monitor;
    typedef add_monitor this_type_t;
    `uvm_component_utils(add_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual add_interface                 intf;
    add_config                            cfg;
    uvm_analysis_port #(add_sequence_item) out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "add_monitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(add_config)::get(this, "", "cfg", cfg))
            `uvm_fatal("add_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual add_interface)::get(this, "", "intf", intf))
            `uvm_fatal("add_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        add_sequence_item item;

        forever begin
            cfg.capture.wait_trigger();
            item = add_sequence_item::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus (useful for debug / printing)
            item.a  = intf.a;
            item.b  = intf.b;
            item.ci = intf.ci;

            // Capture outputs from all 7 adder architectures
            item.c[0] = intf.c_rca;   item.co[0] = intf.co_rca;   // ripple_carry_add
            item.c[1] = intf.c_cla;   item.co[1] = intf.co_cla;   // carry_look_ahead_add
            item.c[2] = intf.c_bcla;  item.co[2] = intf.co_bcla;  // block_carry_look_ahead_add
            item.c[3] = intf.c_cska;  item.co[3] = intf.co_cska;  // carry_skip_add
            item.c[4] = intf.c_csa;   item.co[4] = intf.co_csa;   // carry_save_add
            item.c[5] = intf.c_csla;  item.co[5] = intf.co_csla;  // carry_select_add
            item.c[6] = intf.c_clag;  item.co[6] = intf.co_clag;  // carry_look_ahead_generator

            `uvm_info("add_monitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : add_monitor
`endif // __ADDMONITOR__SVH
