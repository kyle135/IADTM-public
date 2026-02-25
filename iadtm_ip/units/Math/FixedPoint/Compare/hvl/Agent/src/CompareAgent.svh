`ifndef __COMPAREAGENT__SVH
    `define __COMPAREAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent that encapsulates the sequencer, driver, and
//              monitor for the Compare verification environment.
//-----------------------------------------------------------------------------
class CompareAgent extends uvm_agent;
    typedef CompareAgent this_type_t;
    `uvm_component_utils(CompareAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    CompareSequencer sqr;
    CompareDriver    drv;
    CompareMonitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = CompareSequencer::type_id::create("sqr", this);
        drv = CompareDriver::type_id::create("drv", this);
        mtr = CompareMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : CompareAgent
`endif // __COMPAREAGENT__SVH
