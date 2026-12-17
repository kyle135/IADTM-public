//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Class Name:      memory_management_unit_monitor
// Description:     UVM monitor for the MIPS32 MMU verification agent.
//
//   Passive: it samples memory_management_unit_if through monitor_cb and publishes
//   one item for each activity cycle:
//     tlb_wcheck  → MMU_TLB_WRITE (the entry, and the DUT's write check tlb_wdup;
//                   the driver writes in the next cycle only when tlb_wdup was 0)
//     vaddr_valid → MMU_TRANSLATE (request and result)
//     tlb_re      → MMU_TLB_READ  (index and the four readback words)
//     tlb_probe   → MMU_TLB_PROBE (key and result)
//---------------------------------------------------------------------------------------
class memory_management_unit_monitor extends uvm_monitor;

    `uvm_component_utils(memory_management_unit_monitor)

    uvm_analysis_port #(memory_management_unit_seq_item) ap;
    virtual memory_management_unit_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db #(virtual memory_management_unit_if)::get(this, "", "vif", vif))
            `uvm_fatal("CFG", "memory_management_unit_monitor: no virtual interface in config_db")
    endfunction

    task run_phase(uvm_phase phase);
        @(posedge vif.i_clk iff vif.i_rst_n === 1'b1);
        forever begin
            memory_management_unit_seq_item item;
            @(vif.monitor_cb);
            item = null;
            if (vif.monitor_cb.tlb_wcheck === 1'b1) begin
                item = memory_management_unit_seq_item::type_id::create("mon_item");
                item.trans_type   = MMU_TLB_WRITE;
                item.wr_index     = vif.monitor_cb.tlb_index;
                item.wr_entry_hi  = vif.monitor_cb.tlb_entry_hi;
                item.wr_entry_lo0 = vif.monitor_cb.tlb_entry_lo0;
                item.wr_entry_lo1 = vif.monitor_cb.tlb_entry_lo1;
                item.wr_page_mask = vif.monitor_cb.tlb_page_mask;
                item.wdup         = vif.monitor_cb.tlb_wdup;
            end else if (vif.monitor_cb.vaddr_valid === 1'b1) begin
                item = memory_management_unit_seq_item::type_id::create("mon_item");
                item.trans_type      = MMU_TRANSLATE;
                item.vaddr           = vif.monitor_cb.vaddr;
                item.is_store        = vif.monitor_cb.is_store;
                item.asid            = vif.monitor_cb.asid;
                item.paddr           = vif.monitor_cb.paddr;
                item.paddr_valid     = vif.monitor_cb.paddr_valid;
                item.paddr_cacheable = vif.monitor_cb.paddr_cacheable;
                item.tlb_miss        = vif.monitor_cb.tlb_miss;
                item.tlb_invalid     = vif.monitor_cb.tlb_invalid;
                item.tlb_modified    = vif.monitor_cb.tlb_modified;
            end else if (vif.monitor_cb.tlb_re === 1'b1) begin
                item = memory_management_unit_seq_item::type_id::create("mon_item");
                item.trans_type   = MMU_TLB_READ;
                item.wr_index     = vif.monitor_cb.tlb_index;
                item.rd_entry_hi  = vif.monitor_cb.tlb_read_entry_hi;
                item.rd_entry_lo0 = vif.monitor_cb.tlb_read_entry_lo0;
                item.rd_entry_lo1 = vif.monitor_cb.tlb_read_entry_lo1;
                item.rd_page_mask = vif.monitor_cb.tlb_read_page_mask;
            end else if (vif.monitor_cb.tlb_probe === 1'b1) begin
                item = memory_management_unit_seq_item::type_id::create("mon_item");
                item.trans_type  = MMU_TLB_PROBE;
                item.wr_entry_hi = vif.monitor_cb.tlb_entry_hi;
                item.probe_hit   = vif.monitor_cb.tlb_probe_hit;
                item.probe_index = vif.monitor_cb.tlb_probe_index;
            end
            if (item != null) begin
                `uvm_info("MMU_MON", item.convert2string(), UVM_HIGH)
                ap.write(item);
            end
        end
    endtask

endclass : memory_management_unit_monitor
