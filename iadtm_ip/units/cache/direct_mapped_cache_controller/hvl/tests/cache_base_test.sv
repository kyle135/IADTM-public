// Author: Kyle D. Gilsdorf
// cache_base_test — base class for all cache tests.
//
// Handles the boilerplate every test needs:
//   - build_phase: create the environment
//   - run_phase: drive reset, call the virtual run_test() task
//
// Concrete tests extend this class and override run_test() with the
// sequence(s) they want to run.

class cache_base_test extends uvm_test;

    `uvm_component_utils(cache_base_test)

    cache_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Push the virtual interface into config_db.  tb_top sets "vif" at the
        // root level; all components fetch it by name from their own context.
        env = cache_env::type_id::create("env", this);
    endfunction

    task run_phase(uvm_phase phase);
        virtual cache_if vif;
        phase.raise_objection(this);

        if (!uvm_config_db #(virtual cache_if)::get(this, "", "vif", vif))
            `uvm_fatal("CFG", "base_test: no virtual interface found")

        // ── Reset sequence ────────────────────────────────────────────────────
        vif.cpu_cb.rst_n    <= 1'b0;
        vif.cpu_cb.cpu_req <= 1'b0;
        repeat (4) @(vif.cpu_cb);
        vif.cpu_cb.rst_n    <= 1'b1;
        repeat (2) @(vif.cpu_cb);

        // ── Sub-class test body ───────────────────────────────────────────────
        run_test(phase);

        repeat (4) @(vif.cpu_cb);
        phase.drop_objection(this);
    endtask

    // Override in sub-classes
    virtual task run_test(uvm_phase phase);
    endtask

endclass : cache_base_test
