
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Name:      memory_management_unit_driver
// Description:     UVM driver for the MIPS32 MMU verification agent.
//
//   The driver receives memory_management_unit_seq_items from the sequencer and
//   drives DUT input nets directly on clock edges.
//
//   Two transaction types are handled:
//
//     MMU_TLB_WRITE
//       Cycle 0: assert tlb_we, drive tlb_index / tlb_entry_hi / tlb_entry_lo.
//                vaddr_valid is held low so no translation is requested.
//       Cycle 1: deassert tlb_we (one-cycle pulse per interface assertion).
//
//     MMU_TRANSLATE
//       Cycle 0: drive vaddr / vaddr_valid / is_store / asid.
//                tlb_we is held low.
//                The MMU translation is fully combinational, so DUT outputs
//                settle within the same clock cycle.
//       Capture: paddr / paddr_valid / tlb_miss / tlb_invalid / tlb_modified
//                are sampled at the end of cycle 0.
//       Cycle 1: idle — deassert vaddr_valid for one cycle between back-to-back
//                transactions.
//
//   Direct net drives are used to avoid hidden clocking-block output drivers
//   when this interface is reused in passive-observer contexts.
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
        if (!uvm_config_db #(virtual memory_management_unit_if)::get(
                this, "", "vif", vif))
            `uvm_fatal("CFG",
                "memory_management_unit_driver: no virtual interface in config_db")
    endfunction

    task run_phase(uvm_phase phase);
        // De-assert all driven signals while reset is active.
        idle_outputs();

        // Wait for reset release.
        @(posedge vif.i_clk iff vif.i_rst_n === 1'b1);
        @(posedge vif.i_clk);

        forever begin
            memory_management_unit_seq_item item;
            seq_item_port.get_next_item(item);
            drive(item);
            seq_item_port.item_done();
        end
    endtask

    // ── Drive one transaction ─────────────────────────────────────────────────

    task drive(memory_management_unit_seq_item item);
        if (item.trans_type == MMU_TLB_WRITE)
            drive_tlb_write(item);
        else
            drive_translate(item);
    endtask

    // Write one TLB entry: one-cycle pulse on tlb_we.
    task drive_tlb_write(memory_management_unit_seq_item item);
        // Cycle 0: assert write
        vif.tlb_we        <= 1'b1;
        vif.tlb_index     <= item.wr_index;
        vif.tlb_entry_hi  <= item.wr_entry_hi;
        vif.tlb_entry_lo  <= item.wr_entry_lo;
        vif.vaddr_valid   <= 1'b0;
        vif.vaddr         <= '0;
        vif.is_store      <= 1'b0;
        vif.asid          <= '0;
        @(posedge vif.i_clk);

        // Cycle 1: deassert
        vif.tlb_we <= 1'b0;
        @(posedge vif.i_clk);
    endtask

    // Present a virtual address and capture the combinational result.
    task drive_translate(memory_management_unit_seq_item item);
        // Cycle 0: drive request
        vif.vaddr_valid   <= 1'b1;
        vif.vaddr         <= item.vaddr;
        vif.is_store      <= item.is_store;
        vif.asid          <= item.asid;
        vif.tlb_we        <= 1'b0;
        vif.tlb_index     <= '0;
        vif.tlb_entry_hi  <= '0;
        vif.tlb_entry_lo  <= '0;
        @(posedge vif.i_clk);

        // Capture result (outputs settled combinationally before this edge).
        item.paddr        = vif.paddr;
        item.paddr_valid  = vif.paddr_valid;
        item.tlb_miss     = vif.tlb_miss;
        item.tlb_invalid  = vif.tlb_invalid;
        item.tlb_modified = vif.tlb_modified;

        // Cycle 1: idle
        vif.vaddr_valid <= 1'b0;
        @(posedge vif.i_clk);
    endtask

    // ── Helper: put all outputs in their safe idle state ─────────────────────

    task idle_outputs();
        vif.vaddr_valid   <= 1'b0;
        vif.vaddr         <= '0;
        vif.is_store      <= 1'b0;
        vif.asid          <= '0;
        vif.tlb_we        <= 1'b0;
        vif.tlb_index     <= '0;
        vif.tlb_entry_hi  <= '0;
        vif.tlb_entry_lo  <= '0;
    endtask

endclass : memory_management_unit_driver
