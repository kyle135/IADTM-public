//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Agent
//-----------------------------------------------------------------------------
`ifndef __UNARY_AGENT_SVH__
   `define __UNARY_AGENT_SVH__

class unary_agent extends uvm_agent;
    typedef unary_agent this_type_t;
    `uvm_component_utils(unary_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    unary_sequencer sqr;
    unary_driver    drv;
    unary_monitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "unary_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase (uvm_phase phase);
        super.build_phase (phase);
        sqr = unary_sequencer::type_id::create("sqr", this);
        drv = unary_driver   ::type_id::create("drv", this);
        mtr = unary_monitor  ::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : unary_agent

`endif // __UNARY_AGENT_SVH__

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Wires sequencer/driver/
//                                   monitor for the unary verification env.
//-----------------------------------------------------------------------------
