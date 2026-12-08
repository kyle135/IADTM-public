`ifndef __AXIM_AXIS_DMA_MONITOR__SVH
    `define __AXIM_AXIS_DMA_MONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_axis_dma_monitor
// Description:  UVM Monitor for axim_axis_dma testbench.
//               Operates in two clock domains:
//               1. AXI-MM domain: Detects DMA start commands → drv_ap (to Predictor)
//               2. AXI-Stream domain: Captures output data beats → mon_ap (to ScoreBoard)
//               Ordering: drv_ap fires before mon_ap due to pipeline latency.
//-----------------------------------------------------------------------------
class axim_axis_dma_monitor extends uvm_monitor;
    typedef axim_axis_dma_monitor this_type_t;
    `uvm_component_utils(axim_axis_dma_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual axim_axis_dma_interface                       dma_intf;
    axim_axis_dma_config                                  dma_cfg;
    uvm_analysis_port #(axim_axis_dma_sequence_item)       drv_ap;
    uvm_analysis_port #(axim_axis_dma_sequence_item)       mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "axim_axis_dma_monitor", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
        mon_ap = new("mon_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual axim_axis_dma_interface)::get(this, "", "dma_intf", dma_intf))
            `uvm_fatal("axim_axis_dma_monitor", {"Virtual interface must be set for ", get_full_name(), ".dma_intf"});
        if (!uvm_config_db#(axim_axis_dma_config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("axim_axis_dma_monitor", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        // Wait for both resets to deassert
        wait(dma_intf.axim_rst_n === 1'b1);
        wait(dma_intf.axis_rst_n === 1'b1);
        fork
            monitor_dma_control();
            monitor_axis_output();
        join
    endtask : run_phase

    //-------------------------------------------------------------------------
    // monitor_dma_control — Detects DMA start commands on AXI-MM clock domain
    //
    // A command is taken when read_busy rises: the DUT has accepted read_start,
    // and the driver holds addr and length until the transfer is done. Testing
    // read_start && !read_busy instead raced the driver, which raises read_start
    // with a blocking assignment just after a clock edge: Verilator let the DUT
    // take it at that same edge, so read_busy was already high 1 ns later and no
    // command ever reached the Predictor.
    //-------------------------------------------------------------------------
    virtual task monitor_dma_control();
        axim_axis_dma_sequence_item cmd_item;
        logic busy_q = 1'b0;
        forever begin
            @(posedge dma_intf.axim_clk);
            #1;
            if (dma_intf.read_busy === 1'b1 && busy_q !== 1'b1) begin
                cmd_item = axim_axis_dma_sequence_item::type_id::create("cmd_item");
                cmd_item.kind   = axim_axis_dma_sequence_item::DMA_CMD;
                cmd_item.addr   = dma_intf.read_addr;
                cmd_item.length = dma_intf.read_length;
                `uvm_info("axim_axis_dma_monitor",
                    $sformatf("DMA CMD detected: addr=0x%08X length=%0d", cmd_item.addr, cmd_item.length), UVM_MEDIUM)
                drv_ap.write(cmd_item);
            end
            busy_q = dma_intf.read_busy;
        end
    endtask : monitor_dma_control

    //-------------------------------------------------------------------------
    // monitor_axis_output — Captures AXI-Stream data beats on AXIS clock domain
    //
    // A valid beat is detected when tvalid && tready on the rising edge of
    // axis_clk. Each beat is sent to the ScoreBoard for comparison.
    //-------------------------------------------------------------------------
    virtual task monitor_axis_output();
        axim_axis_dma_sequence_item beat_item;
        int unsigned beat_cnt = 0;
        forever begin
            @(posedge dma_intf.axis_clk);
            #1;
            if (dma_intf.tvalid && dma_intf.tready) begin
                beat_item = axim_axis_dma_sequence_item::type_id::create("beat_item");
                beat_item.kind       = axim_axis_dma_sequence_item::AXIS_BEAT;
                beat_item.data       = dma_intf.tdata;
                beat_item.beat_index = beat_cnt;
                beat_cnt++;
                mon_ap.write(beat_item);
            end
        end
    endtask : monitor_axis_output

endclass : axim_axis_dma_monitor
`endif // __AXIM_AXIS_DMA_MONITOR__SVH
