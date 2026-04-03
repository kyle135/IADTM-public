`ifndef __INSTRUCTION_MEMORYAHBAGENT__SVH
    `define __INSTRUCTION_MEMORYAHBAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the AHB-Lite side of the instruction_memory.
//              Reactive agent — no sequencer. Contains the AHB slave driver
//              (which responds to fetch requests) and the AHB monitor.
//-----------------------------------------------------------------------------
class instruction_memory_ahb_agent extends uvm_agent;
    typedef instruction_memory_ahb_agent this_type_t;
    `uvm_component_utils(instruction_memory_ahb_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    instruction_memory_ahb_driver   drv;
    instruction_memory_ahb_monitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        drv = instruction_memory_ahb_driver::type_id::create("drv", this);
        mtr = instruction_memory_ahb_monitor::type_id::create("mtr", this);
    endfunction : build_phase

endclass : instruction_memory_ahb_agent
`endif // __INSTRUCTION_MEMORYAHBAGENT__SVH
