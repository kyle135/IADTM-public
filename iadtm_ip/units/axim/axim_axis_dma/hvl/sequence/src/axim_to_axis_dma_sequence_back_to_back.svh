`ifndef __AXIM_TO_AXIS_DMA_SEQUENCE_BACKTOBACK__SVH
    `define __AXIM_TO_AXIS_DMA_SEQUENCE_BACKTOBACK__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  Back-to-Back DMA Transfer Test Sequence
//               Tests consecutive DMA transfers to verify proper reset and
//               re-initialization of the DMA engine between transfers.
//               - Multiple small bursts at sequential addresses
//               - Burst at same address with different data (overwrite)
//               - Varying burst lengths
//-----------------------------------------------------------------------------

//─── Test 1: Sequential small bursts at different addresses ──────────────
`uvm_info("SEQUENCE", "=== BackToBack: 4 sequential 8-beat bursts ===", UVM_LOW)
for (int t = 0; t < 4; t++) begin
    axim_to_axis_dma_sequence_item item;
    item = axim_to_axis_dma_sequence_item::type_id::create($sformatf("seq_item_%0d", t));
    item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
    start_item(item);
    assert(item.randomize() with {
        addr   == 32'(t * 64);      // Each burst 8 beats × 8 bytes = 64 byte offset
        length == 8'd7;             // 8 beats
        foreach (mem_data[i]) mem_data[i] == {32'(t * 256 + i), 32'hA5A5_0000 + i[31:0]};
    }) else `uvm_error("SEQUENCE", $sformatf("Randomization failed for burst %0d", t))
    finish_item(item);
end

//─── Test 2: Same address with different data (overwrite) ────────────────
`uvm_info("SEQUENCE", "=== BackToBack: Overwrite at addr=0x0000 ===", UVM_LOW)
for (int t = 0; t < 3; t++) begin
    axim_to_axis_dma_sequence_item item;
    item = axim_to_axis_dma_sequence_item::type_id::create($sformatf("overwrite_%0d", t));
    item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
    start_item(item);
    assert(item.randomize() with {
        addr   == 32'h0000_0000;
        length == 8'd3;             // 4 beats
        foreach (mem_data[i]) mem_data[i] == {32'(t * 1000 + i), 32'(t * 2000 + i)};
    }) else `uvm_error("SEQUENCE", $sformatf("Randomization failed for overwrite %0d", t))
    finish_item(item);
end

//─── Test 3: Varying burst lengths ───────────────────────────────────────
`uvm_info("SEQUENCE", "=== BackToBack: Varying lengths (1, 2, 4, 8, 16) ===", UVM_LOW)
begin
    int lengths[] = '{0, 1, 3, 7, 15};   // 1, 2, 4, 8, 16 beats
    for (int t = 0; t < 5; t++) begin
        axim_to_axis_dma_sequence_item item;
        item = axim_to_axis_dma_sequence_item::type_id::create($sformatf("varlen_%0d", t));
        item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
        start_item(item);
        assert(item.randomize() with {
            addr   == 32'h0000_1000;
            length == lengths[t];
            foreach (mem_data[i]) mem_data[i] == {32'hBB00_0000 + t[31:0], 32'(i)};
        }) else `uvm_error("SEQUENCE", $sformatf("Randomization failed for varlen %0d", t))
        finish_item(item);
    end
end

`endif // __AXIM_TO_AXIS_DMA_SEQUENCE_BACKTOBACK__SVH
