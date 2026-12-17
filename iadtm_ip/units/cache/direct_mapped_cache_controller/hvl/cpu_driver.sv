// Author: Kyle D. Gilsdorf
// cpu_driver — drives the CPU-side DUT ports in response to cache_seq_items
// received from the sequencer.
//
// Protocol (matches the DUT's cpu_req/cpu_ack handshake):
//   1. Assert cpu_req for exactly one clock cycle.
//   2. Deassert cpu_req and wait until cpu_ack goes high.
//   3. Capture cpu_rdata when cpu_ack is sampled high.
//   4. Call item_done() to return the completed item to the sequence.
//
// All signal drives use the cpu_cb clocking block, which adds a 1-time-unit
// output skew to avoid race conditions with the DUT's posedge flip-flops.

class cpu_driver extends uvm_driver #(cache_seq_item);

    `uvm_component_utils(cpu_driver)

    virtual cache_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual cache_if)::get(this, "", "vif", vif))
            `uvm_fatal("CFG", "cpu_driver: no virtual interface found in config_db")
    endfunction

    task run_phase(uvm_phase phase);
        // Hold all CPU outputs low until reset is released
        vif.cpu_cb.cpu_req   <= 1'b0;
        vif.cpu_cb.cpu_addr  <= '0;
        vif.cpu_cb.cpu_we    <= 1'b0;
        vif.cpu_cb.cpu_wdata <= '0;

        // Wait for reset de-assertion (rst_n goes high via the cpu_cb output path)
        @(posedge vif.clk iff vif.rst_n === 1'b1);
        @(vif.cpu_cb);  // one more cycle after reset

        forever begin
            cache_seq_item item;
            seq_item_port.get_next_item(item);
            drive(item);
            seq_item_port.item_done();
        end
    endtask

    task drive(cache_seq_item item);
        // Cycle 0: assert the request
        vif.cpu_cb.cpu_req   <= 1'b1;
        vif.cpu_cb.cpu_addr  <= item.addr;
        vif.cpu_cb.cpu_we    <= item.we;
        vif.cpu_cb.cpu_wdata <= item.wdata;
        @(vif.cpu_cb);

        // Cycle 1+: deassert req and wait for ack
        vif.cpu_cb.cpu_req <= 1'b0;
        @(vif.cpu_cb iff vif.cpu_cb.cpu_ack === 1'b1);

        // Capture the response in the same cycle as ack
        item.rdata = vif.cpu_cb.cpu_rdata;

        // One idle cycle between back-to-back transactions
        @(vif.cpu_cb);
    endtask

endclass : cpu_driver
