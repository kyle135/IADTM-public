`ifndef __DATAMEMORYAHBAGENT__SVH
    `define __DATAMEMORYAHBAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the AHB-Lite slave side of the data_memory.
//              Contains the AHB slave driver (reactive) and AHB monitor.
//              No sequencer needed — the AHB driver is purely reactive,
//              responding to bus transactions initiated by the DUT.
//-----------------------------------------------------------------------------
class data_memory_ahb_agent extends uvm_agent;
    typedef data_memory_ahb_agent this_type_t;
    `uvm_component_utils(data_memory_ahb_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    data_memory_ahb_driver  drv;
    data_memory_ahb_monitor mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        drv = data_memory_ahb_driver::type_id::create("drv", this);
        mtr = data_memory_ahb_monitor::type_id::create("mtr", this);
    endfunction : build_phase

endclass : data_memory_ahb_agent
`endif // __DATAMEMORYAHBAGENT__SVH
