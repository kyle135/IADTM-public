//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_environment
// Description:  UVM Environment for mips32_1 top-level verification.
//               Contains:
//                 - Active mips32_1_agent (drives AHB slave responses)
//                 - Passive alu_agent (monitors alu internal signals)
//                 - Passive program_counter_agent (monitors PC internals)
//                 - Passive instruction_decoder_agent (monitors ID internals)
//                 - Passive registers_agent (monitors register file internals)
//                 - Passive coprocessor_0_agent (monitors CP0 signals)
//                 - Passive coprocessor_1_agent (monitors CP1 signals)
//                 - Passive memory_management_unit_agent immu_agt (IMMU)
//                 - Passive memory_management_unit_agent dmmu_agt (DMMU)
//                 - mips32_1_score_board
//                 - mips32_1_predictor
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_ENVIRONMENT__SVH
    `define __MIPS32_1_ENVIRONMENT__SVH
class mips32_1_environment extends uvm_env;
    typedef mips32_1_environment this_type_t;
    `uvm_component_utils(mips32_1_environment);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    // Active top-level agent
    mips32_1_agent       mips_agt;
    mips32_1_score_board  mips_sbd;
    mips32_1_config      mips_cfg;
    mips32_1_predictor   mips_pre;

    // Passive sub-module agents (pipeline)
    alu_agent                alu_agt;
    program_counter_agent     pc_agt;
    instruction_decoder_agent idec_agt;
    registers_agent          reg_agt;

    // Passive sub-module config objects (pipeline)
    alu_config                alu_cfg;
    program_counter_config     pc_cfg;
    instruction_decoder_config idec_cfg;
    registers_config          reg_cfg;

    // Passive coprocessor agents
    coprocessor_0_agent       cp0_agt;
    coprocessor_1_agent       cp1_agt;
    coprocessor_0_config      cp0_cfg;
    coprocessor_1_config      cp1_cfg;

    // Passive MMU agents — one per MMU instance (IMMU and DMMU)
    memory_management_unit_agent  immu_agt;
    memory_management_unit_agent  dmmu_agt;
    mmu_agent_config              immu_cfg;
    mmu_agent_config              dmmu_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        //---------------------------------------------------------------------
        // Get configuration
        //---------------------------------------------------------------------
        if (!uvm_config_db#(mips32_1_config)::get(this, "", "mips_cfg", mips_cfg))
            `uvm_fatal("mips32_1_environment",
                {"Configuration object must be set for ", get_full_name(), ".mips_cfg"});

        //---------------------------------------------------------------------
        // Create active top-level agent
        //---------------------------------------------------------------------
        mips_agt = mips32_1_agent::type_id::create("mips_agt", this);
        mips_sbd = mips32_1_score_board::type_id::create("mips_sbd", this);
        mips_pre = mips32_1_predictor::type_id::create("mips_pre", this);

        //---------------------------------------------------------------------
        // Create passive sub-module agents
        // Set is_active to UVM_PASSIVE before create so build_phase sees it
        //---------------------------------------------------------------------
        uvm_config_db#(uvm_active_passive_enum)::set(this, "alu_agt",  "is_active", UVM_PASSIVE);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "pc_agt",   "is_active", UVM_PASSIVE);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "idec_agt", "is_active", UVM_PASSIVE);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "reg_agt",  "is_active", UVM_PASSIVE);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "cp0_agt",  "is_active", UVM_PASSIVE);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "cp1_agt",  "is_active", UVM_PASSIVE);

        alu_agt  = alu_agent::type_id::create("alu_agt",  this);
        pc_agt   = program_counter_agent::type_id::create("pc_agt",   this);
        idec_agt = instruction_decoder_agent::type_id::create("idec_agt", this);
        reg_agt  = registers_agent::type_id::create("reg_agt",  this);
        cp0_agt  = coprocessor_0_agent::type_id::create("cp0_agt",  this);
        cp1_agt  = coprocessor_1_agent::type_id::create("cp1_agt",  this);
        immu_agt = memory_management_unit_agent::type_id::create("immu_agt", this);
        dmmu_agt = memory_management_unit_agent::type_id::create("dmmu_agt", this);

        //---------------------------------------------------------------------
        // Create and propagate sub-module config objects
        // Each sub-module Monitor does a config_db::get(this, "", "<key>", ...)
        // so we set with wildcard "*" to reach any depth in the hierarchy.
        //---------------------------------------------------------------------
        alu_cfg  = alu_config::type_id::create("alu_cfg");
        pc_cfg   = program_counter_config::type_id::create("pc_cfg");
        idec_cfg = instruction_decoder_config::type_id::create("idec_cfg");
        reg_cfg  = registers_config::type_id::create("reg_cfg");
        cp0_cfg  = coprocessor_0_config::type_id::create("cp0_cfg");
        cp1_cfg  = coprocessor_1_config::type_id::create("cp1_cfg");
        immu_cfg = mmu_agent_config::type_id::create("immu_cfg");
        dmmu_cfg = mmu_agent_config::type_id::create("dmmu_cfg");
        immu_cfg.is_active = UVM_PASSIVE;
        dmmu_cfg.is_active = UVM_PASSIVE;

        uvm_config_db#(alu_config)::set(this, "*", "alu_cfg", alu_cfg);
        uvm_config_db#(program_counter_config)::set(this, "*", "pc_cfg", pc_cfg);
        uvm_config_db#(instruction_decoder_config)::set(this, "*", "id_cfg", idec_cfg);
        uvm_config_db#(registers_config)::set(this, "*", "reg_cfg", reg_cfg);
        // CP0 and CP1 configs — scoped to each agent's subtree
        uvm_config_db#(coprocessor_0_config)::set(this, "cp0_agt.*",  "cp0_cfg", cp0_cfg);
        uvm_config_db#(coprocessor_1_config)::set(this, "cp1_agt.*",  "cp1_cfg", cp1_cfg);
        // NOTE: the MMU agent fetches cfg at its OWN level via
        // get(this, "", "cfg"), so the set scope must match the agent node
        // itself ("immu_agt"), NOT its subtree ("immu_agt.*"). The ".*" glob
        // only matches children (e.g. immu_agt.monitor) and silently misses
        // the agent, leaving it at the UVM_ACTIVE default — its driver then
        // collides with the TB's structural taps on vaddr_valid (X), firing
        // the a_exception_requires_valid assertion every cycle.
        uvm_config_db#(mmu_agent_config)::set(this,     "immu_agt", "cfg",     immu_cfg);
        uvm_config_db#(mmu_agent_config)::set(this,     "dmmu_agt", "cfg",     dmmu_cfg);

        //---------------------------------------------------------------------
        // Route MMU virtual interfaces — both instances share the key "vif"
        // so we fetch each from config_db using distinct TB-registered keys
        // ("immu_vif" / "dmmu_vif") and re-set scoped to each agent's subtree.
        //---------------------------------------------------------------------
        begin
            virtual memory_management_unit_if immu_vif_h;
            virtual memory_management_unit_if dmmu_vif_h;
            if (!uvm_config_db#(virtual memory_management_unit_if)::get(
                    this, "", "immu_vif", immu_vif_h))
                `uvm_fatal("mips32_1_environment", "immu_vif not set in config_db");
            if (!uvm_config_db#(virtual memory_management_unit_if)::get(
                    this, "", "dmmu_vif", dmmu_vif_h))
                `uvm_fatal("mips32_1_environment", "dmmu_vif not set in config_db");
            uvm_config_db#(virtual memory_management_unit_if)::set(
                this, "immu_agt.*", "vif", immu_vif_h);
            uvm_config_db#(virtual memory_management_unit_if)::set(
                this, "dmmu_agt.*", "vif", dmmu_vif_h);
        end

        //---------------------------------------------------------------------
        // Propagate top-level references
        //---------------------------------------------------------------------
        uvm_config_db#(mips32_1_agent)::set(this, "", "mips_agt", mips_agt);
        uvm_config_db#(mips32_1_score_board)::set(this, "", "mips_sbd", mips_sbd);
        uvm_config_db#(mips32_1_predictor)::set(this, "", "mips_pre", mips_pre);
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
        mips_agt.mips_mon.drv_ap.connect(mips_sbd.AnalysisOut);
        mips_agt.mips_mon.wb_ap.connect(mips_pre.wb_actual_imp);
        mips_pre.wb_expected_port.connect(mips_sbd.AnalysisInWb);
        mips_agt.mips_mon.wb_ap.connect(mips_sbd.AnalysisOutWb);
        // Exceptions taken (CP0 model) and the driver's items (data memory preloads)
        mips_agt.mips_mon.exc_ap.connect(mips_pre.exc_imp);
        if (mips_agt.get_is_active() == UVM_ACTIVE)
            mips_agt.mips_drv.drv_ap.connect(mips_pre.seq_imp);

        //---------------------------------------------------------------------
        // Passive sub-module agent monitors are connected automatically via
        // their analysis ports. Users can extend this to connect sub-module
        // monitor outputs to additional scoreboards or coverage collectors.
        //---------------------------------------------------------------------
    end
    endfunction : connect_phase

endclass : mips32_1_environment
`endif // __MIPS32_1_ENVIRONMENT__SVH
