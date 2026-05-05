
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Name:      memory_management_unit_env
// Description:     Top-level UVM environment for the MIPS32 MMU testbench.
//
//   Assembles all verification components and wires them together via TLM
//   connections.
//
//   Build-phase creates:
//     mmu_agt    — active agent: drives stimulus and observes DUT
//     scoreboard — self-checking reference model
//     coverage   — functional coverage collector
//
//   Connect-phase wires:
//     mmu_agt.ap → scoreboard.mmu_imp   (self-checking)
//     mmu_agt.ap → coverage             (coverage sampling)
//
//   Tests access the sequencer via env.mmu_agt.sequencer.
//---------------------------------------------------------------------------------------
class memory_management_unit_env extends uvm_env;

    `uvm_component_utils(memory_management_unit_env)

    // ── Components ────────────────────────────────────────────────────────────
    memory_management_unit_agent       mmu_agt;
    memory_management_unit_scoreboard  scoreboard;
    memory_management_unit_coverage    coverage;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mmu_agt    = memory_management_unit_agent     ::type_id::create("mmu_agt",    this);
        scoreboard = memory_management_unit_scoreboard::type_id::create("scoreboard", this);
        coverage   = memory_management_unit_coverage  ::type_id::create("coverage",   this);
    endfunction

    function void connect_phase(uvm_phase phase);
        mmu_agt.ap.connect(scoreboard.mmu_imp);
        mmu_agt.ap.connect(coverage.analysis_export);
    endfunction

endclass : memory_management_unit_env
