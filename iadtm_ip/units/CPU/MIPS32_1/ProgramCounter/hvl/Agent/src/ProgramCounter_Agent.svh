//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_Agent
// Description:  UVM Agent — instantiates Sequencer, Driver, and Monitor.
//-----------------------------------------------------------------------------
`ifndef __PROGRAMCOUNTER_AGENT__SVH
    `define __PROGRAMCOUNTER_AGENT__SVH
class ProgramCounter_Agent extends uvm_agent;
    typedef ProgramCounter_Agent this_type_t;
    `uvm_component_utils(ProgramCounter_Agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    ProgramCounter_Sequencer pc_sqr;
    ProgramCounter_Driver    pc_drv;
    ProgramCounter_Monitor   pc_mon;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ProgramCounter_Agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Monitor is always created (active or passive).
        pc_mon = ProgramCounter_Monitor::type_id::create("pc_mon", this);
        // Driver and sequencer only created when agent is ACTIVE.
        if (get_is_active() == UVM_ACTIVE) begin
            pc_sqr = new("pc_sqr", this);
            pc_drv = ProgramCounter_Driver::type_id::create("pc_drv", this);
        end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            pc_drv.seq_item_port.connect(pc_sqr.seq_item_export);
        end
    endfunction : connect_phase

endclass : ProgramCounter_Agent
`endif // __PROGRAMCOUNTER_AGENT__SVH
