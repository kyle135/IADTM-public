`ifndef __INSTRUCTIONMEMORYENVIRONMENT__SVH
    `define __INSTRUCTIONMEMORYENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment that instantiates and wires the CPU agent,
//              AHB agent, and scoreboard for the InstructionMemory DUT.
//-----------------------------------------------------------------------------
class InstructionMemoryEnvironment extends uvm_env;
    typedef InstructionMemoryEnvironment this_type_t;
    `uvm_component_utils(InstructionMemoryEnvironment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    InstructionMemoryCPUAgent   cpu_agt;
    InstructionMemoryAHBAgent   ahb_agt;
    InstructionMemoryScoreBoard scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_agt = InstructionMemoryCPUAgent::type_id::create("cpu_agt", this);
        ahb_agt = InstructionMemoryAHBAgent::type_id::create("ahb_agt", this);
        scb     = InstructionMemoryScoreBoard::type_id::create("scb", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        cpu_agt.mtr.cpu_ap.connect(scb.cpu_imp);
        ahb_agt.mtr.ahb_ap.connect(scb.ahb_imp);
    endfunction : connect_phase

endclass : InstructionMemoryEnvironment
`endif // __INSTRUCTIONMEMORYENVIRONMENT__SVH
