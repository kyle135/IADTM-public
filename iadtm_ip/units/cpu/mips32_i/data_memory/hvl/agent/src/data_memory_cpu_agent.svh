`ifndef __DATAMEMORYCPUAGENT__SVH
    `define __DATAMEMORYCPUAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the CPU pipeline side of the data_memory.
//              Contains sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class data_memory_cpu_agent extends uvm_agent;
    typedef data_memory_cpu_agent this_type_t;
    `uvm_component_utils(data_memory_cpu_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_sequencer #(data_memory_cpu_sequence_item) sqr;
    data_memory_cpu_driver                        drv;
    data_memory_cpu_monitor                       mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = uvm_sequencer #(data_memory_cpu_sequence_item)::type_id::create("sqr", this);
        drv = data_memory_cpu_driver::type_id::create("drv", this);
        mtr = data_memory_cpu_monitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : data_memory_cpu_agent
`endif // __DATAMEMORYCPUAGENT__SVH
