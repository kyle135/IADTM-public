// Author: Kyle D. Gilsdorf
// cache_env — top-level UVM environment.
//
// This is the container that assembles all verification components and
// wires them together via TLM connections.
//
// Build-phase creates:
//   cpu_agent       — drives and monitors the CPU interface
//   mem_agent       — responds to and monitors the memory interface
//   scoreboard      — self-checking reference model
//   coverage        — functional coverage collector
//
// Connect-phase wires:
//   cpu_agent.ap    → scoreboard.cpu_imp   (checking)
//   cpu_agent.ap    → coverage             (coverage sampling)
//
// A shared cache_mem_model is created here and pushed into config_db so both
// mem_agent.responder and the scoreboard read the same memory state.

class cache_env extends uvm_env;

    `uvm_component_utils(cache_env)

    cpu_agent          cpu_agt;
    mem_agent          mem_agt;
    cache_scoreboard   scoreboard;
    cache_coverage     coverage;
    cache_mem_model    mem_model;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create the shared memory model and push it so both the responder
        // and the scoreboard fetch the same object handle.
        mem_model = cache_mem_model::type_id::create("mem_model");
        uvm_config_db #(cache_mem_model)::set(this, "mem_agt.responder", "mem_model", mem_model);

        cpu_agt    = cpu_agent::type_id::create("cpu_agt", this);
        mem_agt    = mem_agent::type_id::create("mem_agt", this);
        scoreboard = cache_scoreboard::type_id::create("scoreboard", this);
        coverage   = cache_coverage::type_id::create("coverage", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        // Both the scoreboard and coverage subscribe to completed CPU transactions
        cpu_agt.ap.connect(scoreboard.cpu_imp);
        cpu_agt.ap.connect(coverage.analysis_export);
    endfunction

endclass : cache_env
