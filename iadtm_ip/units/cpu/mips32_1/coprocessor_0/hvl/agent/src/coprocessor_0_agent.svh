//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_agent.svh
// Description:  UVM Agent for coprocessor_0 verification.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_AGENT__SVH
    `define __COPROCESSOR_0_AGENT__SVH
class coprocessor_0_agent extends uvm_agent;
    `uvm_component_utils(coprocessor_0_agent)
    coprocessor_0_sequencer cp0_sqr;
    coprocessor_0_driver    cp0_drv;
    coprocessor_0_monitor   cp0_mon;

    function new(string name = "coprocessor_0_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cp0_mon = coprocessor_0_monitor::type_id::create("cp0_mon", this);
        if (get_is_active() == UVM_ACTIVE) begin
            cp0_sqr = new("cp0_sqr", this);
            cp0_drv = coprocessor_0_driver::type_id::create("cp0_drv", this);
        end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            cp0_drv.seq_item_port.connect(cp0_sqr.seq_item_export);
        end
    endfunction : connect_phase

endclass : coprocessor_0_agent
`endif // __COPROCESSOR_0_AGENT__SVH
