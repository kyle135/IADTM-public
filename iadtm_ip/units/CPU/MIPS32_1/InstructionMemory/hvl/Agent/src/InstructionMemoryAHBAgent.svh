`ifndef __INSTRUCTIONMEMORYAHBAGENT__SVH
    `define __INSTRUCTIONMEMORYAHBAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the AHB-Lite side of the InstructionMemory.
//              Reactive agent — no sequencer. Contains the AHB slave driver
//              (which responds to fetch requests) and the AHB monitor.
//-----------------------------------------------------------------------------
class InstructionMemoryAHBAgent extends uvm_agent;
    typedef InstructionMemoryAHBAgent this_type_t;
    `uvm_component_utils(InstructionMemoryAHBAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    InstructionMemoryAHBDriver   drv;
    InstructionMemoryAHBMonitor  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        drv = InstructionMemoryAHBDriver::type_id::create("drv", this);
        mtr = InstructionMemoryAHBMonitor::type_id::create("mtr", this);
    endfunction : build_phase

endclass : InstructionMemoryAHBAgent
`endif // __INSTRUCTIONMEMORYAHBAGENT__SVH
