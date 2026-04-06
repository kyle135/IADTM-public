//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_agent
// Description:  UVM Agent — instantiates Sequencer, Driver, and Monitor.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_AGENT__SVH
    `define __REGISTERS_AGENT__SVH
class registers_agent extends uvm_agent;
    typedef registers_agent this_type_t;
    `uvm_component_utils(registers_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    registers_sequencer reg_sqr;
    registers_driver    reg_drv;
    registers_monitor   reg_mon;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "registers_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Monitor is always created (active or passive).
        reg_mon = registers_monitor::type_id::create("reg_mon", this);
        // Driver and sequencer only created when agent is ACTIVE.
        if (get_is_active() == UVM_ACTIVE) begin
            reg_sqr = new("reg_sqr", this);
            reg_drv = registers_driver::type_id::create("reg_drv", this);
        end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            reg_drv.seq_item_port.connect(reg_sqr.seq_item_export);
        end
    endfunction : connect_phase

endclass : registers_agent
`endif // __REGISTERS_AGENT__SVH
