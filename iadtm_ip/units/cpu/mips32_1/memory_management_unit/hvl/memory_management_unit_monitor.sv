
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Name:      memory_management_unit_monitor
// Description:     UVM monitor for the MIPS32 MMU verification agent.
//
//   The monitor is PASSIVE — it never drives signals.  It watches the
//   memory_management_unit_if via the monitor_cb clocking block and publishes
//   one completed memory_management_unit_seq_item on every observable activity
//   cycle.
//
//   Detection rules:
//
//     TLB write  : tlb_we === 1'b1
//                  Captured fields: wr_index, wr_entry_hi, wr_entry_lo.
//                  trans_type set to MMU_TLB_WRITE.
//
//     Translation: vaddr_valid === 1'b1 AND tlb_we === 1'b0
//                  Captured fields: vaddr, is_store, asid (stimulus);
//                  paddr, paddr_valid, tlb_miss, tlb_invalid, tlb_modified (response).
//                  trans_type set to MMU_TRANSLATE.
//
//   Completed items are broadcast on the analysis port ap.  The scoreboard and
//   coverage collector both subscribe to this port.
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
        if (!uvm_config_db #(virtual memory_management_unit_if)::get(
                this, "", "vif", vif))
            `uvm_fatal("CFG",
                "memory_management_unit_monitor: no virtual interface in config_db")
    endfunction

    task run_phase(uvm_phase phase);
        // Wait until out of reset.
        @(posedge vif.i_clk iff vif.i_rst_n === 1'b1);

        forever begin
            @(vif.monitor_cb);

            if (vif.monitor_cb.tlb_we === 1'b1) begin
                // ── TLB write ─────────────────────────────────────────────────
                memory_management_unit_seq_item item;
                item = memory_management_unit_seq_item::type_id::create("mon_item");

                item.trans_type   = MMU_TLB_WRITE;
                item.wr_index     = vif.monitor_cb.tlb_index;
                item.wr_entry_hi  = vif.monitor_cb.tlb_entry_hi;
                item.wr_entry_lo  = vif.monitor_cb.tlb_entry_lo;

                `uvm_info("MMU_MON", item.convert2string(), UVM_HIGH)
                ap.write(item);

            end else if (vif.monitor_cb.vaddr_valid === 1'b1) begin
                // ── Translation request + result ──────────────────────────────
                memory_management_unit_seq_item item;
                item = memory_management_unit_seq_item::type_id::create("mon_item");

                item.trans_type   = MMU_TRANSLATE;
                item.vaddr        = vif.monitor_cb.vaddr;
                item.is_store     = vif.monitor_cb.is_store;
                item.asid         = vif.monitor_cb.asid;
                item.paddr        = vif.monitor_cb.paddr;
                item.paddr_valid  = vif.monitor_cb.paddr_valid;
                item.tlb_miss     = vif.monitor_cb.tlb_miss;
                item.tlb_invalid  = vif.monitor_cb.tlb_invalid;
                item.tlb_modified = vif.monitor_cb.tlb_modified;

                `uvm_info("MMU_MON", item.convert2string(), UVM_HIGH)
                ap.write(item);
            end
        end
    endtask

endclass : memory_management_unit_monitor
