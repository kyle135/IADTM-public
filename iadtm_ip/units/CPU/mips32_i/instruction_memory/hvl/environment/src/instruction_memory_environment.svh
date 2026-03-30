`ifndef __INSTRUCTION_MEMORYENVIRONMENT__SVH
    `define __INSTRUCTION_MEMORYENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment that instantiates and wires the CPU agent,
//              AHB agent, and scoreboard for the instruction_memory DUT.
//-----------------------------------------------------------------------------
class instruction_memory_environment extends uvm_env;
    typedef instruction_memory_environment this_type_t;
    `uvm_component_utils(instruction_memory_environment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    instruction_memory_cpu_agent   cpu_agt;
    instruction_memory_ahb_agent   ahb_agt;
    instruction_memory_score_board scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_agt = instruction_memory_cpu_agent::type_id::create("cpu_agt", this);
        ahb_agt = instruction_memory_ahb_agent::type_id::create("ahb_agt", this);
        scb     = instruction_memory_score_board::type_id::create("scb", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        cpu_agt.mtr.cpu_ap.connect(scb.cpu_imp);
        ahb_agt.mtr.ahb_ap.connect(scb.ahb_imp);
    endfunction : connect_phase

endclass : instruction_memory_environment
`endif // __INSTRUCTION_MEMORYENVIRONMENT__SVH
