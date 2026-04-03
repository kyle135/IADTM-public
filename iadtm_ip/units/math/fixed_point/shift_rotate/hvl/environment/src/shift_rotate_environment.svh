`ifndef __SHIFTROTATEENVIRONMENT__SVH
    `define __SHIFTROTATEENVIRONMENT__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_environment                                        ║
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
class shift_rotate_environment extends uvm_env;
    typedef shift_rotate_environment this_type_t;
    `uvm_component_utils(shift_rotate_environment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    shift_rotate_agent      agt;
    shift_rotate_score_board sbd;
    shift_rotate_config     cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "shift_rotate_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agt = shift_rotate_agent::type_id::create("agt", this);
        sbd = shift_rotate_score_board::type_id::create("sbd", this);
        if (!uvm_config_db#(shift_rotate_config)::get(this, "", "shift_rotate_config", cfg))
            `uvm_fatal("shift_rotate_environment", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        // Connect monitor → scoreboard (DUT results)
        agt.mtr.out_ap.connect(sbd.AnalysisOut);
        // Connect driver  → scoreboard (stimulus)
        agt.drv.in_ap.connect(sbd.AnalysisIn);
    endfunction : connect_phase

endclass : shift_rotate_environment
`endif // __SHIFTROTATEENVIRONMENT__SVH
