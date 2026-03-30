`ifndef __AXIM_TO_AXIS_DMA_ENVIRONMENT__SVH
    `define __AXIM_TO_AXIS_DMA_ENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_to_axis_dma_environment
// Description:  UVM Environment — connects Agent, Predictor, and ScoreBoard.
//
//  .---------.       .-----------.       .------------.
//  | Monitor |       | Predictor |       | Scoreboard |
//  |  drv_ap |<>--->O| exp_port  |<>--->O| AnalysisIn |
//  |  mon_ap |<>----------------------------->O| AnalysisOut|
//  '---------'       '-----------'       '------------'
//
//  DMA start commands flow: Monitor.drv_ap → Predictor → ScoreBoard.AnalysisIn
//  AXIS data beats flow:   Monitor.mon_ap → ScoreBoard.AnalysisOut
//-----------------------------------------------------------------------------
class axim_to_axis_dma_environment extends uvm_env;
    typedef axim_to_axis_dma_environment this_type_t;
    `uvm_component_utils(axim_to_axis_dma_environment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    axim_to_axis_dma_agent       dma_agt;
    axim_to_axis_dma_score_board  dma_sbd;
    axim_to_axis_dma_config      dma_cfg;
    axim_to_axis_dma_predictor   dma_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "axim_to_axis_dma_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        dma_agt = axim_to_axis_dma_agent::type_id::create("dma_agt", this);
        dma_sbd = axim_to_axis_dma_score_board::type_id::create("dma_sbd", this);
        dma_pre = axim_to_axis_dma_predictor::type_id::create("dma_pre", this);

        uvm_config_db#(axim_to_axis_dma_agent)::set(this, "", "dma_agt", dma_agt);
        uvm_config_db#(axim_to_axis_dma_score_board)::set(this, "", "dma_sbd", dma_sbd);
        uvm_config_db#(axim_to_axis_dma_predictor)::set(this, "", "dma_pre", dma_pre);

        if (!uvm_config_db#(axim_to_axis_dma_config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("axim_to_axis_dma_environment", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});
    end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
        // Monitor drv_ap → Predictor (DMA commands for golden model)
        dma_agt.dma_mon.drv_ap.connect(dma_pre.analysis_export);
        // Predictor expected_port → ScoreBoard AnalysisIn (predicted AXIS beats)
        dma_pre.expected_port.connect(dma_sbd.AnalysisIn);
        // Monitor mon_ap → ScoreBoard AnalysisOut (actual AXIS beats)
        dma_agt.dma_mon.mon_ap.connect(dma_sbd.AnalysisOut);
    end
    endfunction : connect_phase

endclass : axim_to_axis_dma_environment
`endif // __AXIM_TO_AXIS_DMA_ENVIRONMENT__SVH
