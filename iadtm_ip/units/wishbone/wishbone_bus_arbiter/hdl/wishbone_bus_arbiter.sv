//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        wishbone_bus_arbiter.sv
//  Module:      wishbone_bus_arbiter
//  Description:
//      N-master Wishbone B4 shared-bus arbiter: N masters share one slave port. A
//      master asks for the bus by raising CYC_O and keeps it for as long as CYC_O stays
//      high, so a BLOCK or RMW cycle (or a pipelined run of requests) is never split
//      between masters. When the owner drops CYC_O, the arbiter grants the next master
//      at that clock edge: round-robin from the master after the last one granted
//      (ROUND_ROBIN = 1), or the lowest-numbered requester (ROUND_ROBIN = 0). The grant
//      is registered, so
//        - a request on an idle bus is granted one clock after CYC_O rises, and
//        - the slave sees CYC_I low for at least one clock between two owners.
//      The owner's request signals (CYC, STB, WE, LOCK, ADR, DAT, SEL, TGA, TGC) go to
//      the slave through an AND-OR mux of the registered grant, so no master's inputs
//      reach another master's outputs. The slave's ACK, ERR and RTY go to the owner
//      only. Every other master sees STALL high, so a pipelined master holds STB_O
//      until it is granted, and a standard master waits for an ACK that does not come.
//      Read data is shared by all masters.
//
//      LOCK_O is forwarded to the slave while the owner's cycle is open. The grant
//      already lasts as long as CYC_O, which is what B4 asks of LOCK, so the arbiter
//      does not use LOCK itself. A master that keeps CYC_O high indefinitely keeps the
//      bus indefinitely (B4 RECOMMENDATION 3.05).
//---------------------------------------------------------------------------------------
`default_nettype none
module wishbone_bus_arbiter
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer N           = 4,          // Masters, at least 1
    parameter integer A           = 32,         // Address width
    parameter integer D           = 32,         // Data width
    parameter integer B           = D/8,        // Byte-select width
    parameter integer TGA_W       = 3,          // Address tag width
    parameter integer TGC_W       = 3,          // Cycle tag width
    parameter integer ROUND_ROBIN = 1           // 1: round-robin; 0: fixed, master 0 first
)  (//------------------------------------------//---------------------------------------
    // Global signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                 clk_i,          // Clock
    input  wire                 rst_i,          // Synchronous reset, active-high
    //------------------------------------------//---------------------------------------
    // Master ports (master i at [i*W +: W])    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [N-1:0]         m_cyc_i,        // Cycle: requests and holds the bus
    input  wire [N-1:0]         m_stb_i,        // Strobe
    input  wire [N-1:0]         m_we_i,         // Write enable
    input  wire [N-1:0]         m_lock_i,       // Lock
    input  wire [N*A-1:0]       m_addr_i,       // Address
    input  wire [N*D-1:0]       m_dat_i,        // Write data
    input  wire [N*B-1:0]       m_sel_i,        // Byte select
    input  wire [N*TGA_W-1:0]   m_tga_i,        // Address tag
    input  wire [N*TGC_W-1:0]   m_tgc_i,        // Cycle tag
    output wire [D-1:0]         m_dat_o,        // Read data, shared by all masters
    output wire [N-1:0]         m_ack_o,        // Acknowledge, owner only
    output wire [N-1:0]         m_err_o,        // Error, owner only
    output wire [N-1:0]         m_rty_o,        // Retry, owner only
    output wire [N-1:0]         m_stall_o,      // Slave stall for the owner, 1 for the rest
    output wire [N-1:0]         gnt_o,          // One-hot grant (0 when idle)
    //------------------------------------------//---------------------------------------
    // Slave port                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic                s_cyc_o,        // Cycle
    output logic                s_stb_o,        // Strobe
    output logic                s_we_o,         // Write enable
    output logic                s_lock_o,       // Lock
    output logic [A-1:0]        s_addr_o,       // Address
    output logic [D-1:0]        s_dat_o,        // Write data
    output logic [B-1:0]        s_sel_o,        // Byte select
    output logic [TGA_W-1:0]    s_tga_o,        // Address tag
    output logic [TGC_W-1:0]    s_tgc_o,        // Cycle tag
    input  wire  [D-1:0]        s_dat_i,        // Read data
    input  wire                 s_ack_i,        // Acknowledge
    input  wire                 s_err_i,        // Error
    input  wire                 s_rty_i,        // Retry
    input  wire                 s_stall_i       // Stall
);

    initial begin
        if (N < 1) $error("%m: N must be at least 1");
    end

    //-----------------------------------------------------------------------------------
    // Arbitration
    //-----------------------------------------------------------------------------------
    logic [N-1:0] gnt_r;                        // Owner, one-hot; 0 when the bus is idle
    logic [N-1:0] last_r;                       // Last master granted (round-robin start)

    function automatic logic [N-1:0] f_lowest(input logic [N-1:0] v);
        f_lowest = v & (~v + N'(1));
    endfunction

    wire          hold    = |(gnt_r & m_cyc_i);                 // owner's cycle still open
    wire [N-1:0]  above   = ~(last_r | (last_r - N'(1)));       // masters after the last grant
    wire [N-1:0]  req_rr  = m_cyc_i & above;
    wire [N-1:0]  pick    = (ROUND_ROBIN != 0 && req_rr != '0) ? f_lowest(req_rr)
                                                               : f_lowest(m_cyc_i);

    always_ff @(posedge clk_i) begin : GRANT
        if (rst_i) begin
            gnt_r  <= '0;
            last_r <= '0;
        end else if (!hold) begin
            gnt_r  <= pick;                     // 0 when no master asks
            if (m_cyc_i != '0) last_r <= pick;
        end
    end : GRANT

    //-----------------------------------------------------------------------------------
    // Owner's request to the slave
    //-----------------------------------------------------------------------------------
    logic stb_m, lock_m;

    always_comb begin : REQUEST_MUX
        s_cyc_o  = 1'b0;
        stb_m    = 1'b0;
        s_we_o   = 1'b0;
        lock_m   = 1'b0;
        s_addr_o = '0;
        s_dat_o  = '0;
        s_sel_o  = '0;
        s_tga_o  = '0;
        s_tgc_o  = '0;
        for (int i = 0; i < N; i++) begin
            s_cyc_o  = s_cyc_o  | (gnt_r[i] & m_cyc_i[i]);
            stb_m    = stb_m    | (gnt_r[i] & m_stb_i[i]);
            s_we_o   = s_we_o   | (gnt_r[i] & m_we_i[i]);
            lock_m   = lock_m   | (gnt_r[i] & m_lock_i[i]);
            s_addr_o = s_addr_o | ({A{gnt_r[i]}}     & m_addr_i[i*A +: A]);
            s_dat_o  = s_dat_o  | ({D{gnt_r[i]}}     & m_dat_i[i*D +: D]);
            s_sel_o  = s_sel_o  | ({B{gnt_r[i]}}     & m_sel_i[i*B +: B]);
            s_tga_o  = s_tga_o  | ({TGA_W{gnt_r[i]}} & m_tga_i[i*TGA_W +: TGA_W]);
            s_tgc_o  = s_tgc_o  | ({TGC_W{gnt_r[i]}} & m_tgc_i[i*TGC_W +: TGC_W]);
        end
        s_stb_o  = s_cyc_o & stb_m;
        s_lock_o = s_cyc_o & lock_m;
    end : REQUEST_MUX

    //-----------------------------------------------------------------------------------
    // Slave's response to the owner
    //-----------------------------------------------------------------------------------
    assign m_dat_o   = s_dat_i;
    assign m_ack_o   = gnt_r & {N{s_ack_i}};
    assign m_err_o   = gnt_r & {N{s_err_i}};
    assign m_rty_o   = gnt_r & {N{s_rty_i}};
    assign m_stall_o = ~gnt_r | {N{s_stall_i}};
    assign gnt_o     = gnt_r;

endmodule : wishbone_bus_arbiter
`default_nettype wire
