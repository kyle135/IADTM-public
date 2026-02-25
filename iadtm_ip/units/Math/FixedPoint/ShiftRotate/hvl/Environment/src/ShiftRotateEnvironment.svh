`ifndef __SHIFTROTATEENVIRONMENT__SVH
    `define __SHIFTROTATEENVIRONMENT__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : ShiftRotateEnvironment                                        ║
// ║ Description : UVM environment that wires the agent (driver, monitor,        ║
// ║               sequencer) to the scoreboard.                                 ║
// ║               • Driver.in_ap   → Scoreboard.AnalysisIn   (stimulus)        ║
// ║               • Monitor.out_ap → Scoreboard.AnalysisOut  (DUT results)     ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class ShiftRotateEnvironment extends uvm_env;
    typedef ShiftRotateEnvironment this_type_t;
    `uvm_component_utils(ShiftRotateEnvironment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    ShiftRotateAgent      agt;
    ShiftRotateScoreBoard sbd;
    ShiftRotateConfig     cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ShiftRotateEnvironment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agt = ShiftRotateAgent::type_id::create("agt", this);
        sbd = ShiftRotateScoreBoard::type_id::create("sbd", this);
        if (!uvm_config_db#(ShiftRotateConfig)::get(this, "", "ShiftRotateConfig", cfg))
            `uvm_fatal("ShiftRotateEnvironment", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        // Connect monitor → scoreboard (DUT results)
        agt.mtr.out_ap.connect(sbd.AnalysisOut);
        // Connect driver  → scoreboard (stimulus)
        agt.drv.in_ap.connect(sbd.AnalysisIn);
    endfunction : connect_phase

endclass : ShiftRotateEnvironment
`endif // __SHIFTROTATEENVIRONMENT__SVH
