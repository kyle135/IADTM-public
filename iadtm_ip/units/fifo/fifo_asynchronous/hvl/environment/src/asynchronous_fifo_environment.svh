`ifndef __ASYNCHRONOUSFIFOENVIRONMENT__SVH
    `define __ASYNCHRONOUSFIFOENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment that instantiates and wires the write agent,
//              read agent, and scoreboard for the AsynchronousFIFO.
//-----------------------------------------------------------------------------
class asynchronous_fifo_environment extends uvm_env;
    typedef asynchronous_fifo_environment this_type_t;
    `uvm_component_utils(asynchronous_fifo_environment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    asynchronous_fifo_write_agent  wr_agt;
    asynchronous_fifo_read_agent   rd_agt;
    asynchronous_fifo_score_board  scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        wr_agt = asynchronous_fifo_write_agent::type_id::create("wr_agt", this);
        rd_agt = asynchronous_fifo_read_agent::type_id::create("rd_agt", this);
        scb    = asynchronous_fifo_score_board::type_id::create("scb", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        wr_agt.mtr.wr_ap.connect(scb.wr_imp);
        rd_agt.mtr.rd_ap.connect(scb.rd_imp);
    endfunction : connect_phase

endclass : asynchronous_fifo_environment
`endif // __ASYNCHRONOUSFIFOENVIRONMENT__SVH
