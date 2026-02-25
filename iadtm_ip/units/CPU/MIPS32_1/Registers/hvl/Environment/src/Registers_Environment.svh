//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_Environment
// Description:  UVM Environment — connects Agent, Predictor, and ScoreBoard.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_ENVIRONMENT__SVH
    `define __REGISTERS_ENVIRONMENT__SVH
class Registers_Environment extends uvm_env;
    typedef Registers_Environment this_type_t;
    `uvm_component_utils(Registers_Environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    Registers_Agent      reg_agt;
    Registers_ScoreBoard reg_sbd;
    Registers_Config     reg_cfg;
    Registers_Predictor  reg_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "Registers_Environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        reg_agt = Registers_Agent::type_id::create("reg_agt", this);
        reg_sbd = Registers_ScoreBoard::type_id::create("reg_sbd", this);
        reg_pre = Registers_Predictor::type_id::create("reg_pre", this);

        uvm_config_db#(Registers_Agent)::set(this, "", "reg_agt", reg_agt);
        uvm_config_db#(Registers_ScoreBoard)::set(this, "", "reg_sbd", reg_sbd);
        uvm_config_db#(Registers_Predictor)::set(this, "", "reg_pre", reg_pre);

        if (!uvm_config_db#(Registers_Config)::get(this, "", "reg_cfg", reg_cfg))
            `uvm_fatal("Registers_Environment", {"Configuration object must be set for ", get_full_name(), ".reg_cfg"});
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

endclass : Registers_Environment
`endif // __REGISTERS_ENVIRONMENT__SVH
