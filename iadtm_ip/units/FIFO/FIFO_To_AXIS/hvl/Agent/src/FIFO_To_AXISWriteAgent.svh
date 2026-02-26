`ifndef __FIFO_TO_AXISWRITEAGENT__SVH
    `define __FIFO_TO_AXISWRITEAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the FIFO write side. Encapsulates the write
//              sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class FIFO_To_AXISWriteAgent extends uvm_agent;
    typedef FIFO_To_AXISWriteAgent this_type_t;
    `uvm_component_utils(FIFO_To_AXISWriteAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFO_To_AXISWriteSequencer sqr;
    FIFO_To_AXISWriteDriver   drv;
    FIFO_To_AXISWriteMonitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = FIFO_To_AXISWriteSequencer::type_id::create("sqr", this);
        drv = FIFO_To_AXISWriteDriver::type_id::create("drv", this);
        mtr = FIFO_To_AXISWriteMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : FIFO_To_AXISWriteAgent
`endif // __FIFO_TO_AXISWRITEAGENT__SVH
