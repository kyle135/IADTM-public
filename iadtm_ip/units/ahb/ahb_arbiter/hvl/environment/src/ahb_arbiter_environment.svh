//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Class Name:   ahb_arbiter_environment
// Description:  UVM environment wiring agent and scoreboard.
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_ENVIRONMENT__SVH
`define __AHB_ARBITER_ENVIRONMENT__SVH

class ahb_arbiter_environment extends uvm_env;
    `uvm_component_utils(ahb_arbiter_environment)

    ahb_arbiter_agent       agent;
    ahb_arbiter_score_board score_board;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agent       = ahb_arbiter_agent      ::type_id::create("agent", this);
        score_board = ahb_arbiter_score_board::type_id::create("score_board", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        agent.driver.drv_ap.connect(score_board.exp_in_fifo.analysis_export);
        agent.driver.act_ap.connect(score_board.act_fifo.analysis_export);
    endfunction : connect_phase

endclass : ahb_arbiter_environment

`endif // __AHB_ARBITER_ENVIRONMENT__SVH
