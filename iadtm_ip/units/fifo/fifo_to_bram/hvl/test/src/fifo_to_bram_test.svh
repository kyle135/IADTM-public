`ifndef __FIFOTOBRAMTEST__SVH
    `define __FIFOTOBRAMTEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Top-level UVM test for fifo_to_bram. Runs:
//              1. Directed write sequence (boundary/walking ones)
//              2. Random write sequence
//              Both stages assert `arm`, wait for `done`, then check results.
//-----------------------------------------------------------------------------
class fifo_to_bram_test extends uvm_test;
    typedef fifo_to_bram_test this_type_t;
    `uvm_component_utils(fifo_to_bram_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    fifo_to_bram_config                        cfg;
    fifo_to_bram_environment                   env;
    virtual fifo_to_bram_interface             intf;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_bram_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cfg = fifo_to_bram_config::type_id::create("cfg");
        uvm_config_db#(fifo_to_bram_config)::set(this, "*", "fifo_to_bram_config", cfg);

        if (!uvm_config_db#(virtual fifo_to_bram_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fifo_to_bram_test", "Virtual interface not found in config_db")

        env = fifo_to_bram_environment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        FIFOToBRAMDirectedWriteSequence directed_seq;
        FIFOToBRAMRandomWriteSequence   random_seq;

        phase.raise_objection(this, "fifo_to_bram_test");

        // ── Wait for reset to complete ────────────────────────────
        @(posedge intf.rst_n);
        repeat (5) @(posedge intf.clk);

        // ── Phase 1: Directed writes ─────────────────────────────
        `uvm_info("fifo_to_bram_test", "=== Phase 1: Directed Write Sequence ===", UVM_LOW)
        intf.drive_arm(1'b1);

        directed_seq = FIFOToBRAMDirectedWriteSequence::type_id::create("directed_seq");
        directed_seq.start(env.wr_agt.sqr);

        // Wait for DUT to finish (done asserts or timeout)
        wait_for_done_or_timeout(5000);

        // De-arm to reset DUT state for next phase
        intf.drive_arm(1'b0);
        repeat (5) @(posedge intf.clk);

        // ── Phase 2: Random writes ───────────────────────────────
        `uvm_info("fifo_to_bram_test", "=== Phase 2: Random Write Sequence ===", UVM_LOW)
        intf.drive_arm(1'b1);

        random_seq = FIFOToBRAMRandomWriteSequence::type_id::create("random_seq");
        random_seq.num_writes = cfg.num_write_tests;
        random_seq.start(env.wr_agt.sqr);

        wait_for_done_or_timeout(20000);

        intf.drive_arm(1'b0);
        repeat (10) @(posedge intf.clk);

        `uvm_info("fifo_to_bram_test", "=== All phases complete ===", UVM_LOW)
        phase.drop_objection(this, "fifo_to_bram_test");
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
            `uvm_warning("fifo_to_bram_test",
                $sformatf("Timed out after %0d cycles waiting for done", max_cycles))
        else
            `uvm_info("fifo_to_bram_test",
                $sformatf("DUT done after %0d cycles", cycle_count), UVM_MEDIUM)
    endtask : wait_for_done_or_timeout

endclass : fifo_to_bram_test
`endif // __FIFOTOBRAMTEST__SVH
