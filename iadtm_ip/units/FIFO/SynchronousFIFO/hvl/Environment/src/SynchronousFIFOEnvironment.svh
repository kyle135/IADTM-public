`ifndef __SYNCHRONOUSFIFOENVIRONMENT__SVH
    `define __SYNCHRONOUSFIFOENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment that instantiates and wires the write agent,
//              read agent, and scoreboard for the SynchronousFIFO DUT.
//-----------------------------------------------------------------------------
class SynchronousFIFOEnvironment extends uvm_env;
    typedef SynchronousFIFOEnvironment this_type_t;
    `uvm_component_utils(SynchronousFIFOEnvironment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    SynchronousFIFOWriteAgent  wr_agt;
    SynchronousFIFOReadAgent   rd_agt;
    SynchronousFIFOScoreBoard  scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        wr_agt = SynchronousFIFOWriteAgent::type_id::create("wr_agt", this);
        rd_agt = SynchronousFIFOReadAgent::type_id::create("rd_agt", this);
        scb    = SynchronousFIFOScoreBoard::type_id::create("scb", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        wr_agt.mtr.wr_ap.connect(scb.wr_imp);
        rd_agt.mtr.rd_ap.connect(scb.rd_imp);
    endfunction : connect_phase

endclass : SynchronousFIFOEnvironment
`endif // __SYNCHRONOUSFIFOENVIRONMENT__SVH
