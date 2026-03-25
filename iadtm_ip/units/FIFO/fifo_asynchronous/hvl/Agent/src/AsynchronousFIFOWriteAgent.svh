`ifndef __ASYNCHRONOUSFIFOWRITEAGENT__SVH
    `define __ASYNCHRONOUSFIFOWRITEAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the write side. Encapsulates the write
//              sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class AsynchronousFIFOWriteAgent extends uvm_agent;
    typedef AsynchronousFIFOWriteAgent this_type_t;
    `uvm_component_utils(AsynchronousFIFOWriteAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    AsynchronousFIFOWriteSequencer sqr;
    AsynchronousFIFOWriteDriver   drv;
    AsynchronousFIFOWriteMonitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = AsynchronousFIFOWriteSequencer::type_id::create("sqr", this);
        drv = AsynchronousFIFOWriteDriver::type_id::create("drv", this);
        mtr = AsynchronousFIFOWriteMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : AsynchronousFIFOWriteAgent
`endif // __ASYNCHRONOUSFIFOWRITEAGENT__SVH
