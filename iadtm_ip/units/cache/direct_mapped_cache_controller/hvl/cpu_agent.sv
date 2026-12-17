// Author: Kyle D. Gilsdorf
// cpu_agent — bundles the sequencer, driver, and monitor for the CPU interface.
//
// An agent is the standard UVM packaging for a protocol endpoint.  This one
// is ACTIVE: it contains a driver that actually drives signals.  An agent
// can also be made passive (is_active = UVM_PASSIVE) if you only want to
// observe, not drive — useful when re-using the agent as a bus monitor.
//
// The agent creates:
//   sequencer — accepts sequence items from the test and passes them to the driver
//   driver    — drives cpu_req/addr/we/wdata, waits for cpu_ack
//   monitor   — observes the interface and publishes to analysis port ap
//
// The test interacts with the agent via the sequencer handle:
//   seq.start(env.cpu_agent.sequencer);

class cpu_agent extends uvm_agent;

    `uvm_component_utils(cpu_agent)

    uvm_sequencer #(cache_seq_item) sequencer;
    cpu_driver                      driver;
    cpu_monitor                     monitor;

    // Analysis port forwarded from the monitor so the env can wire it
    // to the scoreboard and coverage without digging inside the agent.
    uvm_analysis_port #(cache_seq_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap      = new("ap", this);
        monitor = cpu_monitor::type_id::create("monitor", this);
        if (get_is_active() == UVM_ACTIVE) begin
            sequencer = uvm_sequencer #(cache_seq_item)::type_id::create("sequencer", this);
            driver    = cpu_driver::type_id::create("driver", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (get_is_active() == UVM_ACTIVE)
            driver.seq_item_port.connect(sequencer.seq_item_export);
        monitor.ap.connect(ap);
    endfunction

endclass : cpu_agent
