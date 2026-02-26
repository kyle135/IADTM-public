//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  MIPS32_1_Environment
// Description:  UVM Environment for MIPS32_1 top-level verification.
//               Contains:
//                 - Active MIPS32_1_Agent (drives AHB slave responses)
//                 - Passive ALU_Agent (monitors ALU internal signals)
//                 - Passive ProgramCounter_Agent (monitors PC internals)
//                 - Passive InstructionDecoder_Agent (monitors ID internals)
//                 - Passive Registers_Agent (monitors register file internals)
//                 - MIPS32_1_ScoreBoard
//                 - MIPS32_1_Predictor
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_ENVIRONMENT__SVH
    `define __MIPS32_1_ENVIRONMENT__SVH
class MIPS32_1_Environment extends uvm_env;
    typedef MIPS32_1_Environment this_type_t;
    `uvm_component_utils(MIPS32_1_Environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    // Active top-level agent
    MIPS32_1_Agent       mips_agt;
    MIPS32_1_ScoreBoard  mips_sbd;
    MIPS32_1_Config      mips_cfg;
    MIPS32_1_Predictor   mips_pre;

    // Passive sub-module agents
    ALU_Agent                alu_agt;
    ProgramCounter_Agent     pc_agt;
    InstructionDecoder_Agent idec_agt;
    Registers_Agent          reg_agt;

    // Passive sub-module config objects
    ALU_Config                alu_cfg;
    ProgramCounter_Config     pc_cfg;
    InstructionDecoder_Config idec_cfg;
    Registers_Config          reg_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "MIPS32_1_Environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        //---------------------------------------------------------------------
        // Get configuration
        //---------------------------------------------------------------------
        if (!uvm_config_db#(MIPS32_1_Config)::get(this, "", "mips_cfg", mips_cfg))
            `uvm_fatal("MIPS32_1_Environment",
                {"Configuration object must be set for ", get_full_name(), ".mips_cfg"});

        //---------------------------------------------------------------------
        // Create active top-level agent
        //---------------------------------------------------------------------
        mips_agt = MIPS32_1_Agent::type_id::create("mips_agt", this);
        mips_sbd = MIPS32_1_ScoreBoard::type_id::create("mips_sbd", this);
        mips_pre = MIPS32_1_Predictor::type_id::create("mips_pre", this);

        //---------------------------------------------------------------------
        // Create passive sub-module agents
        // Set is_active to UVM_PASSIVE before create so build_phase sees it
        //---------------------------------------------------------------------
        uvm_config_db#(uvm_active_passive_enum)::set(this, "alu_agt",  "is_active", UVM_PASSIVE);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "pc_agt",   "is_active", UVM_PASSIVE);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "idec_agt", "is_active", UVM_PASSIVE);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "reg_agt",  "is_active", UVM_PASSIVE);

        alu_agt  = ALU_Agent::type_id::create("alu_agt",  this);
        pc_agt   = ProgramCounter_Agent::type_id::create("pc_agt",   this);
        idec_agt = InstructionDecoder_Agent::type_id::create("idec_agt", this);
        reg_agt  = Registers_Agent::type_id::create("reg_agt",  this);

        //---------------------------------------------------------------------
        // Create and propagate sub-module config objects
        // Each sub-module Monitor does a config_db::get(this, "", "<key>", ...)
        // so we set with wildcard "*" to reach any depth in the hierarchy.
        //---------------------------------------------------------------------
        alu_cfg  = ALU_Config::type_id::create("alu_cfg");
        pc_cfg   = ProgramCounter_Config::type_id::create("pc_cfg");
        idec_cfg = InstructionDecoder_Config::type_id::create("idec_cfg");
        reg_cfg  = Registers_Config::type_id::create("reg_cfg");

        uvm_config_db#(ALU_Config)::set(this, "*", "alu_cfg", alu_cfg);
        uvm_config_db#(ProgramCounter_Config)::set(this, "*", "pc_cfg", pc_cfg);
        uvm_config_db#(InstructionDecoder_Config)::set(this, "*", "id_cfg", idec_cfg);
        uvm_config_db#(Registers_Config)::set(this, "*", "reg_cfg", reg_cfg);

        //---------------------------------------------------------------------
        // Propagate top-level references
        //---------------------------------------------------------------------
        uvm_config_db#(MIPS32_1_Agent)::set(this, "", "mips_agt", mips_agt);
        uvm_config_db#(MIPS32_1_ScoreBoard)::set(this, "", "mips_sbd", mips_sbd);
        uvm_config_db#(MIPS32_1_Predictor)::set(this, "", "mips_pre", mips_pre);
    end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);

        //---------------------------------------------------------------------
        // Connect top-level monitor -> predictor -> scoreboard
        //---------------------------------------------------------------------
        // .---------.       .-----------.       .------------.
        // | Monitor |       | Predictor |       | ScoreBoard |
        // |         |<>--->O|           |<>--->O|            |O<-----
        // '---------'       '-----------'       '------------'
        //---------------------------------------------------------------------
        mips_agt.mips_mon.drv_ap.connect(mips_pre.analysis_export);
        mips_pre.expected_port.connect(mips_sbd.AnalysisIn);
        mips_agt.mips_mon.mon_ap.connect(mips_sbd.AnalysisOut);

        //---------------------------------------------------------------------
        // Passive sub-module agent monitors are connected automatically via
        // their analysis ports. Users can extend this to connect sub-module
        // monitor outputs to additional scoreboards or coverage collectors.
        //---------------------------------------------------------------------
    end
    endfunction : connect_phase

endclass : MIPS32_1_Environment
`endif // __MIPS32_1_ENVIRONMENT__SVH
