`ifndef __AXIM_TO_AXIS_DMA_AGENT__SVH
    `define __AXIM_TO_AXIS_DMA_AGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_to_axis_dma_agent
// Description:  UVM Agent for axim_to_axis_dma testbench.
//               Creates Monitor (always), Sequencer + Driver (when active).
//-----------------------------------------------------------------------------
class axim_to_axis_dma_agent extends uvm_agent;
    typedef axim_to_axis_dma_agent this_type_t;
    `uvm_component_utils(axim_to_axis_dma_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    axim_to_axis_dma_monitor      dma_mon;
    axim_to_axis_dma_driver       dma_drv;
    axim_to_axis_dma_sequencer    dma_sqr;
    axim_to_axis_dma_config       dma_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "axim_to_axis_dma_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        dma_mon = axim_to_axis_dma_monitor::type_id::create("dma_mon", this);

        if (!uvm_config_db#(axim_to_axis_dma_config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("axim_to_axis_dma_agent", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});

        if (dma_cfg.is_active == UVM_ACTIVE) begin
            dma_sqr = axim_to_axis_dma_sequencer::type_id::create("dma_sqr", this);
            dma_drv = axim_to_axis_dma_driver::type_id::create("dma_drv", this);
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

endclass : axim_to_axis_dma_agent
`endif // __AXIM_TO_AXIS_DMA_AGENT__SVH
