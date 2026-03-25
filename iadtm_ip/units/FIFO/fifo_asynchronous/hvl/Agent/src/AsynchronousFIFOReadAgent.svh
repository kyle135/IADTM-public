`ifndef __ASYNCHRONOUSFIFOREADAGENT__SVH
    `define __ASYNCHRONOUSFIFOREADAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the read side. Encapsulates the read
//              sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class AsynchronousFIFOReadAgent extends uvm_agent;
    typedef AsynchronousFIFOReadAgent this_type_t;
    `uvm_component_utils(AsynchronousFIFOReadAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    AsynchronousFIFOReadSequencer sqr;
    AsynchronousFIFOReadDriver   drv;
    AsynchronousFIFOReadMonitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = AsynchronousFIFOReadSequencer::type_id::create("sqr", this);
        drv = AsynchronousFIFOReadDriver::type_id::create("drv", this);
        mtr = AsynchronousFIFOReadMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : AsynchronousFIFOReadAgent
`endif // __ASYNCHRONOUSFIFOREADAGENT__SVH
