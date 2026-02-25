`ifndef __FIXEDPOINTCOUNTLEADINGDRIVER__SVH
    `define __FIXEDPOINTCOUNTLEADINGDRIVER__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeadingDriver                                  ║
// ║ Description : UVM driver for the FixedPointCountLeading testbench.          ║
// ║               Receives FixedPointCountLeadingSequenceItems from the         ║
// ║               sequencer, drives a onto the shared interface (which feeds    ║
// ║               both CLZ and CLO wrapper instances), triggers the capture     ║
// ║               event for the monitor, and publishes the stimulus item to     ║
// ║               the scoreboard via in_ap.                                     ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointCountLeadingDriver extends uvm_driver #(FixedPointCountLeadingSequenceItem);
    typedef FixedPointCountLeadingDriver this_type_t;
    `uvm_component_utils(FixedPointCountLeadingDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FixedPointCountLeadingInterface                 intf;
    FixedPointCountLeadingConfig                            cfg;
    uvm_analysis_port #(FixedPointCountLeadingSequenceItem) in_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        in_ap = new("in_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual FixedPointCountLeadingInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FixedPointCountLeadingDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(FixedPointCountLeadingConfig)::get(this, "", "FixedPointCountLeadingConfig", cfg))
            `uvm_fatal("FixedPointCountLeadingDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        FixedPointCountLeadingSequenceItem item;
        // Initialise interface to known state
        intf.drive_inputs('d0);

        forever begin
            seq_item_port.get_next_item(item);

            `uvm_info("FixedPointCountLeadingDriver", item.sprint(), UVM_HIGH)

            // Drive stimulus
            intf.drive_inputs(item.a);

            // Notify monitor that new stimulus is available
            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive

endclass : FixedPointCountLeadingDriver
`endif // __FIXEDPOINTCOUNTLEADINGDRIVER__SVH
