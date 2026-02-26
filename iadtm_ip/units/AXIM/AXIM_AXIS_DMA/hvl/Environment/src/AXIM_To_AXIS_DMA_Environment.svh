`ifndef __AXIM_TO_AXIS_DMA_ENVIRONMENT__SVH
    `define __AXIM_TO_AXIS_DMA_ENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  AXIM_To_AXIS_DMA_Environment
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
class AXIM_To_AXIS_DMA_Environment extends uvm_env;
    typedef AXIM_To_AXIS_DMA_Environment this_type_t;
    `uvm_component_utils(AXIM_To_AXIS_DMA_Environment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    AXIM_To_AXIS_DMA_Agent       dma_agt;
    AXIM_To_AXIS_DMA_ScoreBoard  dma_sbd;
    AXIM_To_AXIS_DMA_Config      dma_cfg;
    AXIM_To_AXIS_DMA_Predictor   dma_pre;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AXIM_To_AXIS_DMA_Environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        dma_agt = AXIM_To_AXIS_DMA_Agent::type_id::create("dma_agt", this);
        dma_sbd = AXIM_To_AXIS_DMA_ScoreBoard::type_id::create("dma_sbd", this);
        dma_pre = AXIM_To_AXIS_DMA_Predictor::type_id::create("dma_pre", this);

        uvm_config_db#(AXIM_To_AXIS_DMA_Agent)::set(this, "", "dma_agt", dma_agt);
        uvm_config_db#(AXIM_To_AXIS_DMA_ScoreBoard)::set(this, "", "dma_sbd", dma_sbd);
        uvm_config_db#(AXIM_To_AXIS_DMA_Predictor)::set(this, "", "dma_pre", dma_pre);

        if (!uvm_config_db#(AXIM_To_AXIS_DMA_Config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("AXIM_To_AXIS_DMA_Environment", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});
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

endclass : AXIM_To_AXIS_DMA_Environment
`endif // __AXIM_TO_AXIS_DMA_ENVIRONMENT__SVH
