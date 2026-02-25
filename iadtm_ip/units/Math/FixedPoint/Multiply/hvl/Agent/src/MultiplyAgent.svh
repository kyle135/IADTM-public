`ifndef __MULTIPLYAGENT__SVH
    `define __MULTIPLYAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent that encapsulates the sequencer, driver, and
//              monitor for the Multiply verification environment.
//-----------------------------------------------------------------------------
class MultiplyAgent extends uvm_agent;
    typedef MultiplyAgent this_type_t;
    `uvm_component_utils(MultiplyAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    MultiplySequencer sqr;
    MultiplyDriver    drv;
    MultiplyMonitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = MultiplySequencer::type_id::create("sqr", this);
        drv = MultiplyDriver::type_id::create("drv", this);
        mtr = MultiplyMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : MultiplyAgent
`endif // __MULTIPLYAGENT__SVH
