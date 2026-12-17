// Author: Kyle D. Gilsdorf
// cache_if — single SystemVerilog interface that bundles all DUT signals.
//
// Using one interface keeps tb_top clean and makes it trivial to pass the
// virtual interface handle around the UVM component tree via uvm_config_db.
//
// Two clocking blocks define the sampling/driving protocol:
//   cpu_cb  — used by the CPU driver and CPU monitor
//   mem_cb  — used by the memory responder and memory monitor
//
// The 'monitor_mp' modport gives read-only access to all signals; it is used
// by both monitors so they never accidentally drive a signal.

interface cache_if (input logic clk);

    // ── DUT signals ───────────────────────────────────────────────────────────
    logic        rst_n;

    // CPU side
    logic        cpu_req;
    logic [31:0] cpu_addr;
    logic        cpu_we;
    logic [31:0] cpu_wdata;
    logic        cpu_ack;
    logic [31:0] cpu_rdata;

    // Memory side
    logic        mem_req;
    logic [31:0] mem_addr;
    logic        mem_we;
    logic [31:0] mem_wdata;
    logic        mem_ack;
    logic [31:0] mem_rdata;

    // ── CPU-side clocking block ───────────────────────────────────────────────
    // default input  #1 — sample inputs  1 time-unit AFTER the posedge
    // default output #1 — drive  outputs 1 time-unit AFTER the posedge
    // This avoids race conditions with the DUT's posedge-triggered flip-flops.
    clocking cpu_cb @(posedge clk);
        default input #1 output #1;
        output rst_n, cpu_req, cpu_addr, cpu_we, cpu_wdata;
        input  cpu_ack, cpu_rdata;
    endclocking

    // ── Memory-side clocking block ────────────────────────────────────────────
    clocking mem_cb @(posedge clk);
        default input #1 output #1;
        input  mem_req, mem_addr, mem_we, mem_wdata;
        output mem_ack, mem_rdata;
    endclocking

    // ── Modports ─────────────────────────────────────────────────────────────
    modport cpu_mp    (clocking cpu_cb, input clk);
    modport mem_mp    (clocking mem_cb, input clk);
    // Read-only view for monitors — uses continuous (non-clocked) access so
    // monitors can sample at any delta within the time step if needed.
    modport monitor_mp (
        input clk, rst_n,
        input cpu_req, cpu_addr, cpu_we, cpu_wdata, cpu_ack, cpu_rdata,
        input mem_req, mem_addr, mem_we, mem_wdata, mem_ack, mem_rdata
    );

endinterface : cache_if
