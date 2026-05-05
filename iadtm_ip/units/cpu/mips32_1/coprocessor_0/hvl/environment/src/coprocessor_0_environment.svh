//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_environment.svh
// Description:  UVM Environment — connects Agent, Predictor, and ScoreBoard.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_ENVIRONMENT__SVH
    `define __COPROCESSOR_0_ENVIRONMENT__SVH
class coprocessor_0_environment extends uvm_env;
    typedef coprocessor_0_environment this_type_t;
    `uvm_component_utils(coprocessor_0_environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    coprocessor_0_agent       cp0_agt;
    coprocessor_0_predictor   cp0_pre;
    coprocessor_0_score_board cp0_sbd;
    coprocessor_0_config      cp0_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_0_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        if (!uvm_config_db#(coprocessor_0_config)::get(this, "", "cp0_cfg", cp0_cfg))
            `uvm_fatal("coprocessor_0_environment", {"Configuration object must be set for ", get_full_name(), ".cp0_cfg"});

        cp0_agt = coprocessor_0_agent::type_id::create("cp0_agt", this);
        cp0_pre = coprocessor_0_predictor::type_id::create("cp0_pre", this);
        cp0_sbd = coprocessor_0_score_board::type_id::create("cp0_sbd", this);

        uvm_config_db#(coprocessor_0_config)::set(this, "*", "cp0_cfg", cp0_cfg);
    end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
        cp0_agt.cp0_mon.drv_ap.connect(cp0_pre.analysis_export);
        cp0_pre.expected_port.connect(cp0_sbd.AnalysisIn);
        cp0_agt.cp0_mon.mon_ap.connect(cp0_sbd.AnalysisOut);
    end
    endfunction : connect_phase

endclass : coprocessor_0_environment
`endif // __COPROCESSOR_0_ENVIRONMENT__SVH
