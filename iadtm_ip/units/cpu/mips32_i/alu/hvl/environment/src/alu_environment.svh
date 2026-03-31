//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:     alu_environment
// Description:     UVM Environment
//-----------------------------------------------------------------------------
`ifndef __ALU_ENVIRONMENT__SVH
    `define __ALU_ENVIRONMENT__SVH
class alu_environment extends uvm_env;
    typedef  alu_environment this_type_t;
    `uvm_component_utils(alu_environment);
    
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    alu_agent      alu_agt;
    alu_score_board alu_sbd;
    alu_config     alu_cfg;
    alu_predictor  alu_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //------------------------------------------------------------------------- 
    function new(string name = "alu_environment", uvm_component parent);
        super.new(name, parent);
     endfunction : new
 
    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        alu_agt = alu_agent::type_id::create("alu_agt", this);
        alu_sbd = alu_score_board::type_id::create("alu_sbd", this);
        alu_pre = alu_predictor::type_id::create("alu_pre", this);

        uvm_config_db#(alu_agent)::set(this, "", "alu_agt", alu_agt);
        uvm_config_db#(alu_score_board)::set(this, "", "alu_sbd", alu_sbd);
        uvm_config_db#(alu_predictor)::set(this, "", "alu_pre", alu_pre);

        if ( !uvm_config_db#(alu_config)::get(this, "", "alu_cfg", alu_cfg))
            `uvm_fatal(" alu_config", {"Configuration object must be set for ", get_full_name(), ".alu_cfg" });
    end
    endfunction : build_phase
 
    function void connect_phase(uvm_phase phase);
    //-------------------------------------------------------------
    // .---------.       .-----------.       .------------.
    // | Monitor |       | Predictor |       | Scoreboard |
    // |         |<>--->O|           |<>--->O|            |O<-----
    // '---------'       '-----------'       '------------'
    //
    begin
        super.connect_phase(phase);

        alu_agt.alu_mon.drv_ap.connect(alu_pre.analysis_export);
        // Connect Predictor
        alu_pre.expected_port.connect(alu_sbd.AnalysisIn);
        // Connect all subscribers to monitor
        alu_agt.alu_mon.mon_ap.connect(alu_sbd.AnalysisOut);
    end
    endfunction : connect_phase

endclass :  alu_environment
`endif // __ALU_ENVIRONMENT__SVH

