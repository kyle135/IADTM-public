//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  APBMemoryInterface_Agent
// Description:  UVM Agent — instantiates Sequencer, Driver, and Monitor.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_AGENT__SVH
    `define __APBMEMORYINTERFACE_AGENT__SVH
class APBMemoryInterface_Agent extends uvm_agent;
    typedef APBMemoryInterface_Agent this_type_t;
    `uvm_component_utils(APBMemoryInterface_Agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    APBMemoryInterface_Sequencer apb_sqr;
    APBMemoryInterface_Driver    apb_drv;
    APBMemoryInterface_Monitor   apb_mon;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "APBMemoryInterface_Agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Monitor is always created (active or passive).
        apb_mon = APBMemoryInterface_Monitor::type_id::create("apb_mon", this);
        // Driver and sequencer only created when agent is ACTIVE.
        if (get_is_active() == UVM_ACTIVE) begin
            apb_sqr = new("apb_sqr", this);
            apb_drv = APBMemoryInterface_Driver::type_id::create("apb_drv", this);
        end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            apb_drv.seq_item_port.connect(apb_sqr.seq_item_export);
        end
    endfunction : connect_phase

endclass : APBMemoryInterface_Agent
`endif // __APBMEMORYINTERFACE_AGENT__SVH
