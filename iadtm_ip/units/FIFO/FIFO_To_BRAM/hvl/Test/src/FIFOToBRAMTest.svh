`ifndef __FIFOTOBRAMTEST__SVH
    `define __FIFOTOBRAMTEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Top-level UVM test for FIFO_To_BRAM. Runs:
//              1. Directed write sequence (boundary/walking ones)
//              2. Random write sequence
//              Both stages assert `arm`, wait for `done`, then check results.
//-----------------------------------------------------------------------------
class FIFOToBRAMTest extends uvm_test;
    typedef FIFOToBRAMTest this_type_t;
    `uvm_component_utils(FIFOToBRAMTest)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFOToBRAMConfig                        cfg;
    FIFOToBRAMEnvironment                   env;
    virtual FIFOToBRAMInterface             intf;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOToBRAMTest", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cfg = FIFOToBRAMConfig::type_id::create("cfg");
        uvm_config_db#(FIFOToBRAMConfig)::set(this, "*", "FIFOToBRAMConfig", cfg);

        if (!uvm_config_db#(virtual FIFOToBRAMInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFOToBRAMTest", "Virtual interface not found in config_db")

        env = FIFOToBRAMEnvironment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        FIFOToBRAMDirectedWriteSequence directed_seq;
        FIFOToBRAMRandomWriteSequence   random_seq;

        phase.raise_objection(this, "FIFOToBRAMTest");

        // ── Wait for reset to complete ────────────────────────────
        @(posedge intf.rstn);
        repeat (5) @(posedge intf.clk);

        // ── Phase 1: Directed writes ─────────────────────────────
        `uvm_info("FIFOToBRAMTest", "=== Phase 1: Directed Write Sequence ===", UVM_LOW)
        intf.drive_arm(1'b1);

        directed_seq = FIFOToBRAMDirectedWriteSequence::type_id::create("directed_seq");
        directed_seq.start(env.wr_agt.sqr);

        // Wait for DUT to finish (done asserts or timeout)
        wait_for_done_or_timeout(5000);

        // De-arm to reset DUT state for next phase
        intf.drive_arm(1'b0);
        repeat (5) @(posedge intf.clk);

        // ── Phase 2: Random writes ───────────────────────────────
        `uvm_info("FIFOToBRAMTest", "=== Phase 2: Random Write Sequence ===", UVM_LOW)
        intf.drive_arm(1'b1);

        random_seq = FIFOToBRAMRandomWriteSequence::type_id::create("random_seq");
        random_seq.num_writes = cfg.num_write_tests;
        random_seq.start(env.wr_agt.sqr);

        wait_for_done_or_timeout(20000);

        intf.drive_arm(1'b0);
        repeat (10) @(posedge intf.clk);

        `uvm_info("FIFOToBRAMTest", "=== All phases complete ===", UVM_LOW)
        phase.drop_objection(this, "FIFOToBRAMTest");
    endtask : run_phase

    //-------------------------------------------------------------------------
    // Helper: Wait for DUT done or a timeout (in clock cycles)
    //-------------------------------------------------------------------------
    task wait_for_done_or_timeout(int max_cycles);
        int cycle_count = 0;
        while (!intf.done && cycle_count < max_cycles) begin
            @(posedge intf.clk);
            cycle_count++;
        end
        if (!intf.done)
            `uvm_warning("FIFOToBRAMTest",
                $sformatf("Timed out after %0d cycles waiting for done", max_cycles))
        else
            `uvm_info("FIFOToBRAMTest",
                $sformatf("DUT done after %0d cycles", cycle_count), UVM_MEDIUM)
    endtask : wait_for_done_or_timeout

endclass : FIFOToBRAMTest
`endif // __FIFOTOBRAMTEST__SVH
