`ifndef __FIXEDPOINTCOUNTLEADINGMONITOR__SVH
    `define __FIXEDPOINTCOUNTLEADINGMONITOR__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_count_leading_monitor                                 ║
// ║ Description : UVM monitor for the FixedPointCountLeading testbench. Waits   ║
// ║               for the capture event from the driver, allows 1 time-unit     ║
// ║               for combinational propagation, then samples outputs from      ║
// ║               both DUT wrapper instances via the shared interface and       ║
// ║               publishes a fixed_point_count_leading_sequence_item to the         ║
// ║               scoreboard.                                                   ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class fixed_point_count_leading_monitor extends uvm_monitor;
    typedef fixed_point_count_leading_monitor this_type_t;
    `uvm_component_utils(fixed_point_count_leading_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fixed_point_count_leading_interface                 intf;
    fixed_point_count_leading_config                            cfg;
    uvm_analysis_port #(fixed_point_count_leading_sequence_item) out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fixed_point_count_leading_monitor", uvm_component parent);
        super.new(name, parent);
        out_ap = new("out_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fixed_point_count_leading_config)::get(this, "", "fixed_point_count_leading_config", cfg))
            `uvm_fatal("fixed_point_count_leading_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual fixed_point_count_leading_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fixed_point_count_leading_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        fixed_point_count_leading_sequence_item item;

        forever begin
            cfg.capture.wait_trigger();
            item = fixed_point_count_leading_sequence_item::type_id::create("item");

            // Wait 1 time-unit for combinational logic to settle
            #1;

            // Echo stimulus (useful for debug / printing)
            item.a = intf.a;

            // Capture outputs from both wrapper modules
            item.c_clz = intf.c_clz;   // fixed_point_count_leading_zeros
            item.c_clo = intf.c_clo;   // fixed_point_count_leading_ones

            `uvm_info("fixed_point_count_leading_monitor", item.sprint(), UVM_HIGH)
            out_ap.write(item);
        end
    endtask : monitor

endclass : fixed_point_count_leading_monitor
`endif // __FIXEDPOINTCOUNTLEADINGMONITOR__SVH
