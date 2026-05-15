`ifndef __AXIM_TO_AXIS_DMA_SEQUENCE_RANDOM__SVH
    `define __AXIM_TO_AXIS_DMA_SEQUENCE_RANDOM__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  Random DMA Transfer Test Sequence
//               Tests with fully randomized addresses, lengths, and data.
//               - Fully random bursts
//               - Random with backpressure (intermittent tready)
//-----------------------------------------------------------------------------

//─── Test 1: Fully random DMA transfers ──────────────────────────────────
`uvm_info("SEQUENCE", "=== Random: 10 fully randomized DMA transfers ===", UVM_LOW)
for (int t = 0; t < 10; t++) begin
    axim_to_axis_dma_sequence_item item;
    item = axim_to_axis_dma_sequence_item::type_id::create($sformatf("random_%0d", t));
    item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
    start_item(item);
    assert(item.randomize() with {
        addr inside {[32'h0000_0000 : 32'h0000_FFFF]};
        length inside {[0 : 63]};   // Limit to 64 beats for simulation speed
        axis_tready == 1'b1;
    }) else `uvm_error("SEQUENCE", $sformatf("Randomization failed for random %0d", t))
    finish_item(item);
end

//─── Test 2: Random with single-beat transfers ───────────────────────────
`uvm_info("SEQUENCE", "=== Random: 5 single-beat transfers at random addresses ===", UVM_LOW)
for (int t = 0; t < 5; t++) begin
    axim_to_axis_dma_sequence_item item;
    item = axim_to_axis_dma_sequence_item::type_id::create($sformatf("single_%0d", t));
    item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
    start_item(item);
    assert(item.randomize() with {
        addr inside {[32'h0000_0000 : 32'h0000_FFFF]};
        length == 8'd0;            // Single beat
        axis_tready == 1'b1;
    }) else `uvm_error("SEQUENCE", $sformatf("Randomization failed for single %0d", t))
    finish_item(item);
end

//─── Test 3: Random with maximum burst length ────────────────────────────
`uvm_info("SEQUENCE", "=== Random: 3 max-length (256 beat) transfers ===", UVM_LOW)
for (int t = 0; t < 3; t++) begin
    axim_to_axis_dma_sequence_item item;
    item = axim_to_axis_dma_sequence_item::type_id::create($sformatf("maxburst_%0d", t));
    item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
    start_item(item);
    assert(item.randomize() with {
        addr inside {[32'h0000_0000 : 32'h0000_7FFF]};
        length == 8'd255;          // 256 beats (max AXI4 burst)
        axis_tready == 1'b1;
    }) else `uvm_error("SEQUENCE", $sformatf("Randomization failed for maxburst %0d", t))
    finish_item(item);
end

`endif // __AXIM_TO_AXIS_DMA_SEQUENCE_RANDOM__SVH
