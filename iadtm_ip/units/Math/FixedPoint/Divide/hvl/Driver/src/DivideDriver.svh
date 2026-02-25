`ifndef __DIVIDEDRIVER__SVH
    `define __DIVIDEDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the Divide testbench. Receives sequence items,
//              drives a/b/signed_unsigned onto the interface, triggers the
//              capture event for the monitor, and publishes stimulus to the
//              scoreboard via in_ap.
//-----------------------------------------------------------------------------
class DivideDriver extends uvm_driver #(DivideSequenceItem);
    typedef DivideDriver this_type_t;
    `uvm_component_utils(DivideDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual DivideInterface                    intf;
    DivideConfig                               cfg;
    uvm_analysis_port #(DivideSequenceItem)    in_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        in_ap = new("in_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual DivideInterface)::get(this, "", "intf", intf))
            `uvm_fatal("DivideDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(DivideConfig)::get(this, "", "DivideConfig", cfg))
            `uvm_fatal("DivideDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        DivideSequenceItem item;
        intf.drive_inputs('d0, 'd0, 1'b0);

        forever begin
            seq_item_port.get_next_item(item);
            `uvm_info("DivideDriver", item.sprint(), UVM_HIGH)

            intf.drive_inputs(item.a, item.b, item.signed_unsigned);

            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive

endclass : DivideDriver
`endif // __DIVIDEDRIVER__SVH
