`ifndef __INSTRUCTIONMEMORYCPUAGENT__SVH
    `define __INSTRUCTIONMEMORYCPUAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the CPU pipeline side of the InstructionMemory.
//              Contains sequencer, driver, and monitor.
//-----------------------------------------------------------------------------
class InstructionMemoryCPUAgent extends uvm_agent;
    typedef InstructionMemoryCPUAgent this_type_t;
    `uvm_component_utils(InstructionMemoryCPUAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_sequencer #(InstructionMemoryCPUSequenceItem) sqr;
    InstructionMemoryCPUDriver                        drv;
    InstructionMemoryCPUMonitor                       mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = uvm_sequencer #(InstructionMemoryCPUSequenceItem)::type_id::create("sqr", this);
        drv = InstructionMemoryCPUDriver::type_id::create("drv", this);
        mtr = InstructionMemoryCPUMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : InstructionMemoryCPUAgent
`endif // __INSTRUCTIONMEMORYCPUAGENT__SVH
