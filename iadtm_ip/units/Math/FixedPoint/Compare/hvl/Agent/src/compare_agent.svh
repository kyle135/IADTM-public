`ifndef __COMPAREAGENT__SVH
    `define __COMPAREAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent that encapsulates the sequencer, driver, and
//              monitor for the compare verification environment.
//-----------------------------------------------------------------------------
class compare_agent extends uvm_agent;
    typedef compare_agent this_type_t;
    `uvm_component_utils(compare_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    compare_sequencer sqr;
    compare_driver    drv;
    compare_monitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = compare_sequencer::type_id::create("sqr", this);
        drv = compare_driver::type_id::create("drv", this);
        mtr = compare_monitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : compare_agent
`endif // __COMPAREAGENT__SVH
