`ifndef __SYNCHRONOUSFIFOWRITEAGENT__SVH
    `define __SYNCHRONOUSFIFOWRITEAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the FIFO write side. Encapsulates the write
//              sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class SynchronousFIFOWriteAgent extends uvm_agent;
    typedef SynchronousFIFOWriteAgent this_type_t;
    `uvm_component_utils(SynchronousFIFOWriteAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    SynchronousFIFOWriteSequencer sqr;
    SynchronousFIFOWriteDriver   drv;
    SynchronousFIFOWriteMonitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = SynchronousFIFOWriteSequencer::type_id::create("sqr", this);
        drv = SynchronousFIFOWriteDriver::type_id::create("drv", this);
        mtr = SynchronousFIFOWriteMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : SynchronousFIFOWriteAgent
`endif // __SYNCHRONOUSFIFOWRITEAGENT__SVH
