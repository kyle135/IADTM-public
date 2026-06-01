// performance_counter.sv — Minimal implementation stub
//
// Counts events over fixed epochs (EPOCH_LIMIT clock cycles of timer_clk) and
// exposes a running count and a per-epoch average.
//
// This stub drives both outputs to zero.  It is sufficient for synthesis
// coverage of avalon_memory_mapped_traffic_generator and for functional
// simulation scenarios that do not verify performance statistics.

`default_nettype none

module performance_counter #(
    parameter int EPOCH_LIMIT = 10000
) (
    // Measurement domain
    input  wire        signal_clk,
    input  wire        signal_rst,
    input  wire        signal_event,
    // Results
    output wire [31:0] signal_count,
    output wire [31:0] signal_average,
    // Epoch timing domain (100 MHz reference)
    input  wire        timer_clk
);
    // Stub: outputs tied to zero.  Replace with a real implementation when
    // performance-counter accuracy is required.
    assign signal_count   = 32'h0000_0000;
    assign signal_average = 32'h0000_0000;

endmodule : performance_counter

`default_nettype wire
