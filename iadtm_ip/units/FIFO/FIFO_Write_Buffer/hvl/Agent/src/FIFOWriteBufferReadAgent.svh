`ifndef __FIFOWRITEBUFFERREADAGENT__SVH
    `define __FIFOWRITEBUFFERREADAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the downstream output side. Encapsulates the
//              read sequencer, driver (backpressure), and monitor.
//-----------------------------------------------------------------------------
class FIFOWriteBufferReadAgent extends uvm_agent;
    typedef FIFOWriteBufferReadAgent this_type_t;
    `uvm_component_utils(FIFOWriteBufferReadAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFOWriteBufferReadSequencer sqr;
    FIFOWriteBufferReadDriver   drv;
    FIFOWriteBufferReadMonitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = FIFOWriteBufferReadSequencer::type_id::create("sqr", this);
        drv = FIFOWriteBufferReadDriver::type_id::create("drv", this);
        mtr = FIFOWriteBufferReadMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : FIFOWriteBufferReadAgent
`endif // __FIFOWRITEBUFFERREADAGENT__SVH
