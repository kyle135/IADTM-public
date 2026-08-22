//---------------------------------------------------------------------------------------
//  Minimal I-Cache Passthrough (4KB addressable, no actual caching)
//  Purpose: Stub for future multi-core cache optimization
//
//  This is a simple AHB bridge that passes through to the system bus.
//  Real caching deferred to reduce logic overhead for current target.
//---------------------------------------------------------------------------------------

`timescale 1 ps / 1 ps
`default_nettype none

module icache_4kb #(
    parameter ADDR_BITS = 32,
    parameter DATA_BITS = 32,
    parameter LINE_BYTES = 32,
    parameter NUM_LINES = 128,
    parameter NUM_WAYS = 4
) (
    input  wire                   clk,
    input  wire                   rst_n,

    // AHB slave interface (from CPU)
    input  wire [ADDR_BITS-1:0]   i_HADDR,
    input  wire                   i_HWRITE,
    input  wire [2:0]             i_HSIZE,
    input  wire [1:0]             i_HTRANS,
    input  wire [3:0]             i_HPROT,
    input  wire [DATA_BITS-1:0]   i_HWDATA,
    output wire [DATA_BITS-1:0]   i_HRDATA,
    output wire                   i_HREADY,

    // AHB master interface (to main bus / SDRAM)
    output wire [ADDR_BITS-1:0]   o_HADDR,
    output wire                   o_HWRITE,
    output wire [2:0]             o_HSIZE,
    output wire [1:0]             o_HTRANS,
    output wire [3:0]             o_HPROT,
    output wire [DATA_BITS-1:0]   o_HWDATA,
    input  wire [DATA_BITS-1:0]   o_HRDATA,
    input  wire                   o_HREADY
);

    // Direct passthrough (no caching logic)
    assign i_HREADY = o_HREADY;
    assign i_HRDATA = o_HRDATA;
    
    assign o_HADDR  = i_HADDR;
    assign o_HWRITE = i_HWRITE;
    assign o_HSIZE  = i_HSIZE;
    assign o_HTRANS = i_HTRANS;
    assign o_HPROT  = i_HPROT;
    assign o_HWDATA = i_HWDATA;

endmodule : icache_4kb
`default_nettype wire
