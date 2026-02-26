`ifndef __DATAMEMORYENVIRONMENT__SVH
    `define __DATAMEMORYENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment that instantiates and wires the CPU agent,
//              AHB agent, and scoreboard for the DataMemory DUT.
//-----------------------------------------------------------------------------
class DataMemoryEnvironment extends uvm_env;
    typedef DataMemoryEnvironment this_type_t;
    `uvm_component_utils(DataMemoryEnvironment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    DataMemoryCPUAgent   cpu_agt;
    DataMemoryAHBAgent   ahb_agt;
    DataMemoryScoreBoard scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_agt = DataMemoryCPUAgent::type_id::create("cpu_agt", this);
        ahb_agt = DataMemoryAHBAgent::type_id::create("ahb_agt", this);
        scb     = DataMemoryScoreBoard::type_id::create("scb", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        cpu_agt.mtr.cpu_ap.connect(scb.cpu_imp);
        ahb_agt.mtr.ahb_ap.connect(scb.ahb_imp);
    endfunction : connect_phase

endclass : DataMemoryEnvironment
`endif // __DATAMEMORYENVIRONMENT__SVH
