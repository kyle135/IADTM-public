//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_agent
// Description:  UVM Agent — instantiates Sequencer, Driver, and Monitor.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_AGENT__SVH
    `define __PROGRAM_COUNTER_AGENT__SVH
class program_counter_agent extends uvm_agent;
    typedef program_counter_agent this_type_t;
    `uvm_component_utils(program_counter_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    program_counter_sequencer pc_sqr;
    program_counter_driver    pc_drv;
    program_counter_monitor   pc_mon;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "program_counter_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Monitor is always created (active or passive).
        pc_mon = program_counter_monitor::type_id::create("pc_mon", this);
        // Driver and sequencer only created when agent is ACTIVE.
        if (get_is_active() == UVM_ACTIVE) begin
            pc_sqr = new("pc_sqr", this);
            pc_drv = program_counter_driver::type_id::create("pc_drv", this);
        end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            pc_drv.seq_item_port.connect(pc_sqr.seq_item_export);
        end
    endfunction : connect_phase

endclass : program_counter_agent
`endif // __PROGRAM_COUNTER_AGENT__SVH
