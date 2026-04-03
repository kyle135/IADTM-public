`ifndef __SYNCHRONOUSFIFOREADAGENT__SVH
    `define __SYNCHRONOUSFIFOREADAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the FIFO read side. Encapsulates the read
//              sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class synchronous_fifo_read_agent extends uvm_agent;
    typedef synchronous_fifo_read_agent this_type_t;
    `uvm_component_utils(synchronous_fifo_read_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    SynchronousFIFOReadSequencer sqr;
    synchronous_fifo_read_driver   drv;
    synchronous_fifo_read_monitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = SynchronousFIFOReadSequencer::type_id::create("sqr", this);
        drv = synchronous_fifo_read_driver::type_id::create("drv", this);
        mtr = synchronous_fifo_read_monitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : synchronous_fifo_read_agent
`endif // __SYNCHRONOUSFIFOREADAGENT__SVH
