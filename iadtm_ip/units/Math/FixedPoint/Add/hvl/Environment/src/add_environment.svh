`ifndef __ADDENVIRONMENT__SVH
    `define __ADDENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment that wires the agent (driver, monitor,
//              sequencer) to the scoreboard.
//              • Driver.in_ap   → Scoreboard.AnalysisIn   (stimulus)
//              • Monitor.out_ap → Scoreboard.AnalysisOut  (DUT results)
//-----------------------------------------------------------------------------
class add_environment extends uvm_env;
    typedef add_environment this_type_t;
    `uvm_component_utils(add_environment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    add_agent      agt;
    AddScoreboard sbd;
    add_config     cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "add_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agt = add_agent::type_id::create("agt", this);
        sbd = AddScoreboard::type_id::create("sbd", this);
        if (!uvm_config_db#(add_config)::get(this, "", "cfg", cfg))
            `uvm_fatal("add_environment", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        // Connect monitor → scoreboard (DUT results)
        agt.mtr.out_ap.connect(sbd.AnalysisOut);
        // Connect driver  → scoreboard (stimulus)
        agt.drv.in_ap.connect(sbd.AnalysisIn);
    endfunction : connect_phase

endclass : add_environment
`endif // __ADDENVIRONMENT__SVH
