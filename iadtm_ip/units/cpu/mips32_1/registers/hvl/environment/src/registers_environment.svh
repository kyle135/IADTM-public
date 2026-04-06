//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_environment
// Description:  UVM Environment — connects Agent, Predictor, and ScoreBoard.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_ENVIRONMENT__SVH
    `define __REGISTERS_ENVIRONMENT__SVH
class registers_environment extends uvm_env;
    typedef registers_environment this_type_t;
    `uvm_component_utils(registers_environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    registers_agent      reg_agt;
    registers_score_board reg_sbd;
    registers_config     reg_cfg;
    registers_predictor  reg_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "registers_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        reg_agt = registers_agent::type_id::create("reg_agt", this);
        reg_sbd = registers_score_board::type_id::create("reg_sbd", this);
        reg_pre = registers_predictor::type_id::create("reg_pre", this);

        uvm_config_db#(registers_agent)::set(this, "", "reg_agt", reg_agt);
        uvm_config_db#(registers_score_board)::set(this, "", "reg_sbd", reg_sbd);
        uvm_config_db#(registers_predictor)::set(this, "", "reg_pre", reg_pre);

        if (!uvm_config_db#(registers_config)::get(this, "", "reg_cfg", reg_cfg))
            `uvm_fatal("registers_environment", {"Configuration object must be set for ", get_full_name(), ".reg_cfg"});
    end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    //-------------------------------------------------------------
    // .---------.       .-----------.       .------------.
    // | Monitor |       | Predictor |       | Scoreboard |
    // |  drv_ap |<>--->O| analysis  |<>--->O| AnalysisIn |
    // |  mon_ap |<>----------------------------->O| AnalysisOut |
    // '---------'       '-----------'       '------------'
    //
    begin
        super.connect_phase(phase);
        // Monitor drv_ap → Predictor (captured inputs for golden model)
        reg_agt.reg_mon.drv_ap.connect(reg_pre.analysis_export);
        // Predictor expected_port → ScoreBoard AnalysisIn (predicted outputs)
        reg_pre.expected_port.connect(reg_sbd.AnalysisIn);
        // Monitor mon_ap → ScoreBoard AnalysisOut (actual DUT outputs)
        reg_agt.reg_mon.mon_ap.connect(reg_sbd.AnalysisOut);
    end
    endfunction : connect_phase

endclass : registers_environment
`endif // __REGISTERS_ENVIRONMENT__SVH
