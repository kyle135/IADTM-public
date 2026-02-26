`ifndef __AXIM_TO_AXIS_DMA_AGENT__SVH
    `define __AXIM_TO_AXIS_DMA_AGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  AXIM_To_AXIS_DMA_Agent
// Description:  UVM Agent for AXIM_To_AXIS_DMA testbench.
//               Creates Monitor (always), Sequencer + Driver (when active).
//-----------------------------------------------------------------------------
class AXIM_To_AXIS_DMA_Agent extends uvm_agent;
    typedef AXIM_To_AXIS_DMA_Agent this_type_t;
    `uvm_component_utils(AXIM_To_AXIS_DMA_Agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    AXIM_To_AXIS_DMA_Monitor      dma_mon;
    AXIM_To_AXIS_DMA_Driver       dma_drv;
    AXIM_To_AXIS_DMA_Sequencer    dma_sqr;
    AXIM_To_AXIS_DMA_Config       dma_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AXIM_To_AXIS_DMA_Agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        dma_mon = AXIM_To_AXIS_DMA_Monitor::type_id::create("dma_mon", this);

        if (!uvm_config_db#(AXIM_To_AXIS_DMA_Config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("AXIM_To_AXIS_DMA_Agent", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});

        if (dma_cfg.is_active == UVM_ACTIVE) begin
            dma_sqr = AXIM_To_AXIS_DMA_Sequencer::type_id::create("dma_sqr", this);
            dma_drv = AXIM_To_AXIS_DMA_Driver::type_id::create("dma_drv", this);
        end
    end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
        if (dma_cfg.is_active == UVM_ACTIVE) begin
            dma_drv.seq_item_port.connect(dma_sqr.seq_item_export);
        end
    end
    endfunction : connect_phase

endclass : AXIM_To_AXIS_DMA_Agent
`endif // __AXIM_TO_AXIS_DMA_AGENT__SVH
