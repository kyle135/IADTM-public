//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Class Name:   ahb_arbiter_agent
// Description:  Active UVM agent for ahb_arbiter.
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_AGENT__SVH
`define __AHB_ARBITER_AGENT__SVH

class ahb_arbiter_agent extends uvm_agent;
    `uvm_component_utils(ahb_arbiter_agent)

    ahb_arbiter_sequencer sequencer;
    ahb_arbiter_driver    driver;
    ahb_arbiter_monitor   monitor;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sequencer = ahb_arbiter_sequencer::type_id::create("sequencer", this);
        driver    = ahb_arbiter_driver   ::type_id::create("driver", this);
        monitor   = ahb_arbiter_monitor  ::type_id::create("monitor", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        driver.seq_item_port.connect(sequencer.seq_item_export);
    endfunction : connect_phase

endclass : ahb_arbiter_agent

`endif // __AHB_ARBITER_AGENT__SVH
