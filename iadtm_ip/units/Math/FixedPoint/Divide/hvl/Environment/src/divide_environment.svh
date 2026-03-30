`ifndef __DIVIDEENVIRONMENT__SVH
    `define __DIVIDEENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment that instantiates and wires the divide
//              agent and scoreboard.
//              - Driver.in_ap   -> Scoreboard.in_imp   (stimulus)
//              - Monitor.out_ap -> Scoreboard.out_imp  (DUT results)
//-----------------------------------------------------------------------------
class divide_environment extends uvm_env;
    typedef divide_environment this_type_t;
    `uvm_component_utils(divide_environment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    divide_agent      agt;
    divide_score_board scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agt = divide_agent::type_id::create("agt", this);
        scb = divide_score_board::type_id::create("scb", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        agt.drv.in_ap.connect(scb.in_imp);
        agt.mtr.out_ap.connect(scb.out_imp);
    endfunction : connect_phase

endclass : divide_environment
`endif // __DIVIDEENVIRONMENT__SVH
