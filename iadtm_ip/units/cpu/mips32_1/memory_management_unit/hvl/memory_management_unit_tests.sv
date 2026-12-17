
//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Class Names:     mmu_base_test, mmu_tlb_load_test, mmu_kseg_test,
//                  mmu_tlb_miss_test, mmu_tlb_invalid_test,
//                  mmu_tlb_modified_test, mmu_random_test
// Description:     UVM test classes for the MIPS32 MMU testbench.
//
//   Test hierarchy:
//
//     mmu_base_test          — boilerplate: creates env, drives reset, calls
//                              run_test(); concrete tests override run_test().
//       mmu_tlb_load_test    — fills TLB, verifies each entry translates.
//       mmu_kseg_test        — exercises kseg0/kseg1 direct-mapped paths.
//       mmu_tlb_miss_test    — drives TLB-mapped addresses with empty TLB.
//       mmu_tlb_invalid_test — loads V=0 entries, verifies tlb_invalid.
//       mmu_tlb_modified_test— loads D=0 entries, verifies tlb_modified.
//       mmu_random_test      — fully randomized stimulus; catches corner cases.
//
//   Select at run time via: +UVM_TESTNAME=<class_name>
//---------------------------------------------------------------------------------------

// ─────────────────────────────────────────────────────────────────────────────
// mmu_base_test — base class for all MMU tests.
//
// Provides:
//   build_phase: create the environment.
//   run_phase:   get virtual interface, drive reset, call run_test(), drain.
//   run_test():  virtual task overridden by concrete sub-classes.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_base_test extends uvm_test;

    `uvm_component_utils(mmu_base_test)

    memory_management_unit_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = memory_management_unit_env::type_id::create("env", this);
    endfunction

    task run_phase(uvm_phase phase);
        virtual memory_management_unit_if vif;
        phase.raise_objection(this);

        if (!uvm_config_db #(virtual memory_management_unit_if)::get(
                this, "", "vif", vif))
            `uvm_fatal("CFG", "mmu_base_test: no virtual interface found in config_db")

        // ── Reset sequence ────────────────────────────────────────────────────
        vif.i_rst_n        <= 1'b0;
        vif.vaddr_valid   <= 1'b0;
        vif.tlb_we        <= 1'b0;
        repeat (4) @(posedge vif.i_clk);
        vif.i_rst_n <= 1'b1;
        repeat (2) @(posedge vif.i_clk);

        // ── Sub-class test body ───────────────────────────────────────────────
        run_test(phase);

        // Drain: a few idle cycles after the test body.
        repeat (8) @(posedge vif.i_clk);
        phase.drop_objection(this);
    endtask

    // Override in sub-classes to define the test body.
    virtual task run_test(uvm_phase phase);
    endtask

endclass : mmu_base_test


// ─────────────────────────────────────────────────────────────────────────────
// mmu_tlb_load_test
//
// Fills all 16 TLB entries with valid entries and then translates each one.
// Scoreboard expects: 16 hits, 0 misses.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_tlb_load_test extends mmu_base_test;

    `uvm_component_utils(mmu_tlb_load_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        mmu_tlb_load_seq seq = mmu_tlb_load_seq::type_id::create("seq");
        `uvm_info("TEST", "=== mmu_tlb_load_test ===", UVM_LOW)
        seq.start(env.mmu_agt.sequencer);
    endtask

endclass : mmu_tlb_load_test


// ─────────────────────────────────────────────────────────────────────────────
// mmu_kseg_test
//
// Drives kseg0 and kseg1 virtual addresses through the MMU.
// TLB is left empty; these regions bypass the TLB entirely.
// Scoreboard expects: paddr_valid=1, no exceptions on all transactions.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_kseg_test extends mmu_base_test;

    `uvm_component_utils(mmu_kseg_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        mmu_kseg_translate_seq seq = mmu_kseg_translate_seq::type_id::create("seq");
        `uvm_info("TEST", "=== mmu_kseg_test ===", UVM_LOW)
        seq.start(env.mmu_agt.sequencer);
    endtask

endclass : mmu_kseg_test


// ─────────────────────────────────────────────────────────────────────────────
// mmu_tlb_miss_test
//
// Drives TLB-mapped virtual addresses against an empty TLB.
// Every translation must produce tlb_miss=1.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_tlb_miss_test extends mmu_base_test;

    `uvm_component_utils(mmu_tlb_miss_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        mmu_tlb_miss_seq seq = mmu_tlb_miss_seq::type_id::create("seq");
        `uvm_info("TEST", "=== mmu_tlb_miss_test ===", UVM_LOW)
        seq.start(env.mmu_agt.sequencer);
    endtask

endclass : mmu_tlb_miss_test


