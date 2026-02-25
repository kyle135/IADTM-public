`ifndef __FIXEDPOINTCOUNTLEADINGENVIRONMENT__SVH
    `define __FIXEDPOINTCOUNTLEADINGENVIRONMENT__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeadingEnvironment                             ║
// ║ Description : UVM environment that wires the agent (driver, monitor,        ║
// ║               sequencer) to the scoreboard.                                 ║
// ║               - Driver.in_ap   -> Scoreboard.AnalysisIn   (stimulus)        ║
// ║               - Monitor.out_ap -> Scoreboard.AnalysisOut  (DUT results)     ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointCountLeadingEnvironment extends uvm_env;
    typedef FixedPointCountLeadingEnvironment this_type_t;
    `uvm_component_utils(FixedPointCountLeadingEnvironment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FixedPointCountLeadingAgent      agt;
    FixedPointCountLeadingScoreboard sbd;
    FixedPointCountLeadingConfig     cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FixedPointCountLeadingEnvironment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agt = FixedPointCountLeadingAgent::type_id::create("agt", this);
        sbd = FixedPointCountLeadingScoreboard::type_id::create("sbd", this);
        if (!uvm_config_db#(FixedPointCountLeadingConfig)::get(this, "", "FixedPointCountLeadingConfig", cfg))
            `uvm_fatal("FixedPointCountLeadingEnvironment", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        // Connect monitor -> scoreboard (DUT results)
        agt.mtr.out_ap.connect(sbd.AnalysisOut);
        // Connect driver  -> scoreboard (stimulus)
        agt.drv.in_ap.connect(sbd.AnalysisIn);
    endfunction : connect_phase

endclass : FixedPointCountLeadingEnvironment
`endif // __FIXEDPOINTCOUNTLEADINGENVIRONMENT__SVH
