//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Name:      memory_management_unit_driver
// Description:     Drives MMU transactions onto memory_management_unit_if.
//
//   MMU_TLB_WRITE  cycle 1: the entry and tlb_wcheck (the write check sees it);
//                  cycle 2: tlb_we = !tlb_wdup, as the pipeline gates the write on
//                  the Machine Check; then a quiet cycle.
//   MMU_TRANSLATE  one cycle with vaddr_valid, then a quiet cycle.
//   MMU_TLB_READ   one cycle with tlb_re at wr_index, then a quiet cycle.
//   MMU_TLB_PROBE  one cycle with tlb_probe and wr_entry_hi, then a quiet cycle.
//   Responses are sampled by the monitor; the driver fills the item for sequences.
//---------------------------------------------------------------------------------------
class memory_management_unit_driver
    extends uvm_driver #(memory_management_unit_seq_item);

    `uvm_component_utils(memory_management_unit_driver)

    virtual memory_management_unit_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual memory_management_unit_if)::get(this, "", "vif", vif))
            `uvm_fatal("CFG", "memory_management_unit_driver: no virtual interface in config_db")
    endfunction

    task run_phase(uvm_phase phase);
        idle_outputs();
        @(posedge vif.i_clk iff vif.i_rst_n === 1'b1);
        @(posedge vif.i_clk);
        forever begin
            memory_management_unit_seq_item item;
            seq_item_port.get_next_item(item);
            case (item.trans_type)
                MMU_TLB_WRITE: drive_tlb_write(item);
                MMU_TLB_READ:  drive_tlb_read(item);
                MMU_TLB_PROBE: drive_tlb_probe(item);
                default:       drive_translate(item);
            endcase
            seq_item_port.item_done();
        end
    endtask

    task drive_tlb_write(memory_management_unit_seq_item item);
        idle_outputs();
        vif.tlb_wcheck    <= 1'b1;
        vif.tlb_index     <= item.wr_index;
        vif.tlb_entry_hi  <= item.wr_entry_hi;
        vif.tlb_entry_lo0 <= item.wr_entry_lo0;
        vif.tlb_entry_lo1 <= item.wr_entry_lo1;
        vif.tlb_page_mask <= item.wr_page_mask;
        @(posedge vif.i_clk);
        #1 item.wdup = vif.tlb_wdup;
        vif.tlb_wcheck <= 1'b0;
        vif.tlb_we     <= !item.wdup;
        @(posedge vif.i_clk);
        vif.tlb_we <= 1'b0;
        @(posedge vif.i_clk);
    endtask

    task drive_translate(memory_management_unit_seq_item item);
        idle_outputs();
        vif.vaddr_valid <= 1'b1;
        vif.vaddr       <= item.vaddr;
        vif.is_store    <= item.is_store;
        vif.asid        <= item.asid;
        @(posedge vif.i_clk);
        #1;
        item.paddr           = vif.paddr;
        item.paddr_valid     = vif.paddr_valid;
        item.paddr_cacheable = vif.paddr_cacheable;
        item.tlb_miss        = vif.tlb_miss;
        item.tlb_invalid     = vif.tlb_invalid;
        item.tlb_modified    = vif.tlb_modified;
        vif.vaddr_valid <= 1'b0;
        @(posedge vif.i_clk);
    endtask

    task drive_tlb_read(memory_management_unit_seq_item item);
        idle_outputs();
        vif.tlb_re    <= 1'b1;
        vif.tlb_index <= item.wr_index;
        @(posedge vif.i_clk);
        #1;
        item.rd_entry_hi  = vif.tlb_read_entry_hi;
        item.rd_entry_lo0 = vif.tlb_read_entry_lo0;
        item.rd_entry_lo1 = vif.tlb_read_entry_lo1;
        item.rd_page_mask = vif.tlb_read_page_mask;
        vif.tlb_re <= 1'b0;
        @(posedge vif.i_clk);
    endtask

    task drive_tlb_probe(memory_management_unit_seq_item item);
        idle_outputs();
        vif.tlb_probe    <= 1'b1;
        vif.tlb_entry_hi <= item.wr_entry_hi;
        @(posedge vif.i_clk);
        #1;
        item.probe_hit   = vif.tlb_probe_hit;
        item.probe_index = vif.tlb_probe_index;
        vif.tlb_probe <= 1'b0;
        @(posedge vif.i_clk);
    endtask

    task idle_outputs();
        vif.vaddr_valid   <= 1'b0;
        vif.vaddr         <= '0;
        vif.is_store      <= 1'b0;
        vif.asid          <= '0;
        vif.tlb_wcheck    <= 1'b0;
        vif.tlb_we        <= 1'b0;
        vif.tlb_re        <= 1'b0;
        vif.tlb_probe     <= 1'b0;
        vif.tlb_index     <= '0;
        vif.tlb_entry_hi  <= '0;
        vif.tlb_entry_lo0 <= '0;
        vif.tlb_entry_lo1 <= '0;
        vif.tlb_page_mask <= '0;
    endtask

endclass : memory_management_unit_driver