// ─────────────────────────────────────────────────────────────────────────────
// mmu_tlb_invalid_test
//
// Loads V=0 entries into the TLB then translates each.
// Every translation must produce tlb_invalid=1.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_tlb_invalid_test extends mmu_base_test;

    `uvm_component_utils(mmu_tlb_invalid_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        mmu_tlb_invalid_seq seq = mmu_tlb_invalid_seq::type_id::create("seq");
        `uvm_info("TEST", "=== mmu_tlb_invalid_test ===", UVM_LOW)
        seq.start(env.mmu_agt.sequencer);
    endtask

endclass : mmu_tlb_invalid_test


// ─────────────────────────────────────────────────────────────────────────────
// mmu_tlb_modified_test
//
// Loads D=0 (clean) entries then issues stores to them.
// Stores must produce tlb_modified=1; subsequent loads must succeed.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_tlb_modified_test extends mmu_base_test;

    `uvm_component_utils(mmu_tlb_modified_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        mmu_tlb_modified_seq seq = mmu_tlb_modified_seq::type_id::create("seq");
        `uvm_info("TEST", "=== mmu_tlb_modified_test ===", UVM_LOW)
        seq.start(env.mmu_agt.sequencer);
    endtask

endclass : mmu_tlb_modified_test


// ─────────────────────────────────────────────────────────────────────────────
// mmu_random_test
//
// Fully randomized stimulus: 30% TLB writes, 70% translates.
// Tests general correctness and exercises corner cases not covered by directed
// tests (e.g., global entries, ASID aliasing, back-to-back writes).
// ─────────────────────────────────────────────────────────────────────────────
class mmu_random_test extends mmu_base_test;

    `uvm_component_utils(mmu_random_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        mmu_random_seq seq = mmu_random_seq::type_id::create("seq");
        `uvm_info("TEST", "=== mmu_random_test ===", UVM_LOW)
        seq.start(env.mmu_agt.sequencer);
    endtask

endclass : mmu_random_test

//---------------------------------------------------------------------------------------
// 4KEc TLB (FEAT-051 step 3)
//---------------------------------------------------------------------------------------
class mmu_page_size_test extends mmu_base_test;
    `uvm_component_utils(mmu_page_size_test)
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
    task run_test(uvm_phase phase);
        mmu_page_size_seq seq = mmu_page_size_seq::type_id::create("seq");
        seq.start(env.mmu_agt.sequencer);
    endtask
endclass : mmu_page_size_test

class mmu_dup_test extends mmu_base_test;
    `uvm_component_utils(mmu_dup_test)
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
    task run_test(uvm_phase phase);
        mmu_dup_seq seq = mmu_dup_seq::type_id::create("seq");
        seq.start(env.mmu_agt.sequencer);
    endtask
endclass : mmu_dup_test

// Every sequence in turn: the default test (memory_management_unit_tb)
class mmu_all_test extends mmu_base_test;
    `uvm_component_utils(mmu_all_test)
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
    task run_test(uvm_phase phase);
        mmu_tlb_load_seq       s_load  = mmu_tlb_load_seq::type_id::create("s_load");
        mmu_kseg_translate_seq s_kseg  = mmu_kseg_translate_seq::type_id::create("s_kseg");
        mmu_tlb_miss_seq       s_miss  = mmu_tlb_miss_seq::type_id::create("s_miss");
        mmu_tlb_invalid_seq    s_inv   = mmu_tlb_invalid_seq::type_id::create("s_inv");
        mmu_tlb_modified_seq   s_mod   = mmu_tlb_modified_seq::type_id::create("s_mod");
        mmu_page_size_seq      s_size  = mmu_page_size_seq::type_id::create("s_size");
        mmu_asid_seq           s_asid  = mmu_asid_seq::type_id::create("s_asid");
        mmu_dup_seq            s_dup   = mmu_dup_seq::type_id::create("s_dup");
        mmu_read_probe_seq     s_rp    = mmu_read_probe_seq::type_id::create("s_rp");
        mmu_random_hit_seq     s_rhit  = mmu_random_hit_seq::type_id::create("s_rhit");
        mmu_random_seq         s_rand  = mmu_random_seq::type_id::create("s_rand");
        `uvm_info("TEST", "=== mmu_all_test ===", UVM_LOW)
        s_load.start(env.mmu_agt.sequencer);
        s_kseg.start(env.mmu_agt.sequencer);
        s_miss.start(env.mmu_agt.sequencer);
        s_inv.start(env.mmu_agt.sequencer);
        s_mod.start(env.mmu_agt.sequencer);
        s_size.start(env.mmu_agt.sequencer);
        s_asid.start(env.mmu_agt.sequencer);
        s_dup.start(env.mmu_agt.sequencer);
        s_rp.start(env.mmu_agt.sequencer);
        s_rhit.start(env.mmu_agt.sequencer);
        s_rand.start(env.mmu_agt.sequencer);
    endtask
endclass : mmu_all_test
