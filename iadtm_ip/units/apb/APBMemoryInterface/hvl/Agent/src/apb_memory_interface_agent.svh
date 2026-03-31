//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_agent
// Description:  UVM Agent — instantiates Sequencer, Driver, and Monitor.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_AGENT__SVH
    `define __APBMEMORYINTERFACE_AGENT__SVH
class apb_memory_interface_agent extends uvm_agent;
    typedef apb_memory_interface_agent this_type_t;
    `uvm_component_utils(apb_memory_interface_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    apb_memory_interface_sequencer apb_sqr;
    apb_memory_interface_driver    apb_drv;
    apb_memory_interface_monitor   apb_mon;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_memory_interface_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Monitor is always created (active or passive).
        apb_mon = apb_memory_interface_monitor::type_id::create("apb_mon", this);
        // Driver and sequencer only created when agent is ACTIVE.
        if (get_is_active() == UVM_ACTIVE) begin
            apb_sqr = new("apb_sqr", this);
            apb_drv = apb_memory_interface_driver::type_id::create("apb_drv", this);
        end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            apb_drv.seq_item_port.connect(apb_sqr.seq_item_export);
        end
    endfunction : connect_phase

endclass : apb_memory_interface_agent
`endif // __APBMEMORYINTERFACE_AGENT__SVH
