//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        hit_sh2.sv
//  Module:      hit_sh2
//  Description:
//      Hitachi SH-2 (SH7604): the CPU core (hit_sh2_core) and its on-chip modules,
//      built up at Saturn Gate 2 (units/cpu/hit_sh2/doc/HIT_SH2_GATE2.md). So far: the
//      interrupt controller (hit_sh2_intc) and the division unit (hit_sh2_divu). The
//      cache, FRT, WDT, DMAC, BSC registers and the UBC and SCI stubs follow; until
//      then their registers read 0 and ignore writes.
//
//      The core's on-chip register accesses (H'FFFFFE00-FFFFFFFF) come out on its
//      peripheral port; every module decodes its own addresses, drives 0 on the read
//      data when not addressed, and may hold ready low while it is busy.
//
//      External bus: one cycle at a time on the req/ready handshake used across the
//      Saturn core (hold req and the address, write and byte enables until ready;
//      read data valid with ready; ready may come in the clock req is raised, as a
//      cache hit does). o_bus_burst marks the four longword reads of a cache line
//      fill. A26-A0 only: A31-A27 select the cache areas inside the CPU.
//
//      Interrupts: i_irl is the level on IRL3-IRL0 (0 = none). When the CPU takes an
//      external interrupt with ICR.VECMD = 1 it raises o_iack with the level; the
//      system answers with i_ivec_ready and the vector number on i_ivec.
//  Date:        2026-12-13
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
    output logic [31:0]   o_pc,                 // Program counter of the last executed
    output logic          o_retire              // One clock per executed instruction
);
    //-----------------------------------------------------------------------------------
    // Peripheral bus
    //-----------------------------------------------------------------------------------
    logic         pb_req, pb_we, pb_ready;
    logic [8:0]   pb_adr;
    logic [3:0]   pb_be;
    logic [31:0]  pb_wdat, pb_rdat;
    logic [31:0]  intc_rdat, divu_rdat;
    logic         divu_ready;

    assign pb_rdat  = intc_rdat | divu_rdat;
    assign pb_ready = divu_ready;

    // Interrupts
    logic         nmie, vecmd, mreq;
    logic [3:0]   mlvl, msrc;
    logic [7:0]   mvec;
    logic [11:0]  mod_req;
    logic         divu_req;
    logic [6:0]   divu_vec;
    assign mod_req = {11'h0, divu_req};

    //-----------------------------------------------------------------------------------
    // CPU core
    //-----------------------------------------------------------------------------------
    hit_sh2_core #(
        .SH1            ( SH1           )
    ) u_core (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .o_bus_req      ( o_bus_req     ),
        .o_bus_adr      ( o_bus_adr     ),
        .o_bus_we       ( o_bus_we      ),
        .o_bus_be       ( o_bus_be      ),
        .o_bus_wdat     ( o_bus_wdat    ),
        .o_bus_burst    ( o_bus_burst   ),
        .i_bus_ready    ( i_bus_ready   ),
        .i_bus_rdat     ( i_bus_rdat    ),
        .o_pb_req       ( pb_req        ),
        .o_pb_adr       ( pb_adr        ),
        .o_pb_we        ( pb_we         ),
        .o_pb_be        ( pb_be         ),
        .o_pb_wdat      ( pb_wdat       ),
        .i_pb_ready     ( pb_ready      ),
        .i_pb_rdat      ( pb_rdat       ),
        .i_nmie         ( nmie          ),
        .i_vecmd        ( vecmd         ),
        .i_mreq         ( mreq          ),
        .i_mlvl         ( mlvl          ),
        .i_mvec         ( mvec          ),
        .i_msrc         ( msrc          ),
        .i_irl          ( i_irl         ),
        .o_iack         ( o_iack        ),
        .o_iack_lvl     ( o_iack_lvl    ),
        .i_ivec_ready   ( i_ivec_ready  ),
        .i_ivec         ( i_ivec        ),
        .i_nmi          ( i_nmi         ),
        .o_pc           ( o_pc          ),
        .o_retire       ( o_retire      )
    );

    //-----------------------------------------------------------------------------------
    // Interrupt controller
    //-----------------------------------------------------------------------------------
    hit_sh2_intc u_intc (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .i_pb_req       ( pb_req        ),
        .i_pb_adr       ( pb_adr        ),
        .i_pb_we        ( pb_we         ),
        .i_pb_be        ( pb_be         ),
        .i_pb_wdat      ( pb_wdat       ),
        .o_pb_rdat      ( intc_rdat     ),
        .i_nmi          ( i_nmi         ),
        .o_nmie         ( nmie          ),
        .o_vecmd        ( vecmd         ),
        .i_req          ( mod_req       ),
        .i_vec_divu     ( divu_vec      ),
        .o_mreq         ( mreq          ),
        .o_mlvl         ( mlvl          ),
        .o_mvec         ( mvec          ),
        .o_msrc         ( msrc          )
    );

    //-----------------------------------------------------------------------------------
    // Division unit
    //-----------------------------------------------------------------------------------
    hit_sh2_divu u_divu (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .i_pb_req       ( pb_req        ),
        .i_pb_adr       ( pb_adr        ),
        .i_pb_we        ( pb_we         ),
        .i_pb_be        ( pb_be         ),
        .i_pb_wdat      ( pb_wdat       ),
        .o_pb_rdat      ( divu_rdat     ),
        .o_pb_ready     ( divu_ready    ),
        .o_req          ( divu_req      ),
        .o_vec          ( divu_vec      )
    );

    wire unused = &{1'b0, MASTER, i_fti};
endmodule
`default_nettype wire
