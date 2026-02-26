`ifndef __DATAMEMORYCPUAGENT__SVH
    `define __DATAMEMORYCPUAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the CPU pipeline side of the DataMemory.
//              Contains sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class DataMemoryCPUAgent extends uvm_agent;
    typedef DataMemoryCPUAgent this_type_t;
    `uvm_component_utils(DataMemoryCPUAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_sequencer #(DataMemoryCPUSequenceItem) sqr;
    DataMemoryCPUDriver                        drv;
    DataMemoryCPUMonitor                       mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = uvm_sequencer #(DataMemoryCPUSequenceItem)::type_id::create("sqr", this);
        drv = DataMemoryCPUDriver::type_id::create("drv", this);
        mtr = DataMemoryCPUMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : DataMemoryCPUAgent
`endif // __DATAMEMORYCPUAGENT__SVH
