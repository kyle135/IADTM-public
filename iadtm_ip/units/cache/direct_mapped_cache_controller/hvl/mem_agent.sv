// Author: Kyle D. Gilsdorf
// mem_agent — bundles the memory responder and memory monitor.
//
// This agent models main memory from the DUT's perspective:
//   mem_responder — watches mem_req and drives mem_ack/mem_rdata
//   mem_monitor   — records each word transfer and publishes it
//
// Unlike the cpu_agent, this agent has no sequencer.  The responder
// works reactively: it samples the DUT's memory outputs and responds
// immediately, so there is no need for a test to send it items.
//
// The analysis port ap forwards memory transactions to anything that
// wants to observe memory traffic (e.g., a future bus-protocol checker).

class mem_agent extends uvm_agent;

    `uvm_component_utils(mem_agent)

    mem_responder  responder;
    mem_monitor    monitor;

    uvm_analysis_port #(cache_seq_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap        = new("ap", this);
        monitor   = mem_monitor::type_id::create("monitor", this);
        responder = mem_responder::type_id::create("responder", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        monitor.ap.connect(ap);
    endfunction

endclass : mem_agent
