`ifndef __INSTRUCTION_MEMORYCPUAGENT__SVH
    `define __INSTRUCTION_MEMORYCPUAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the CPU pipeline side of the instruction_memory.
//              Contains sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class instruction_memory_cpu_agent extends uvm_agent;
    typedef instruction_memory_cpu_agent this_type_t;
    `uvm_component_utils(instruction_memory_cpu_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_sequencer #(instruction_memory_cpu_sequence_item) sqr;
    instruction_memory_cpu_driver                        drv;
    instruction_memory_cpu_monitor                       mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = uvm_sequencer #(instruction_memory_cpu_sequence_item)::type_id::create("sqr", this);
        drv = instruction_memory_cpu_driver::type_id::create("drv", this);
        mtr = instruction_memory_cpu_monitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : instruction_memory_cpu_agent
`endif // __INSTRUCTION_MEMORYCPUAGENT__SVH
