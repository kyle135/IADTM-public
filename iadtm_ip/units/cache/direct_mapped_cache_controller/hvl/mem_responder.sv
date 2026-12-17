// Author: Kyle D. Gilsdorf
// mem_responder — reactive component that acts as the fake DRAM seen by the DUT.
//
// It watches the memory-side outputs of the cache (mem_req, mem_addr, mem_we,
// mem_wdata) and responds every cycle that mem_req is high:
//   - On a WRITE (mem_we=1): store the word in the shared cache_mem_model.
//   - On a READ  (mem_we=0): look up the address in cache_mem_model and drive
//     mem_rdata; then assert mem_ack.
//
// mem_ack is asserted one cycle after mem_req is seen (single-cycle latency).
// Real DRAM is much slower; this simplification keeps the academic simulation
// fast and the waveforms easy to read.
//
// The shared cache_mem_model handle is fetched from uvm_config_db.  The same
// object is used by the scoreboard so both agree on what is in memory.

class mem_responder extends uvm_driver #(uvm_sequence_item);

    `uvm_component_utils(mem_responder)

    virtual cache_if    vif;
    cache_mem_model     mem_model;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual cache_if)::get(this, "", "vif", vif))
            `uvm_fatal("CFG", "mem_responder: no virtual interface found")
        if (!uvm_config_db #(cache_mem_model)::get(this, "", "mem_model", mem_model))
            `uvm_fatal("CFG", "mem_responder: no cache_mem_model found in config_db")
    endfunction

    task run_phase(uvm_phase phase);
        // Default: memory not ready
        vif.mem_cb.mem_ack   <= 1'b0;
        vif.mem_cb.mem_rdata <= '0;

        @(posedge vif.clk iff vif.rst_n === 1'b1);

        forever begin
            // Wait for the DUT to issue a memory request
            @(vif.mem_cb iff vif.mem_cb.mem_req === 1'b1);

            if (vif.mem_cb.mem_we === 1'b1) begin
                // WRITEBACK word: store in the shared memory model
                mem_model.write(bit'(vif.mem_cb.mem_addr), bit'(vif.mem_cb.mem_wdata));
                vif.mem_cb.mem_ack   <= 1'b1;
                vif.mem_cb.mem_rdata <= '0;
            end else begin
                // FILL word: look up in the shared memory model
                bit [31:0] rd = mem_model.read(bit'(vif.mem_cb.mem_addr));
                vif.mem_cb.mem_ack   <= 1'b1;
                vif.mem_cb.mem_rdata <= rd;
            end

            @(vif.mem_cb);
            vif.mem_cb.mem_ack   <= 1'b0;
            vif.mem_cb.mem_rdata <= '0;
        end
    endtask

endclass : mem_responder
