//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_bus.sv
//  Module:      ip4_bus
//  Description:
//      The SGI IP4 board's CPU bus: one AHB-Lite bus for the fetches and the loads and
//      stores that r3000_caches sends to memory, and the decode to the three slaves.
//
//        0x0000_0000-0x0FFF_FFFF                            memory (ip4_mem)
//        0x1000_0000-0x1EFF_FFFF, 0x2000_0000-0x2FFF_FFFF   VME space (ip4_vme)
//        the rest                                           local I/O and PROM (ip4_lbus)
//
//      One transfer at a time, loads and stores first. Each master holds its address phase
//      until it is taken, as r3000_caches does, and keeps the write data through the data
//      phase.
//
//      Byte lanes: mips32_1 with BIG_ENDIAN gives the lane in d_HADDR[1:0] (byte address
//      XOR 3, halfword XOR 2). The slaves take the big-endian offset, so it is turned back
//      here. Write strobes are lanes on both sides and pass through.
//
//      i_halt stops new transfers; with it high, o_idle says the last one has ended. The
//      board reset waits for that, so no slave is left with half a transfer.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module ip4_bus
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Reset, active low, synchronous
    input  wire           i_halt,               // Take no new transfer
    output logic          o_idle,               // No transfer is open
    //------------------------------------------//---------------------------------------
    // Fetches (r3000_caches o_mi_*)            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_i_hsel,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [1:0]    i_i_htrans,
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire  [31:0]   i_i_haddr,
    output logic [31:0]   o_i_hrdata,
    output logic          o_i_hready,
    output logic          o_i_hresp,
    //------------------------------------------//---------------------------------------
    // Loads and stores (r3000_caches o_md_*)   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_d_hsel,
    input  wire           i_d_hwrite,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [1:0]    i_d_htrans,
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire  [2:0]    i_d_hsize,
    input  wire  [31:0]   i_d_haddr,
    output logic [31:0]   o_d_hrdata,
    output logic          o_d_hready,
    output logic          o_d_hresp,
    //------------------------------------------//---------------------------------------
    // To the slaves (HWDATA and HWSTRB go      // Descriptions
    // straight from r3000_caches)              //
    //------------------------------------------//---------------------------------------
    output logic          o_mem_hsel,
    output logic          o_vme_hsel,
    output logic          o_lio_hsel,
    output logic [31:0]   o_haddr,              // Big-endian byte address
    output logic [1:0]    o_htrans,
    output logic          o_hwrite,
    output logic [2:0]    o_hsize,
    output logic          o_hready,
    input  wire  [31:0]   i_mem_hrdata,
    input  wire           i_mem_hreadyout,
    input  wire           i_mem_hresp,
    input  wire  [31:0]   i_vme_hrdata,
    input  wire           i_vme_hreadyout,
    input  wire           i_vme_hresp,
    input  wire  [31:0]   i_lio_hrdata,
    input  wire           i_lio_hreadyout,
    input  wire           i_lio_hresp
);

    logic        r_busy;                        // A data phase is open...
    logic        r_d;                           // ...for a load or store
    logic        r_mem, r_vme;                  // ...at the memory, at VME space
    logic [31:0] w_hrdata;
    logic        w_hresp;

    wire w_take   = !r_busy && !i_halt;
    wire w_take_d = w_take && i_d_hsel && i_d_htrans[1];
    wire w_take_i = w_take && i_i_hsel && i_i_htrans[1] && !w_take_d;
    wire w_is_mem = (o_haddr[31:28] == 4'h0);
    wire w_is_vme = (o_haddr[31:28] == 4'h2) || ((o_haddr[31:28] == 4'h1) && (o_haddr[27:24] != 4'hF));

    always_comb begin : p_addr
        o_haddr = i_i_haddr;
        if (w_take_d) begin
            o_haddr = i_d_haddr;
            if (i_d_hsize[1:0] == 2'd0) o_haddr[1:0] = ~i_d_haddr[1:0];
            if (i_d_hsize[1:0] == 2'd1) o_haddr[1]   = ~i_d_haddr[1];
        end
    end : p_addr

    assign o_htrans   = (w_take_d || w_take_i) ? 2'b10 : 2'b00;
    assign o_hwrite   = w_take_d && i_d_hwrite;
    assign o_hsize    = w_take_d ? i_d_hsize : 3'b010;
    assign o_mem_hsel = w_is_mem;
    assign o_vme_hsel = w_is_vme;
    assign o_lio_hsel = !w_is_mem && !w_is_vme;

    always_ff @(posedge i_clk) begin : p_owner
        if (!i_rst_n) begin
            r_busy <= 1'b0;
            r_d    <= 1'b0;
            r_mem  <= 1'b0;
            r_vme  <= 1'b0;
        end else if (r_busy) begin
            r_busy <= !o_hready;
        end else begin
            r_busy <= w_take_d || w_take_i;
            r_d    <= w_take_d;
            r_mem  <= w_is_mem;
            r_vme  <= w_is_vme;
        end
    end : p_owner

    assign o_hready   = !r_busy || (r_mem ? i_mem_hreadyout : r_vme ? i_vme_hreadyout : i_lio_hreadyout);
    assign w_hrdata   = r_mem ? i_mem_hrdata : r_vme ? i_vme_hrdata : i_lio_hrdata;
    assign w_hresp    = r_busy && (r_mem ? i_mem_hresp : r_vme ? i_vme_hresp : i_lio_hresp);
    assign o_idle     = !r_busy;

    assign o_i_hrdata = w_hrdata;
    assign o_i_hready = r_busy ? (!r_d && o_hready) : w_take_i;
    assign o_i_hresp  = !r_d && w_hresp;
    assign o_d_hrdata = w_hrdata;
    assign o_d_hready = r_busy ? (r_d && o_hready) : w_take_d;
    assign o_d_hresp  = r_d && w_hresp;

endmodule : ip4_bus
`default_nettype wire
