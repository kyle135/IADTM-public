//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        hit_sh2.sv
//  Module:      hit_sh2
//  Description:
//      Hitachi SH-2 (SH7604) CPU: the core, its 4 KB cache and its on-chip modules
//      (DIVU, FRT, WDT, DMAC, INTC, BSC, SCI, UBC). Gate 0 of the Saturn core: the port
//      list only. The body arrives at Gates 1 (instructions) and 2 (cache and modules).
//
//      SH1 = 1 gives the SH-1 instruction set, which is the SH-2's minus DMULS.L,
//      DMULU.L, MUL.L, MAC.L, DT, BF/S, BT/S, BRAF and BSRF (each raises the illegal
//      instruction exception, or the slot-illegal one in a delay slot), with the SH-1's
//      16x16 multiplier and its multiply and MAC cycle counts. It covers the core
//      only: the SH7604 cache and modules stay as they are, and an SH7034's on-chip
//      ROM, RAM and peripherals are not part of this unit.
//
//      External bus: one cycle at a time on the req/ready handshake used across the
//      Saturn core (hold req and the address, write and byte enables until ready;
//      read data valid with ready). o_bus_burst marks the four longword reads of a
//      cache line fill. A26-A0 only: A31-A27 select the cache areas inside the CPU.
//
//      Interrupts: i_irl is the level on IRL3-IRL0 (0 = none). When the CPU takes an
//      external interrupt it raises o_iack with the level; the system answers with
//      i_ivec_ready and the vector number on i_ivec (external vector fetch).
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter bit         MASTER = 1'b1,        // Reset as master (MD5 pin): 1 master
    parameter bit         SH1    = 1'b0         // 1: SH-1 instruction set and timing
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // CPU clock enable (one per SH-2 clock)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // External bus                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_bus_req,            // Cycle request
    output logic [26:0]   o_bus_adr,            // Byte address, A26-A0
    output logic          o_bus_we,             // Write
    output logic [3:0]    o_bus_be,             // Byte enables, bit 3 = D31-D24
    output logic [31:0]   o_bus_wdat,           // Write data
    output logic          o_bus_burst,          // Part of a cache line fill
    input  wire           i_bus_ready,          // Cycle done
    input  wire  [31:0]   i_bus_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // Interrupts and pins                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_irl,                // Interrupt level on IRL3-0 (0 none)
    output logic          o_iack,               // External vector fetch request
    output logic [3:0]    o_iack_lvl,           // Level being acknowledged
    input  wire           i_ivec_ready,         // Vector valid
    input  wire  [7:0]    i_ivec,               // Vector number
    input  wire           i_nmi,                // NMI pin (edge set by ICR.NMIE)
    input  wire           i_fti,                // FRT input capture pin (MINIT/SINIT)
    //------------------------------------------//---------------------------------------
    // Debug                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_pc,                 // Program counter of the last retired
    output logic          o_retire              // One clock per retired instruction
);
    // Gate 0: idle.
    assign o_bus_req  = 1'b0;
    assign o_bus_adr  = '0;
    assign o_bus_we   = 1'b0;
    assign o_bus_be   = '0;
    assign o_bus_wdat = '0;
    assign o_bus_burst = 1'b0;
    assign o_iack     = 1'b0;
    assign o_iack_lvl = '0;
    assign o_pc       = '0;
    assign o_retire   = 1'b0;

    wire unused = &{1'b0, i_clk, i_ce, i_rst_n, i_bus_ready, i_bus_rdat, i_irl,
                    i_ivec_ready, i_ivec, i_nmi, i_fti, MASTER, SH1};
endmodule
`default_nettype wire
