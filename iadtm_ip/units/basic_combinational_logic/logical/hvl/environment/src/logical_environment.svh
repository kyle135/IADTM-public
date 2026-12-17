// Author: Kyle D. Gilsdorf
`ifndef __LOGICAL_ENVIRONMENT_SVH__
    `define __LOGICAL_ENVIRONMENT_SVH__
//-----------------------------------------------------------------------------
// Environment
//-----------------------------------------------------------------------------
class logical_environment extends uvm_env;
    typedef logical_environment this_type_t;
    `uvm_component_utils (logical_environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    logical_agent      agt;
    logical_scoreboard sbd;
    logical_config     cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //------------------------------------------------------------------------- 
    function new ( string name = "logical_environment", uvm_component parent );
       super.new ( name, parent );
    endfunction : new
 
    function void build_phase ( uvm_phase phase );
        super.build_phase ( phase );
        agt = logical_agent::type_id::create ("agt", this );
        sbd = logical_scoreboard::type_id::create ("sbd", this );
        if ( !uvm_config_db#(logical_config)::get(this, "", "cfg", cfg ) )
            `uvm_fatal ("logical_config", {"Configuration object must be set for ", get_full_name(), ".cfg" });
    endfunction : build_phase
 
    function void connect_phase ( uvm_phase phase );
        super.connect_phase ( phase );
        // Connect all subscribers to monitor
        agt.mtr.out_ap.connect ( sbd.analysis_out );
        // Connect all subscribers to driver
        agt.drv.in_ap.connect ( sbd.analysis_in );
    endfunction : connect_phase

endclass : logical_environment
`endif // __LOGICAL_ENVIRONMENT_SVH__