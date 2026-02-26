`ifndef __FIFOWRITEBUFFERWRITEAGENT__SVH
    `define __FIFOWRITEBUFFERWRITEAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the upstream write side. Encapsulates the write
//              sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class FIFOWriteBufferWriteAgent extends uvm_agent;
    typedef FIFOWriteBufferWriteAgent this_type_t;
    `uvm_component_utils(FIFOWriteBufferWriteAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFOWriteBufferWriteSequencer sqr;
    FIFOWriteBufferWriteDriver   drv;
    FIFOWriteBufferWriteMonitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = FIFOWriteBufferWriteSequencer::type_id::create("sqr", this);
        drv = FIFOWriteBufferWriteDriver::type_id::create("drv", this);
        mtr = FIFOWriteBufferWriteMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : FIFOWriteBufferWriteAgent
`endif // __FIFOWRITEBUFFERWRITEAGENT__SVH
