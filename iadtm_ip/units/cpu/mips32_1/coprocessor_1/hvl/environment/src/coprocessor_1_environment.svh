//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_environment
// Description:  UVM Environment — connects Agent, Predictor, and ScoreBoard.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_1_ENVIRONMENT__SVH
    `define __COPROCESSOR_1_ENVIRONMENT__SVH
class coprocessor_1_environment extends uvm_env;
    typedef coprocessor_1_environment this_type_t;
    `uvm_component_utils(coprocessor_1_environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    coprocessor_1_agent       cp1_agt;
    coprocessor_1_predictor   cp1_pre;
    coprocessor_1_score_board cp1_sbd;
    coprocessor_1_config      cp1_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        cp1_agt = coprocessor_1_agent::type_id::create("cp1_agt", this);
        cp1_sbd = coprocessor_1_score_board::type_id::create("cp1_sbd", this);
        cp1_pre = coprocessor_1_predictor::type_id::create("cp1_pre", this);

        uvm_config_db#(coprocessor_1_agent)::set(this, "", "cp1_agt", cp1_agt);
        uvm_config_db#(coprocessor_1_score_board)::set(this, "", "cp1_sbd", cp1_sbd);
        uvm_config_db#(coprocessor_1_predictor)::set(this, "", "cp1_pre", cp1_pre);

        if (!uvm_config_db#(coprocessor_1_config)::get(this, "", "cp1_cfg", cp1_cfg))
            `uvm_fatal("coprocessor_1_environment", {"Configuration object must be set for ", get_full_name(), ".cp1_cfg"});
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
        cp1_agt.cp1_mon.drv_ap.connect(cp1_pre.analysis_export);
        cp1_pre.expected_port.connect(cp1_sbd.AnalysisIn);
        cp1_agt.cp1_mon.mon_ap.connect(cp1_sbd.AnalysisOut);
    end
    endfunction : connect_phase

endclass : coprocessor_1_environment
`endif // __COPROCESSOR_1_ENVIRONMENT__SVH
