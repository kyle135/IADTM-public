`ifndef __FIFO_READ_BUFFERREADAGENT__SVH
    `define __FIFO_READ_BUFFERREADAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the downstream buffered read side. Encapsulates
//              the read sequencer, driver (rena control), and monitor.
//-----------------------------------------------------------------------------
class FIFO_Read_BufferReadAgent extends uvm_agent;
    typedef FIFO_Read_BufferReadAgent this_type_t;
    `uvm_component_utils(FIFO_Read_BufferReadAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFO_Read_BufferReadSequencer sqr;
    FIFO_Read_BufferReadDriver   drv;
    FIFO_Read_BufferReadMonitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = FIFO_Read_BufferReadSequencer::type_id::create("sqr", this);
        drv = FIFO_Read_BufferReadDriver::type_id::create("drv", this);
        mtr = FIFO_Read_BufferReadMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : FIFO_Read_BufferReadAgent
`endif // __FIFO_READ_BUFFERREADAGENT__SVH
