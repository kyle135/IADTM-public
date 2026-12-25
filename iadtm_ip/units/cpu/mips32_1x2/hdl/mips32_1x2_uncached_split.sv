// Author: Kyle D. Gilsdorf
`timescale 1ns / 1ps
//=======================================================================================
// Module:  mips32_1x2_uncached_split
// Description:
//      With SYSTEM_BUS, one of these sits in front of each of mips32_1x2's caches. A
//      transfer the core marks cacheable (HPROT[3]) goes to the cache; any other goes
//      straight to the external master port, which the cache's own fills and writes
//      share. The two never overlap: the cache holds HREADY low until its memory
//      traffic is over, so a bypassed address phase can only end while the cache is
//      idle, and the cache sees no address phase while a bypassed one is in its data
//      phase.
//
//      u_*  from the arbiter (an AHB-Lite slave port)
//      c_*  to the cache's slave port;  cm_* from the cache's master port
//      x_*  the external master port
//=======================================================================================
`default_nettype none
module mips32_1x2_uncached_split
#(  parameter int         A          = 32,
    parameter int         D          = 32,
    parameter logic [3:0] FILL_HPROT = 4'b1011  // HPROT of the cache's own transfers
)(  input  wire          clk,
    input  wire          rst_n,
    //------------------------------// Upstream (arbiter)
    input  wire          u_HSEL,
    input  wire          u_HWRITE,
    input  wire  [  1:0] u_HTRANS,
    input  wire  [  2:0] u_HSIZE,
    input  wire  [  3:0] u_HPROT,
    input  wire  [A-1:0] u_HADDR,
    input  wire  [D-1:0] u_HWDATA,
    output wire  [D-1:0] u_HRDATA,
    output wire          u_HREADY,
    //------------------------------// Cache slave port
    output wire          c_HSEL,
    output wire          c_HWRITE,
    output wire  [  1:0] c_HTRANS,
    output wire  [  2:0] c_HSIZE,
    output wire  [A-1:0] c_HADDR,
    output wire  [D-1:0] c_HWDATA,
    input  wire  [D-1:0] c_HRDATA,
    input  wire          c_HREADY,
    //------------------------------// Cache master port
    input  wire          cm_HSEL,
    input  wire          cm_HWRITE,
    input  wire  [  1:0] cm_HTRANS,
    input  wire  [  2:0] cm_HSIZE,
    input  wire  [A-1:0] cm_HADDR,
    input  wire  [D-1:0] cm_HWDATA,
    output wire  [D-1:0] cm_HRDATA,
    output wire          cm_HREADY,
    //------------------------------// External master port
    output wire          x_HSEL,
    output wire          x_HWRITE,
    output wire  [  1:0] x_HTRANS,
    output wire  [  2:0] x_HSIZE,
    output wire  [  3:0] x_HPROT,
    output wire  [A-1:0] x_HADDR,
    output wire  [D-1:0] x_HWDATA,
    input  wire  [D-1:0] x_HRDATA,
    input  wire          x_HREADY
);
    // An uncached address phase is on the bus; it ends when u_HREADY is high. The external
    // port sees it only in that cycle (w_byp_go): before it, the cache may still be using
    // the port for the transfer ahead of it. In that cycle the port is free and its HREADY
    // high (the cache's last transfer has ended, or the bypassed one before it just did).
    wire w_byp    = u_HSEL && u_HTRANS[1] && !u_HPROT[3];
    wire w_byp_go = w_byp && u_HREADY;
    reg  r_byp_dp;                  // The data phase now is a bypassed transfer

    always_ff @(posedge clk or negedge rst_n) begin : p_byp_dp
        if (!rst_n)        r_byp_dp <= 1'b0;
        else if (u_HREADY) r_byp_dp <= w_byp;
    end : p_byp_dp

    // The cache sees an address phase only in the cycle it ends, as ahb_decoder gives its
    // slaves; it has no HREADY input to tell it a bypassed data phase is still running
    assign c_HSEL   = u_HSEL && u_HPROT[3] && u_HREADY;
    assign c_HWRITE = u_HWRITE;
    assign c_HTRANS = u_HTRANS;
    assign c_HSIZE  = u_HSIZE;
    assign c_HADDR  = u_HADDR;
    assign c_HWDATA = u_HWDATA;

    assign u_HRDATA = r_byp_dp ? x_HRDATA : c_HRDATA;
    assign u_HREADY = r_byp_dp ? x_HREADY : c_HREADY;

    // The external port: a bypassed address phase, else the cache's own
    assign x_HSEL   = w_byp_go ? 1'b1     : cm_HSEL;
    assign x_HWRITE = w_byp_go ? u_HWRITE : cm_HWRITE;
    assign x_HTRANS = w_byp_go ? u_HTRANS : cm_HTRANS;
    assign x_HSIZE  = w_byp_go ? u_HSIZE  : cm_HSIZE;
    assign x_HPROT  = w_byp_go ? u_HPROT  : FILL_HPROT;
    assign x_HADDR  = w_byp_go ? u_HADDR  : cm_HADDR;
    assign x_HWDATA = r_byp_dp ? u_HWDATA : cm_HWDATA;

    assign cm_HRDATA = x_HRDATA;
    assign cm_HREADY = x_HREADY;

`ifndef SYNTHESIS
    // synthesis translate_off
    // The cache's memory traffic and a bypassed transfer must never meet on x_*
    always @(posedge clk) if (rst_n) begin
        if ((w_byp_go || r_byp_dp) && cm_HSEL && cm_HTRANS[1])
            $error("mips32_1x2_uncached_split: the cache started a transfer during a bypassed one");
        if (w_byp_go && !x_HREADY)
            $error("mips32_1x2_uncached_split: a bypassed address phase ended while the port was not ready");
    end
    // synthesis translate_on
`endif
endmodule : mips32_1x2_uncached_split
`default_nettype wire
