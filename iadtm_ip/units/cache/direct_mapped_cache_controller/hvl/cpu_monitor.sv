// Author: Kyle D. Gilsdorf
// cpu_monitor — observes the CPU-side interface and publishes a completed
// cache_seq_item on every cpu_ack pulse.
//
// The monitor is PASSIVE — it never drives signals.  It watches for:
//   1. cpu_req high: latch addr, we, wdata.
//   2. cpu_ack high: record rdata and broadcast the completed transaction.
//
// The completed item is written to the analysis port (ap).  The scoreboard
// and coverage collector both subscribe to this port.

class cpu_monitor extends uvm_monitor;

    `uvm_component_utils(cpu_monitor)

    uvm_analysis_port #(cache_seq_item) ap;
    virtual cache_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db #(virtual cache_if)::get(this, "", "vif", vif))
            `uvm_fatal("CFG", "cpu_monitor: no virtual interface found")
    endfunction

    task run_phase(uvm_phase phase);
        cache_seq_item item;

        // Wait until out of reset
        @(posedge vif.clk iff vif.rst_n === 1'b1);

        forever begin
            // Wait for a CPU request
            @(posedge vif.clk iff vif.cpu_req === 1'b1);

            item = cache_seq_item::type_id::create("mon_item");
            item.addr  = vif.cpu_addr;
            item.we    = vif.cpu_we;
            item.wdata = vif.cpu_wdata;

            // Wait for the ack
            @(posedge vif.clk iff vif.cpu_ack === 1'b1);

            item.rdata = vif.cpu_rdata;

            `uvm_info("CPU_MON", item.convert2string(), UVM_HIGH)
            ap.write(item);
        end
    endtask

endclass : cpu_monitor
