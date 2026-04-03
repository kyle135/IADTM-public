//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_environment
// Description:  UVM Environment — connects Agent, Predictor, and ScoreBoard.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_ENVIRONMENT__SVH
    `define __PROGRAM_COUNTER_ENVIRONMENT__SVH
class program_counter_environment extends uvm_env;
    typedef program_counter_environment this_type_t;
    `uvm_component_utils(program_counter_environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    program_counter_agent      pc_agt;
    program_counter_score_board pc_sbd;
    program_counter_config     pc_cfg;
    program_counter_predictor  pc_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "program_counter_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        pc_agt = program_counter_agent::type_id::create("pc_agt", this);
        pc_sbd = program_counter_score_board::type_id::create("pc_sbd", this);
        pc_pre = program_counter_predictor::type_id::create("pc_pre", this);

        uvm_config_db#(program_counter_agent)::set(this, "", "pc_agt", pc_agt);
        uvm_config_db#(program_counter_score_board)::set(this, "", "pc_sbd", pc_sbd);
        uvm_config_db#(program_counter_predictor)::set(this, "", "pc_pre", pc_pre);

        if (!uvm_config_db#(program_counter_config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("program_counter_environment", {"Configuration object must be set for ", get_full_name(), ".pc_cfg"});
    end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    //-------------------------------------------------------------
    // .---------.       .-----------.       .------------.
    // | Monitor |       | Predictor |       | Scoreboard |
    // |  drv_ap |<>--->O| exp_port  |<>--->O| AnalysisIn |
    // |  mon_ap |<>----------------------------->O| AnalysisOut |
    // '---------'       '-----------'       '------------'
    //
    begin
        super.connect_phase(phase);
        // Monitor drv_ap → Predictor (captured inputs for golden model)
        pc_agt.pc_mon.drv_ap.connect(pc_pre.analysis_export);
        // Predictor expected_port → ScoreBoard AnalysisIn (predicted outputs)
        pc_pre.expected_port.connect(pc_sbd.AnalysisIn);
        // Monitor mon_ap → ScoreBoard AnalysisOut (actual DUT outputs)
        pc_agt.pc_mon.mon_ap.connect(pc_sbd.AnalysisOut);
    end
    endfunction : connect_phase

endclass : program_counter_environment
`endif // __PROGRAM_COUNTER_ENVIRONMENT__SVH
