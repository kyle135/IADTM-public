`ifndef __MULTIPLYENVIRONMENT__SVH
    `define __MULTIPLYENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment that instantiates and wires the Multiply
//              agent and scoreboard.
//-----------------------------------------------------------------------------
class MultiplyEnvironment extends uvm_env;
    typedef MultiplyEnvironment this_type_t;
    `uvm_component_utils(MultiplyEnvironment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    MultiplyAgent      agt;
    MultiplyScoreBoard scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agt = MultiplyAgent::type_id::create("agt", this);
        scb = MultiplyScoreBoard::type_id::create("scb", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        agt.drv.in_ap.connect(scb.in_imp);
        agt.mtr.out_ap.connect(scb.out_imp);
    endfunction : connect_phase

endclass : MultiplyEnvironment
`endif // __MULTIPLYENVIRONMENT__SVH
