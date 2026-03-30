`ifndef __MULTIPLYAGENT__SVH
    `define __MULTIPLYAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent that encapsulates the sequencer, driver, and
//              monitor for the multiply verification environment.
//-----------------------------------------------------------------------------
class multiply_agent extends uvm_agent;
    typedef multiply_agent this_type_t;
    `uvm_component_utils(multiply_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    multiply_sequencer sqr;
    multiply_driver    drv;
    multiply_monitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = multiply_sequencer::type_id::create("sqr", this);
        drv = multiply_driver::type_id::create("drv", this);
        mtr = multiply_monitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : multiply_agent
`endif // __MULTIPLYAGENT__SVH
