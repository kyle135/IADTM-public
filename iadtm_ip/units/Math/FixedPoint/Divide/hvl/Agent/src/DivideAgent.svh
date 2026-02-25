`ifndef __DIVIDEAGENT__SVH
    `define __DIVIDEAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent that encapsulates the sequencer, driver, and
//              monitor for the Divide verification environment.
//-----------------------------------------------------------------------------
class DivideAgent extends uvm_agent;
    typedef DivideAgent this_type_t;
    `uvm_component_utils(DivideAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    DivideSequencer sqr;
    DivideDriver    drv;
    DivideMonitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = DivideSequencer::type_id::create("sqr", this);
        drv = DivideDriver::type_id::create("drv", this);
        mtr = DivideMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : DivideAgent
`endif // __DIVIDEAGENT__SVH
