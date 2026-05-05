//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_agent
// Description:  UVM Agent — instantiates Sequencer, Driver, and Monitor.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_1_AGENT__SVH
    `define __COPROCESSOR_1_AGENT__SVH
class coprocessor_1_agent extends uvm_agent;
    typedef coprocessor_1_agent this_type_t;
    `uvm_component_utils(coprocessor_1_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    coprocessor_1_sequencer cp1_sqr;
    coprocessor_1_driver    cp1_drv;
    coprocessor_1_monitor   cp1_mon;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cp1_mon = coprocessor_1_monitor::type_id::create("cp1_mon", this);
        if (get_is_active() == UVM_ACTIVE) begin
            cp1_sqr = new("cp1_sqr", this);
            cp1_drv = coprocessor_1_driver::type_id::create("cp1_drv", this);
        end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            cp1_drv.seq_item_port.connect(cp1_sqr.seq_item_export);
        end
    endfunction : connect_phase

endclass : coprocessor_1_agent
`endif // __COPROCESSOR_1_AGENT__SVH
