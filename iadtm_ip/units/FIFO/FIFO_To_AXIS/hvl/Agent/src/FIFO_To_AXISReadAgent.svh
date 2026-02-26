`ifndef __FIFO_TO_AXISREADAGENT__SVH
    `define __FIFO_TO_AXISREADAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the AXI-Stream read side. Encapsulates the read
//              sequencer, driver (tready control), and monitor.
//-----------------------------------------------------------------------------
class FIFO_To_AXISReadAgent extends uvm_agent;
    typedef FIFO_To_AXISReadAgent this_type_t;
    `uvm_component_utils(FIFO_To_AXISReadAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFO_To_AXISReadSequencer sqr;
    FIFO_To_AXISReadDriver   drv;
    FIFO_To_AXISReadMonitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = FIFO_To_AXISReadSequencer::type_id::create("sqr", this);
        drv = FIFO_To_AXISReadDriver::type_id::create("drv", this);
        mtr = FIFO_To_AXISReadMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : FIFO_To_AXISReadAgent
`endif // __FIFO_TO_AXISREADAGENT__SVH
