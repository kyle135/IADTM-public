`ifndef __COMPAREDRIVER__SVH
    `define __COMPAREDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the Compare testbench. Receives sequence items,
//              drives a/b/signed_unsigned onto the interface, triggers the
//              capture event for the monitor, and publishes stimulus to the
//              scoreboard via in_ap.
//-----------------------------------------------------------------------------
class CompareDriver extends uvm_driver #(CompareSequenceItem);
    typedef CompareDriver this_type_t;
    `uvm_component_utils(CompareDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual CompareInterface                    intf;
    CompareConfig                               cfg;
    uvm_analysis_port #(CompareSequenceItem)    in_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        in_ap = new("in_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual CompareInterface)::get(this, "", "intf", intf))
            `uvm_fatal("CompareDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(CompareConfig)::get(this, "", "CompareConfig", cfg))
            `uvm_fatal("CompareDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        CompareSequenceItem item;
        intf.drive_inputs('d0, 'd0, 1'b0);

        forever begin
            seq_item_port.get_next_item(item);
            `uvm_info("CompareDriver", item.sprint(), UVM_HIGH)

            intf.drive_inputs(item.a, item.b, item.signed_unsigned);

            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive

endclass : CompareDriver
`endif // __COMPAREDRIVER__SVH
