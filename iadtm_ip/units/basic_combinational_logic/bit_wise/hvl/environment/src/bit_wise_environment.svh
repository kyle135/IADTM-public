// Author: Kyle D. Gilsdorf
`ifndef __BIT_WISE_ENVIRONMENT_SVH__
    `define __BIT_WISE_ENVIRONMENT_SVH__
//-----------------------------------------------------------------------------
// Environment
//-----------------------------------------------------------------------------
class bit_wise_environment extends uvm_env;
    typedef bit_wise_environment this_type_t;
    `uvm_component_utils (bit_wise_environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    bit_wise_agent      agt;
    bit_wise_scoreboard sbd;
    bit_wise_config     cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //------------------------------------------------------------------------- 
    function new ( string name = "bit_wise_environment", uvm_component parent );
       super.new ( name, parent );
    endfunction : new
 
    function void build_phase ( uvm_phase phase );
        super.build_phase ( phase );
        agt = bit_wise_agent::type_id::create ("agt", this );
        sbd = bit_wise_scoreboard::type_id::create ("sbd", this );
        if ( !uvm_config_db#(bit_wise_config)::get(this, "", "cfg", cfg ) )
            `uvm_fatal ("bit_wise_config", {"Configuration object must be set for ", get_full_name(), ".cfg" });
    endfunction : build_phase
 
    function void connect_phase ( uvm_phase phase );
        super.connect_phase ( phase );
        // Connect all subscribers to monitor
        agt.mtr.out_ap.connect ( sbd.analysis_out );
        // Connect all subscribers to driver
        agt.drv.in_ap.connect ( sbd.analysis_in );
    endfunction : connect_phase

endclass : bit_wise_environment
`endif // __BIT_WISE_ENVIRONMENT_SVH__