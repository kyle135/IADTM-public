`ifndef __AXIM_TO_AXIS_DMA_SEQUENCE_SINGLEBURST__SVH
    `define __AXIM_TO_AXIS_DMA_SEQUENCE_SINGLEBURST__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  Single Burst DMA Test Sequence
//               Tests basic DMA read functionality with known data patterns.
//               - Small burst (4 beats) at address 0
//               - Medium burst (16 beats) at non-zero address
//               - Full burst (256 beats) at address 0
//               - Incrementing data pattern
//               - Alternating data pattern (0xAA/0x55)
//-----------------------------------------------------------------------------

//─── Test 1: Small burst at address 0 ────────────────────────────────────
`uvm_info("SEQUENCE", "=== SingleBurst: 4-beat burst at addr=0x0000 ===", UVM_LOW)
begin
    axim_to_axis_dma_sequence_item item;
    item = axim_to_axis_dma_sequence_item::type_id::create("item");
    item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
    start_item(item);
    assert(item.randomize() with {
        addr   == 32'h0000_0000;
        length == 8'd3;     // 4 beats
        foreach (mem_data[i]) mem_data[i] == {32'hDEAD_0000 + i[31:0], 32'hBEEF_0000 + i[31:0]};
    }) else `uvm_error("SEQUENCE", "Randomization failed for small burst")
    finish_item(item);
end

//─── Test 2: Medium burst at non-zero aligned address ────────────────────
`uvm_info("SEQUENCE", "=== SingleBurst: 16-beat burst at addr=0x0100 ===", UVM_LOW)
begin
    axim_to_axis_dma_sequence_item item;
    item = axim_to_axis_dma_sequence_item::type_id::create("item");
    item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
    start_item(item);
    assert(item.randomize() with {
        addr   == 32'h0000_0100;
        length == 8'd15;    // 16 beats
        foreach (mem_data[i]) mem_data[i] == 64'hCAFE_BABE_0000_0000 + i;
    }) else `uvm_error("SEQUENCE", "Randomization failed for medium burst")
    finish_item(item);
end

//─── Test 3: Full 256-beat burst ─────────────────────────────────────────
`uvm_info("SEQUENCE", "=== SingleBurst: 256-beat burst at addr=0x0000 ===", UVM_LOW)
begin
    axim_to_axis_dma_sequence_item item;
    item = axim_to_axis_dma_sequence_item::type_id::create("item");
    item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
    start_item(item);
    assert(item.randomize() with {
        addr   == 32'h0000_0000;
        length == 8'd255;   // 256 beats
        foreach (mem_data[i]) mem_data[i] == {32'(i), 32'(~i)};
    }) else `uvm_error("SEQUENCE", "Randomization failed for full burst")
    finish_item(item);
end

//─── Test 4: Alternating data pattern burst ──────────────────────────────
`uvm_info("SEQUENCE", "=== SingleBurst: 8-beat with alternating pattern ===", UVM_LOW)
begin
    axim_to_axis_dma_sequence_item item;
    item = axim_to_axis_dma_sequence_item::type_id::create("item");
    item.kind = axim_to_axis_dma_sequence_item::DMA_CMD;
    start_item(item);
    assert(item.randomize() with {
        addr   == 32'h0000_0200;
        length == 8'd7;     // 8 beats
        foreach (mem_data[i])
            mem_data[i] == (i % 2 == 0) ? 64'hAAAA_AAAA_AAAA_AAAA : 64'h5555_5555_5555_5555;
    }) else `uvm_error("SEQUENCE", "Randomization failed for alternating pattern")
    finish_item(item);
end

`endif // __AXIM_TO_AXIS_DMA_SEQUENCE_SINGLEBURST__SVH
