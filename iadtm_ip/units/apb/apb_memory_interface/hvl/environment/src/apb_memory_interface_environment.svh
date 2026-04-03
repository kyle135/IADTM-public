//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_environment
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
class apb_memory_interface_environment extends uvm_env;
    typedef apb_memory_interface_environment this_type_t;
    `uvm_component_utils(apb_memory_interface_environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    apb_memory_interface_agent      apb_agt;
    apb_memory_interface_score_board apb_sbd;
    apb_memory_interface_config     apb_cfg;
    apb_memory_interface_predictor  apb_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_memory_interface_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        apb_agt = apb_memory_interface_agent::type_id::create("apb_agt", this);
        apb_sbd = apb_memory_interface_score_board::type_id::create("apb_sbd", this);
        apb_pre = apb_memory_interface_predictor::type_id::create("apb_pre", this);

        uvm_config_db#(apb_memory_interface_agent)::set(this, "", "apb_agt", apb_agt);
        uvm_config_db#(apb_memory_interface_score_board)::set(this, "", "apb_sbd", apb_sbd);
        uvm_config_db#(apb_memory_interface_predictor)::set(this, "", "apb_pre", apb_pre);

        if (!uvm_config_db#(apb_memory_interface_config)::get(this, "", "apb_cfg", apb_cfg))
            `uvm_fatal("apb_memory_interface_environment", {"Configuration object must be set for ", get_full_name(), ".apb_cfg"});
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

endclass : apb_memory_interface_environment
`endif // __APBMEMORYINTERFACE_ENVIRONMENT__SVH
