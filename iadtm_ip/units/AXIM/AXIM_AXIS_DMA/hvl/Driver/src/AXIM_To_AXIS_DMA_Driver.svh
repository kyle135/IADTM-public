`ifndef __AXIM_TO_AXIS_DMA_DRIVER__SVH
    `define __AXIM_TO_AXIS_DMA_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  AXIM_To_AXIS_DMA_Driver
// Description:  UVM Driver for AXIM_To_AXIS_DMA testbench.
//               1. Pre-loads AXI slave memory via interface backdoor
//               2. Drives DMA control signals (addr, length, start)
//               3. Waits for DMA completion (read_done)
//               4. Controls AXI-Stream tready for backpressure testing
//-----------------------------------------------------------------------------
class AXIM_To_AXIS_DMA_Driver extends uvm_driver #(AXIM_To_AXIS_DMA_SequenceItem);
    typedef AXIM_To_AXIS_DMA_Driver this_type_t;
    `uvm_component_utils(AXIM_To_AXIS_DMA_Driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual AXIM_To_AXIS_DMA_Interface                       dma_intf;
    AXIM_To_AXIS_DMA_Config                                  dma_cfg;
    uvm_analysis_port #(AXIM_To_AXIS_DMA_SequenceItem)       drv_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AXIM_To_AXIS_DMA_Driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual AXIM_To_AXIS_DMA_Interface)::get(this, "", "dma_intf", dma_intf))
            `uvm_fatal("AXIM_To_AXIS_DMA_Driver", {"Virtual interface must be set for ", get_full_name(), ".dma_intf"})
        if (!uvm_config_db#(AXIM_To_AXIS_DMA_Config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("AXIM_To_AXIS_DMA_Driver", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        // Initialize DMA control to idle
        dma_intf.drive_dma_idle();
        dma_intf.tready = 1'b0;
        // Wait for both resets to deassert
        wait(dma_intf.axim_rstn === 1'b1);
        wait(dma_intf.axis_rstn === 1'b1);
        @(posedge dma_intf.axim_clk);
        drive();
    endtask : run_phase

    //-------------------------------------------------------------------------
    // drive — Main driver loop
    //
    // For each DMA command:
    //   1. Pre-load AXI slave memory with test data via backdoor
    //   2. Set AXI-Stream tready signal
    //   3. Drive DMA control: address + length
    //   4. Pulse read_start
    //   5. Wait for read_busy → read_done handshake
    //   6. Report to analysis port
    //-------------------------------------------------------------------------
    virtual task drive();
        AXIM_To_AXIS_DMA_SequenceItem item;
        forever begin
            seq_item_port.get_next_item(item);

            //── Step 1: Pre-load memory via backdoor ─────────────
            `uvm_info("AXIM_To_AXIS_DMA_Driver",
                $sformatf("Pre-loading %0d words at addr=0x%08X", item.mem_data.size(), item.addr), UVM_MEDIUM)
            dma_intf.preload_memory(item.addr, item.mem_data);

            //── Step 2: Set AXI-Stream tready ────────────────────
            dma_intf.tready = item.axis_tready;

            //── Step 3: Setup DMA address and length ─────────────
            @(posedge dma_intf.axim_clk);
            dma_intf.drive_dma_setup(item.addr, item.length);

            //── Step 4: Assert read_start ────────────────────────
            @(posedge dma_intf.axim_clk);
            dma_intf.drive_dma_start();

            //── Step 5: Wait for DMA busy then done ──────────────
            // Wait for read_busy to assert
            @(posedge dma_intf.axim_clk);
            while (dma_intf.read_busy !== 1'b1) begin
                @(posedge dma_intf.axim_clk);
            end
            // Deassert start
            @(posedge dma_intf.axim_clk);
            dma_intf.read_start = 1'b0;
            // Wait for read_done to assert
            while (dma_intf.read_done !== 1'b1) begin
                @(posedge dma_intf.axim_clk);
            end

            //── Step 6: Allow AXIS pipeline to drain ─────────────
            // Wait extra cycles for FIFO + buffer pipeline latency
            repeat (50) @(posedge dma_intf.axis_clk);

            //── Step 7: Idle ─────────────────────────────────────
            dma_intf.drive_dma_idle();

            `uvm_info("AXIM_To_AXIS_DMA_Driver",
                $sformatf("DMA transfer completed: addr=0x%08X length=%0d", item.addr, item.length), UVM_MEDIUM)

            seq_item_port.item_done();
            drv_ap.write(item);
        end
    endtask : drive

endclass : AXIM_To_AXIS_DMA_Driver
`endif // __AXIM_TO_AXIS_DMA_DRIVER__SVH
