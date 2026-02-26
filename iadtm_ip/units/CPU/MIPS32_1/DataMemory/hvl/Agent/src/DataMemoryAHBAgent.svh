`ifndef __DATAMEMORYAHBAGENT__SVH
    `define __DATAMEMORYAHBAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM agent for the AHB-Lite slave side of the DataMemory.
//              Contains the AHB slave driver (reactive) and AHB monitor.
//              No sequencer needed — the AHB driver is purely reactive,
//              responding to bus transactions initiated by the DUT.
//-----------------------------------------------------------------------------
class DataMemoryAHBAgent extends uvm_agent;
    typedef DataMemoryAHBAgent this_type_t;
    `uvm_component_utils(DataMemoryAHBAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    DataMemoryAHBDriver  drv;
    DataMemoryAHBMonitor mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        drv = DataMemoryAHBDriver::type_id::create("drv", this);
        mtr = DataMemoryAHBMonitor::type_id::create("mtr", this);
    endfunction : build_phase

endclass : DataMemoryAHBAgent
`endif // __DATAMEMORYAHBAGENT__SVH
