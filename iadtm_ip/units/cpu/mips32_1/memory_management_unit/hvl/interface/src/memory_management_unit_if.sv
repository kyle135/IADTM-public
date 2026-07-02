
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     memory_management_unit_if
// Description:     SystemVerilog interface for the MIPS32 MMU.
//
//   Bundles all DUT ports into one named interface so the UVM testbench can pass
//   a single virtual handle through the config database instead of threading
//   individual wires.
//
//   Two clocking blocks are provided:
//
//     driver_cb  — used by the UVM driver to drive stimulus synchronously.
//                  Inputs to the DUT are driven at the clock edge (#0 skew).
//                  Outputs from the DUT are sampled one step before the edge
//                  (#1step) to avoid hold-time races.
//
//     monitor_cb — used by the UVM monitor to observe all activity.
//                  All signals sampled #1step before the clock edge.
//
//   Modports:
//     driver_mp  — restricts the driver view to clocking-block access.
//     monitor_mp — restricts the monitor view to clocking-block access.
//     dut_mp     — used when connecting the interface to the DUT (all signals
//                  as plain wires, no clocking block).
//
//   Signal groups:
//   ┌────────────────────────────────────┬───────────────────────────────────┐
//   │ Translation request (DUT inputs)   │ Translation result (DUT outputs)  │
//   ├────────────────────────────────────┼───────────────────────────────────┤
//   │ vaddr[31:0]   — virtual address    │ paddr[31:0]   — physical address  │
//   │ vaddr_valid   — request valid      │ paddr_valid   — translation OK    │
//   │ is_store      — 1 = store access   │ tlb_miss      — no matching entry │
//   │ asid[5:0]     — current process ID │ tlb_invalid   — entry V=0         │
//   │                                    │ tlb_modified  — store to D=0 page │
//   ├────────────────────────────────────┴───────────────────────────────────┤
//   │ TLB management (DUT inputs, driven by CP0 / test sequences)            │
//   │ tlb_we            — write-enable pulse                                 │
//   │ tlb_index[4:0]    — entry index to write                               │
//   │ tlb_entry_hi[31:0]— VPN + ASID (CP0.EntryHi format)                   │
//   │ tlb_entry_lo[31:0]— PFN + V/D/G (CP0.EntryLo format)                  │
//   └────────────────────────────────────────────────────────────────────────┘
//---------------------------------------------------------------------------------------
interface memory_management_unit_if
#(  parameter int A = 32   // Address width — must match DUT parameter
)
(   input logic i_clk         // Core clock (driven by testbench)
);

    // Route protocol-assertion failures through the UVM reporting path so they
    // are counted by uvm_report_server (and therefore by any pass/fail gate),
    // not emitted as bare SVA $error/$warning that the verdict logic cannot see.
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    //-----------------------------------------------------------------------------------
    // Signal Declarations
    //-----------------------------------------------------------------------------------
    // Reset (driven through driver_cb by the UVM test). Internal so it can
    // appear as a clocking-block output; if it were an `input` port, modport
    // / clocking-block access from the test would be illegal (XMRE).
    logic         i_rstn;

    // Translation request
    logic [A-1:0] vaddr;
    logic         vaddr_valid;
    logic         is_store;
    logic [  5:0] asid;

    // Translation result
    logic [A-1:0] paddr;
    logic         paddr_valid;
    logic         tlb_miss;
    logic         tlb_invalid;
    logic         tlb_modified;

    // TLB management
    logic         tlb_we;
    logic [  4:0] tlb_index;
    logic [31:0]  tlb_entry_hi;
    logic [31:0]  tlb_entry_lo;
    logic         tlb_re;
    logic         tlb_probe;
    logic [31:0]  tlb_read_entry_hi;
    logic [31:0]  tlb_read_entry_lo;
    logic         tlb_probe_hit;
    logic [  4:0] tlb_probe_index;

    //-----------------------------------------------------------------------------------
    // Driver Clocking Block
    // Drives DUT inputs at the rising edge; samples DUT outputs just before the edge.
    // The MMU translation is combinational, so outputs settle shortly after inputs
    // are driven.  #1step sampling avoids races with the clock edge itself.
    //-----------------------------------------------------------------------------------
    clocking driver_cb @(posedge i_clk);
        default input #1step output #0;
        // Reset (driven by UVM reset_phase in mmu_*_test)
        output i_rstn;
        // Stimulus — driven by the UVM driver
        output vaddr, vaddr_valid, is_store, asid;
        output tlb_we, tlb_index, tlb_entry_hi, tlb_entry_lo, tlb_re, tlb_probe;
        // Response — sampled by the UVM driver after driving inputs
        input  paddr, paddr_valid;
        input  tlb_miss, tlb_invalid, tlb_modified;
        input  tlb_read_entry_hi, tlb_read_entry_lo, tlb_probe_hit, tlb_probe_index;
    endclocking

    //-----------------------------------------------------------------------------------
    // Monitor Clocking Block
    // All signals are inputs (observe only).  Sampled #1step before rising edge.
    //-----------------------------------------------------------------------------------
    clocking monitor_cb @(posedge i_clk);
        default input #1step;
        input vaddr, vaddr_valid, is_store, asid;
        input tlb_we, tlb_index, tlb_entry_hi, tlb_entry_lo, tlb_re, tlb_probe;
        input paddr, paddr_valid;
        input tlb_miss, tlb_invalid, tlb_modified;
        input tlb_read_entry_hi, tlb_read_entry_lo, tlb_probe_hit, tlb_probe_index;
    endclocking

    //-----------------------------------------------------------------------------------
    // Modports
    //-----------------------------------------------------------------------------------
    modport driver_mp  (clocking driver_cb,  input i_clk, i_rstn);
    modport monitor_mp (clocking monitor_cb, input i_clk, i_rstn);

    // Plain wire modport for connecting to the DUT in the testbench top
    modport dut_mp (
        input  i_clk, i_rstn,
        input  vaddr, vaddr_valid, is_store, asid,
        output paddr, paddr_valid, tlb_miss, tlb_invalid, tlb_modified,
        input  tlb_we, tlb_index, tlb_entry_hi, tlb_entry_lo, tlb_re, tlb_probe,
        output tlb_read_entry_hi, tlb_read_entry_lo, tlb_probe_hit, tlb_probe_index
    );

    //-----------------------------------------------------------------------------------
    // Assertions (protocol checks active during simulation)
    //-----------------------------------------------------------------------------------

    // tlb_we should be a single-cycle pulse — two consecutive write-enables to the
    // same index would be unusual and likely a driver bug.
    property p_tlb_we_single_cycle;
        @(posedge i_clk) disable iff (!i_rstn)
        tlb_we |=> !tlb_we;
    endproperty
    a_tlb_we_single_cycle: assert property (p_tlb_we_single_cycle)
        else `uvm_warning("MMU_IF", "tlb_we held for more than one cycle")

    // At most one exception output should be asserted per cycle.
    property p_one_exception;
        @(posedge i_clk) disable iff (!i_rstn)
        $onehot0({tlb_miss, tlb_invalid, tlb_modified});
    endproperty
    a_one_exception: assert property (p_one_exception)
        else `uvm_error("MMU_IF", "multiple exception signals asserted simultaneously")

    // paddr_valid must be 0 whenever an exception is raised.
    property p_no_paddr_on_exception;
        @(posedge i_clk) disable iff (!i_rstn)
        (tlb_miss || tlb_invalid || tlb_modified) |-> !paddr_valid;
    endproperty
    a_no_paddr_on_exception: assert property (p_no_paddr_on_exception)
        else `uvm_error("MMU_IF", "paddr_valid=1 with active exception")

    // Exceptions should only fire when a valid address is presented.
    property p_exception_requires_valid;
        @(posedge i_clk) disable iff (!i_rstn)
        (tlb_miss || tlb_invalid || tlb_modified) |-> vaddr_valid;
    endproperty
    a_exception_requires_valid: assert property (p_exception_requires_valid)
        else `uvm_error("MMU_IF", "exception without vaddr_valid")

endinterface : memory_management_unit_if
