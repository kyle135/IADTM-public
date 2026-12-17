// Author: Kyle D. Gilsdorf
// mem_monitor — observes the memory-side interface and publishes one
// cache_seq_item for every mem_ack pulse.
//
// The 'we' field in the published item means:
//   we=1 → WRITEBACK word (cache wrote to memory)
//   we=0 → FILL word      (cache read from memory)
//
// The scoreboard can subscribe here to observe writebacks and update its
// memory model.  For this design the scoreboard is self-contained and does
// not need to listen to this port, but it is exposed so future components
// (e.g., a memory-bus checker, a bandwidth counter) can subscribe.

class mem_monitor extends uvm_monitor;

    `uvm_component_utils(mem_monitor)

    uvm_analysis_port #(cache_seq_item) ap;
    virtual cache_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db #(virtual cache_if)::get(this, "", "vif", vif))
            `uvm_fatal("CFG", "mem_monitor: no virtual interface found")
    endfunction

    task run_phase(uvm_phase phase);
        cache_seq_item item;

        @(posedge vif.clk iff vif.rst_n === 1'b1);

        forever begin
            @(posedge vif.clk iff vif.mem_req === 1'b1 && vif.mem_ack === 1'b1);

            item = cache_seq_item::type_id::create("mem_mon_item");
            item.addr  = vif.mem_addr;
            item.we    = vif.mem_we;
            item.wdata = vif.mem_wdata;
            item.rdata = vif.mem_rdata;

            `uvm_info("MEM_MON",
                $sformatf("%s  addr=0x%08h  data=0x%08h",
                    item.we ? "WB" : "FILL", item.addr,
                    item.we ? item.wdata    : item.rdata),
                UVM_HIGH)

            ap.write(item);
        end
    endtask

endclass : mem_monitor
