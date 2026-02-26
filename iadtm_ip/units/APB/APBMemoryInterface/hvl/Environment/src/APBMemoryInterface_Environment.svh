//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  APBMemoryInterface_Environment
// Description:  UVM Environment — connects Agent, Predictor, and ScoreBoard.
//
//  .---------.       .-----------.       .------------.
//  | Monitor |       | Predictor |       | Scoreboard |
//  |  drv_ap |<>--->O| exp_port  |<>--->O| AnalysisIn |
//  |  mon_ap |<>----------------------------->O| AnalysisOut |
//  '---------'       '-----------'       '------------'
//
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_ENVIRONMENT__SVH
    `define __APBMEMORYINTERFACE_ENVIRONMENT__SVH
class APBMemoryInterface_Environment extends uvm_env;
    typedef APBMemoryInterface_Environment this_type_t;
    `uvm_component_utils(APBMemoryInterface_Environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    APBMemoryInterface_Agent      apb_agt;
    APBMemoryInterface_ScoreBoard apb_sbd;
    APBMemoryInterface_Config     apb_cfg;
    APBMemoryInterface_Predictor  apb_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "APBMemoryInterface_Environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        apb_agt = APBMemoryInterface_Agent::type_id::create("apb_agt", this);
        apb_sbd = APBMemoryInterface_ScoreBoard::type_id::create("apb_sbd", this);
        apb_pre = APBMemoryInterface_Predictor::type_id::create("apb_pre", this);

        uvm_config_db#(APBMemoryInterface_Agent)::set(this, "", "apb_agt", apb_agt);
        uvm_config_db#(APBMemoryInterface_ScoreBoard)::set(this, "", "apb_sbd", apb_sbd);
        uvm_config_db#(APBMemoryInterface_Predictor)::set(this, "", "apb_pre", apb_pre);

        if (!uvm_config_db#(APBMemoryInterface_Config)::get(this, "", "apb_cfg", apb_cfg))
            `uvm_fatal("APBMemoryInterface_Environment", {"Configuration object must be set for ", get_full_name(), ".apb_cfg"});
    end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
        // Monitor drv_ap → Predictor (captured inputs for golden model)
        apb_agt.apb_mon.drv_ap.connect(apb_pre.analysis_export);
        // Predictor expected_port → ScoreBoard AnalysisIn (predicted outputs)
        apb_pre.expected_port.connect(apb_sbd.AnalysisIn);
        // Monitor mon_ap → ScoreBoard AnalysisOut (actual DUT outputs)
        apb_agt.apb_mon.mon_ap.connect(apb_sbd.AnalysisOut);
    end
    endfunction : connect_phase

endclass : APBMemoryInterface_Environment
`endif // __APBMEMORYINTERFACE_ENVIRONMENT__SVH
