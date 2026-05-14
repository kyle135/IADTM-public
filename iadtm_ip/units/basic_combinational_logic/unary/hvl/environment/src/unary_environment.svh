//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Environment
//-----------------------------------------------------------------------------
`ifndef __UNARY_ENVIRONMENT_SVH__
    `define __UNARY_ENVIRONMENT_SVH__

class unary_environment extends uvm_env;
    typedef unary_environment this_type_t;
    `uvm_component_utils (unary_environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    unary_agent      agt;
    unary_scoreboard sbd;
    unary_config     cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new (string name = "unary_environment", uvm_component parent);
        super.new (name, parent);
    endfunction : new

    function void build_phase (uvm_phase phase);
        super.build_phase (phase);
        agt = unary_agent     ::type_id::create ("agt", this);
        sbd = unary_scoreboard::type_id::create ("sbd", this);
        if (!uvm_config_db#(unary_config)::get(this, "", "cfg", cfg))
            `uvm_fatal ("unary_environment", {"Configuration object must be set for ", get_full_name(), ".cfg"});
    endfunction : build_phase

    function void connect_phase (uvm_phase phase);
        super.connect_phase (phase);
        // Connect monitor output and driver input to the scoreboard.
        agt.mtr.out_ap.connect (sbd.analysis_out);
        agt.drv.in_ap.connect  (sbd.analysis_in );
    endfunction : connect_phase

endclass : unary_environment

`endif // __UNARY_ENVIRONMENT_SVH__

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Instantiates the agent
//                                   and scoreboard and hooks analysis ports.
//-----------------------------------------------------------------------------
