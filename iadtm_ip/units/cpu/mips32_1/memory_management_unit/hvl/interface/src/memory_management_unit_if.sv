//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     memory_management_unit_if
// Description:     SystemVerilog interface for the MIPS32 MMU (4KEc-format TLB,
//                  FEAT-051 step 3).
//
//   Bundles the DUT ports into one interface so the UVM bench passes a single
//   virtual handle through the config database. The driver drives the nets directly;
//   monitor_cb samples everything #1step before the clock edge.
//
//   Signal groups:
//     Translation request  vaddr, vaddr_valid, is_store, asid[7:0]
//     Translation result   paddr, paddr_valid, paddr_cacheable, tlb_miss,
//                          tlb_invalid, tlb_modified
//     TLB entry (CP0)      tlb_index, tlb_entry_hi, tlb_entry_lo0, tlb_entry_lo1,
//                          tlb_page_mask
//     Write                tlb_wcheck (bench only: the entry is presented for the
//                          write check), tlb_wdup (DUT: it would make two entries
//                          match), tlb_we (written when tlb_wdup was 0, as the
//                          pipeline does)
//     TLBR                 tlb_re → tlb_read_entry_hi/lo0/lo1, tlb_read_page_mask
//     TLBP                 tlb_probe (key: tlb_entry_hi) → tlb_probe_hit/index
//---------------------------------------------------------------------------------------
interface memory_management_unit_if
#(  parameter int A = 32   // Address width — must match DUT parameter
)
(   input logic i_clk      // Core clock (driven by testbench)
);

    // Protocol-assertion failures go through UVM reporting so the verdict counts them
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    logic         i_rst_n;

    // Translation request
    logic [A-1:0] vaddr;
    logic         vaddr_valid;
    logic         is_store;
    logic [  7:0] asid;

    // Translation result
    logic [A-1:0] paddr;
    logic         paddr_valid;
    logic         paddr_cacheable;
    logic         tlb_miss;
    logic         tlb_invalid;
    logic         tlb_modified;

    // TLB management
    logic         tlb_wcheck;
    logic         tlb_wdup;
    logic         tlb_we;
    logic [  4:0] tlb_index;
    logic [31:0]  tlb_entry_hi;
    logic [31:0]  tlb_entry_lo0;
    logic [31:0]  tlb_entry_lo1;
    logic [31:0]  tlb_page_mask;
    logic         tlb_re;
    logic         tlb_probe;
    logic [31:0]  tlb_read_entry_hi;
    logic [31:0]  tlb_read_entry_lo0;
    logic [31:0]  tlb_read_entry_lo1;
    logic [31:0]  tlb_read_page_mask;
    logic         tlb_probe_hit;
    logic [  4:0] tlb_probe_index;

    clocking monitor_cb @(posedge i_clk);
        default input #1step;
        input vaddr, vaddr_valid, is_store, asid;
        input paddr, paddr_valid, paddr_cacheable, tlb_miss, tlb_invalid, tlb_modified;
        input tlb_wcheck, tlb_wdup, tlb_we, tlb_index;
        input tlb_entry_hi, tlb_entry_lo0, tlb_entry_lo1, tlb_page_mask;
        input tlb_re, tlb_probe;
        input tlb_read_entry_hi, tlb_read_entry_lo0, tlb_read_entry_lo1, tlb_read_page_mask;
        input tlb_probe_hit, tlb_probe_index;
    endclocking

    modport monitor_mp (clocking monitor_cb, input i_clk, i_rst_n);

    //-----------------------------------------------------------------------------------
    // Protocol assertions
    //-----------------------------------------------------------------------------------
    property p_tlb_we_single_cycle;
        @(posedge i_clk) disable iff (!i_rst_n)
        tlb_we |=> !tlb_we;
    endproperty
    a_tlb_we_single_cycle: assert property (p_tlb_we_single_cycle)
        else `uvm_warning("MMU_IF", "tlb_we held for more than one cycle")

    // The pipeline never writes an entry the write check refused (Machine Check)
    property p_no_write_on_dup;
        @(posedge i_clk) disable iff (!i_rst_n)
        tlb_we |-> !tlb_wdup;
    endproperty
    a_no_write_on_dup: assert property (p_no_write_on_dup)
        else `uvm_error("MMU_IF", "tlb_we with tlb_wdup: the write would make two entries match")

    property p_one_exception;
        @(posedge i_clk) disable iff (!i_rst_n)
        $onehot0({tlb_miss, tlb_invalid, tlb_modified});
    endproperty
    a_one_exception: assert property (p_one_exception)
        else `uvm_error("MMU_IF", "multiple exception signals asserted simultaneously")

    property p_no_paddr_on_exception;
        @(posedge i_clk) disable iff (!i_rst_n)
        (tlb_miss || tlb_invalid || tlb_modified) |-> !paddr_valid;
    endproperty
    a_no_paddr_on_exception: assert property (p_no_paddr_on_exception)
        else `uvm_error("MMU_IF", "paddr_valid=1 with active exception")

    property p_exception_requires_valid;
        @(posedge i_clk) disable iff (!i_rst_n)
        (tlb_miss || tlb_invalid || tlb_modified) |-> vaddr_valid;
    endproperty
    a_exception_requires_valid: assert property (p_exception_requires_valid)
        else `uvm_error("MMU_IF", "exception without vaddr_valid")

endinterface : memory_management_unit_if
