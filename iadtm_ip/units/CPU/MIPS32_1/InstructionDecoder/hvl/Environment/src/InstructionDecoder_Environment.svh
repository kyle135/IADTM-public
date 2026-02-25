//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  InstructionDecoder_Environment
// Description:  UVM Environment — connects Agent, Predictor, and ScoreBoard.
//-----------------------------------------------------------------------------
`ifndef __INSTRUCTIONDECODER_ENVIRONMENT__SVH
    `define __INSTRUCTIONDECODER_ENVIRONMENT__SVH
class InstructionDecoder_Environment extends uvm_env;
    typedef InstructionDecoder_Environment this_type_t;
    `uvm_component_utils(InstructionDecoder_Environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    InstructionDecoder_Agent      idec_agt;
    InstructionDecoder_ScoreBoard idec_sbd;
    InstructionDecoder_Config     idec_cfg;
    InstructionDecoder_Predictor  idec_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "InstructionDecoder_Environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        idec_agt = InstructionDecoder_Agent::type_id::create("idec_agt", this);
        idec_sbd = InstructionDecoder_ScoreBoard::type_id::create("idec_sbd", this);
        idec_pre = InstructionDecoder_Predictor::type_id::create("idec_pre", this);

        uvm_config_db#(InstructionDecoder_Agent)::set(this, "", "idec_agt", idec_agt);
        uvm_config_db#(InstructionDecoder_ScoreBoard)::set(this, "", "idec_sbd", idec_sbd);
        uvm_config_db#(InstructionDecoder_Predictor)::set(this, "", "idec_pre", idec_pre);

        if (!uvm_config_db#(InstructionDecoder_Config)::get(this, "", "idec_cfg", idec_cfg))
            `uvm_fatal("InstructionDecoder_Environment", {"Configuration object must be set for ", get_full_name(), ".idec_cfg"});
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
        idec_agt.idec_mon.drv_ap.connect(idec_pre.analysis_export);
        // Predictor expected_port → ScoreBoard AnalysisIn (predicted outputs)
        idec_pre.expected_port.connect(idec_sbd.AnalysisIn);
        // Monitor mon_ap → ScoreBoard AnalysisOut (actual DUT outputs)
        idec_agt.idec_mon.mon_ap.connect(idec_sbd.AnalysisOut);
    end
    endfunction : connect_phase

endclass : InstructionDecoder_Environment
`endif // __INSTRUCTIONDECODER_ENVIRONMENT__SVH
