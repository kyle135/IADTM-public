`ifndef __AXIM_TO_AXIS_DMA_MONITOR__SVH
    `define __AXIM_TO_AXIS_DMA_MONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  AXIM_To_AXIS_DMA_Monitor
// Description:  UVM Monitor for AXIM_To_AXIS_DMA testbench.
//               Operates in two clock domains:
//               1. AXI-MM domain: Detects DMA start commands → drv_ap (to Predictor)
//               2. AXI-Stream domain: Captures output data beats → mon_ap (to ScoreBoard)
//               Ordering: drv_ap fires before mon_ap due to pipeline latency.
//-----------------------------------------------------------------------------
class AXIM_To_AXIS_DMA_Monitor extends uvm_monitor;
    typedef AXIM_To_AXIS_DMA_Monitor this_type_t;
    `uvm_component_utils(AXIM_To_AXIS_DMA_Monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual AXIM_To_AXIS_DMA_Interface                       dma_intf;
    AXIM_To_AXIS_DMA_Config                                  dma_cfg;
    uvm_analysis_port #(AXIM_To_AXIS_DMA_SequenceItem)       drv_ap;
    uvm_analysis_port #(AXIM_To_AXIS_DMA_SequenceItem)       mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AXIM_To_AXIS_DMA_Monitor", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
        mon_ap = new("mon_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual AXIM_To_AXIS_DMA_Interface)::get(this, "", "dma_intf", dma_intf))
            `uvm_fatal("AXIM_To_AXIS_DMA_Monitor", {"Virtual interface must be set for ", get_full_name(), ".dma_intf"});
        if (!uvm_config_db#(AXIM_To_AXIS_DMA_Config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("AXIM_To_AXIS_DMA_Monitor", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        // Wait for both resets to deassert
        wait(dma_intf.axim_rstn === 1'b1);
        wait(dma_intf.axis_rstn === 1'b1);
        fork
            monitor_dma_control();
            monitor_axis_output();
        join
    endtask : run_phase

    //-------------------------------------------------------------------------
    // monitor_dma_control — Detects DMA start commands on AXI-MM clock domain
    //
    // When read_start pulses high (and DUT is not already busy), captures
    // the DMA command parameters (addr, length) and sends to Predictor.
    //-------------------------------------------------------------------------
    virtual task monitor_dma_control();
        AXIM_To_AXIS_DMA_SequenceItem cmd_item;
        forever begin
            @(posedge dma_intf.axim_clk);
            #1;
            if (dma_intf.read_start && !dma_intf.read_busy) begin
                cmd_item = AXIM_To_AXIS_DMA_SequenceItem::type_id::create("cmd_item");
                cmd_item.kind   = AXIM_To_AXIS_DMA_SequenceItem::DMA_CMD;
                cmd_item.addr   = dma_intf.read_addr;
                cmd_item.length = dma_intf.read_length;
                `uvm_info("AXIM_To_AXIS_DMA_Monitor",
                    $sformatf("DMA CMD detected: addr=0x%08X length=%0d", cmd_item.addr, cmd_item.length), UVM_MEDIUM)
                drv_ap.write(cmd_item);
            end
        end
    endtask : monitor_dma_control

    //-------------------------------------------------------------------------
    // monitor_axis_output — Captures AXI-Stream data beats on AXIS clock domain
    //
    // A valid beat is detected when tvalid && tready on the rising edge of
    // axis_clk. Each beat is sent to the ScoreBoard for comparison.
    //-------------------------------------------------------------------------
    virtual task monitor_axis_output();
        AXIM_To_AXIS_DMA_SequenceItem beat_item;
        int unsigned beat_cnt = 0;
        forever begin
            @(posedge dma_intf.axis_clk);
            #1;
            if (dma_intf.tvalid && dma_intf.tready) begin
                beat_item = AXIM_To_AXIS_DMA_SequenceItem::type_id::create("beat_item");
                beat_item.kind       = AXIM_To_AXIS_DMA_SequenceItem::AXIS_BEAT;
                beat_item.data       = dma_intf.tdata;
                beat_item.beat_index = beat_cnt;
                beat_cnt++;
                mon_ap.write(beat_item);
            end
        end
    endtask : monitor_axis_output

endclass : AXIM_To_AXIS_DMA_Monitor
`endif // __AXIM_TO_AXIS_DMA_MONITOR__SVH
