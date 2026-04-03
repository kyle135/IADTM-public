`ifndef __FIXEDPOINTADDSUBTRACTMONITOR__SVH
    `define __FIXEDPOINTADDSUBTRACTMONITOR__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_add_subtract_monitor                                  ║
// ║ Description : UVM monitor for the fixed_point_add_subtract testbench. Waits    ║
// ║               for the capture event from the driver, allows 1 time-unit for ║
// ║               combinational propagation, then samples outputs from the DUT  ║
// ║               via the shared interface and publishes a sequence item (with  ║
// ║               results filled in) to the scoreboard.                         ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class fixed_point_add_subtract_monitor extends uvm_monitor;
    typedef fixed_point_add_subtract_monitor this_type_t;
    `uvm_component_utils(fixed_point_add_subtract_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fixed_point_add_subtract_interface                          intf;
    fixed_point_add_subtract_config                                     cfg;
    uvm_analysis_port #(fixed_point_add_subtract_sequence_item)          out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fixed_point_add_subtract_monitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fixed_point_add_subtract_config)::get(this, "", "fixed_point_add_subtract_config", cfg))
            `uvm_fatal("fixed_point_add_subtract_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual fixed_point_add_subtract_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fixed_point_add_subtract_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        fixed_point_add_subtract_sequence_item item;

        forever begin
            cfg.capture.wait_trigger();
            item = fixed_point_add_subtract_sequence_item::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus
            item.subtract        = intf.subtract;
            item.a               = intf.a;
            item.b               = intf.b;
            item.ci              = intf.ci;
            item.signed_unsigned = intf.signed_unsigned;

            // Capture DUT outputs
            item.c  = intf.c;
            item.co = intf.co;

            `uvm_info("fixed_point_add_subtract_monitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : fixed_point_add_subtract_monitor
`endif // __FIXEDPOINTADDSUBTRACTMONITOR__SVH
