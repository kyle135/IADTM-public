
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Names:     mmu_agent_config, memory_management_unit_agent
// Description:     UVM agent (and config object) for the MIPS32 MMU.
//
//   mmu_agent_config
//   ────────────────
//   Lightweight config object pushed into the config_db by the test and
//   fetched by the agent in build_phase.  Currently carries only is_active,
//   but can be extended to carry per-test knobs (e.g., reset duration).
//
//   memory_management_unit_agent
//   ────────────────────────────
//   Bundles the sequencer, driver, and monitor for the MMU DUT interface.
//
//   When is_active == UVM_ACTIVE (default) the agent contains:
//     sequencer — accepts sequence items from the test
//     driver    — drives the DUT via the memory_management_unit_if clocking block
//     monitor   — observes both stimulus and DUT response; publishes on ap
//
//   When is_active == UVM_PASSIVE the driver and sequencer are omitted; the
//   agent can be reused as a stand-alone bus monitor.
//
//   The analysis port ap is forwarded from the monitor so the environment can
//   connect it to the scoreboard and coverage collector without reaching inside
//   the agent hierarchy.
//---------------------------------------------------------------------------------------

// ─────────────────────────────────────────────────────────────────────────────
// mmu_agent_config — carries per-instance knobs for the MMU agent.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_agent_config extends uvm_object;

    `uvm_object_utils(mmu_agent_config)

    // Active vs. passive agent.  Set to UVM_PASSIVE to suppress driver creation.
    uvm_active_passive_enum is_active = UVM_ACTIVE;

    function new(string name = "mmu_agent_config");
        super.new(name);
    endfunction

endclass : mmu_agent_config


// ─────────────────────────────────────────────────────────────────────────────
// memory_management_unit_agent
// ─────────────────────────────────────────────────────────────────────────────
class memory_management_unit_agent extends uvm_agent;

    `uvm_component_utils(memory_management_unit_agent)

    // ── Sub-components ────────────────────────────────────────────────────────
    uvm_sequencer #(memory_management_unit_seq_item) sequencer;
    memory_management_unit_driver                    driver;
    memory_management_unit_monitor                   monitor;

    // Analysis port forwarded from the monitor.
    uvm_analysis_port #(memory_management_unit_seq_item) ap;

    // ── Configuration handle ──────────────────────────────────────────────────
    mmu_agent_config cfg;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        ap = new("ap", this);

        // Fetch config or create a default.
        if (!uvm_config_db #(mmu_agent_config)::get(this, "", "cfg", cfg)) begin
            `uvm_info("MMU_AGT",
                "No mmu_agent_config found in config_db; using defaults (UVM_ACTIVE).",
                UVM_LOW)
            cfg = mmu_agent_config::type_id::create("cfg");
        end

        monitor = memory_management_unit_monitor::type_id::create("monitor", this);

        if (cfg.is_active == UVM_ACTIVE) begin
            sequencer = uvm_sequencer #(memory_management_unit_seq_item)
                            ::type_id::create("sequencer", this);
            driver    = memory_management_unit_driver::type_id::create("driver", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (cfg.is_active == UVM_ACTIVE)
            driver.seq_item_port.connect(sequencer.seq_item_export);
        monitor.ap.connect(ap);
    endfunction

endclass : memory_management_unit_agent
