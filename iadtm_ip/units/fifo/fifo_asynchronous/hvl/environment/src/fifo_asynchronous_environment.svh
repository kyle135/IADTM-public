`ifndef __FIFO_ASYNCHRONOUS_ENVIRONMENT__SVH
    `define __FIFO_ASYNCHRONOUS_ENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment that instantiates and wires the write agent,
//              read agent, and scoreboard for the AsynchronousFIFO.
//-----------------------------------------------------------------------------
class fifo_asynchronous_environment extends uvm_env;
    typedef fifo_asynchronous_environment this_type_t;
    `uvm_component_utils(fifo_asynchronous_environment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    fifo_asynchronous_write_agent  wr_agt;
    fifo_asynchronous_read_agent   rd_agt;
    fifo_asynchronous_score_board  scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        wr_agt = fifo_asynchronous_write_agent::type_id::create("wr_agt", this);
        rd_agt = fifo_asynchronous_read_agent::type_id::create("rd_agt", this);
        scb    = fifo_asynchronous_score_board::type_id::create("scb", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        wr_agt.mtr.wr_ap.connect(scb.wr_imp);
        rd_agt.mtr.rd_ap.connect(scb.rd_imp);
    endfunction : connect_phase

endclass : fifo_asynchronous_environment
`endif // __FIFO_ASYNCHRONOUS_ENVIRONMENT__SVH
