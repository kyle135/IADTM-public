//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:     ALU_Environment
// Description:     UVM Environment
//-----------------------------------------------------------------------------
`ifndef __ALU_ENVIRONMENT__SVH
    `define __ALU_ENVIRONMENT__SVH
class ALU_Environment extends uvm_env;
    typedef  ALU_Environment this_type_t;
    `uvm_component_utils(ALU_Environment);
    
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    ALU_Agent      alu_agt;
    ALU_ScoreBoard alu_sbd;
    ALU_Config     alu_cfg;
    ALU_Predictor  alu_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //------------------------------------------------------------------------- 
    function new(string name = "ALU_Environment", uvm_component parent);
        super.new(name, parent);
     endfunction : new
 
    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        alu_agt = ALU_Agent::type_id::create("alu_agt", this);
        alu_sbd = ALU_ScoreBoard::type_id::create("alu_sbd", this);
        alu_pre = ALU_Predictor::type_id::create("alu_pre", this);

        uvm_config_db#(ALU_Agent)::set(this, "", "alu_agt", alu_agt);
        uvm_config_db#(ALU_ScoreBoard)::set(this, "", "alu_sbd", alu_sbd);
        uvm_config_db#(ALU_Predictor)::set(this, "", "alu_pre", alu_pre);

        if ( !uvm_config_db#(ALU_Config)::get(this, "", "alu_cfg", alu_cfg))
            `uvm_fatal(" ALU_Config", {"Configuration object must be set for ", get_full_name(), ".alu_cfg" });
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

endclass :  ALU_Environment
`endif // __ALU_ENVIRONMENT__SVH

