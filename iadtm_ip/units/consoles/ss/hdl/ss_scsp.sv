//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_scsp.sv
//  Module:      ss_scsp
//  Description:
//      Sound subsystem: the SCSP (YMF292: 32 slots, DSP, timers, DMA) and its sound CPU,
//      the 68EC000, here mot_68000. Sound RAM (512 KB) is outside the module on one
//      memory port (the board puts it in DDR); the 68000, the slots, the DSP and the
//      B-bus all reach it through the SCSP.
//
//      The 68000 is held in reset until the SMPC's SNDON (i_snd_on), as on the console.
//
//      Gate 0: the port list and the 68000 instance. B-bus cycles finish at once and
//      read 0; the 68000's bus is never acknowledged (it stays in reset); silence.
//      The SCSP is Gate 7.
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scsp
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce_scsp,            // SCSP clock enable (22.5792 MHz)
    input  wire           i_ce_68k,             // 68000 bus-state enable (11.2896 MHz)
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_snd_on,             // SMPC SNDON: release the 68000
    //------------------------------------------//---------------------------------------
    // B-bus (sound RAM, registers)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_b_req,              // Cycle request
    input  wire           i_b_sel,              // 0 sound RAM, 1 registers
    input  wire  [18:0]   i_b_ofs,              // Offset in the window
    input  wire           i_b_we,               // Write
    input  wire  [3:0]    i_b_be,               // Byte enables
    input  wire  [31:0]   i_b_wdat,             // Write data
    output logic          o_b_ready,            // Cycle done
    output logic [31:0]   o_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // Sound RAM port                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,            // Cycle request
    output logic [18:0]   o_mem_adr,            // Byte address
    output logic          o_mem_we,             // Write
    output logic [1:0]    o_mem_be,             // Byte enables (16-bit)
    output logic [15:0]   o_mem_wdat,           // Write data
    input  wire           i_mem_ready,          // Cycle done
    input  wire  [15:0]   i_mem_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // CD audio in (EXTS)                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cdda_ce,            // One stereo sample
    input  wire  [15:0]   i_cdda_l,             // Left
    input  wire  [15:0]   i_cdda_r,             // Right
    //------------------------------------------//---------------------------------------
    // Audio out and interrupt                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_smp_ce,             // One 44.1 kHz stereo sample
    output logic [15:0]   o_l,                  // Left
    output logic [15:0]   o_r,                  // Right
    output logic          o_irq                 // Sound request to the SCU
);
    //-----------------------------------------------------------------------------------
    // Sound CPU
    //-----------------------------------------------------------------------------------
    tri   [15:0] w_dat;                         // 68000 data bus
    tri1         w_halt_n;                      // /HALT, pulled up
    logic        w_as_n, w_rd_wr_n, w_uds_n, w_lds_n;
    logic [23:1] w_adr;
    logic [2:0]  w_fc;

    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000 u_mot_68000
    (   .i_clk      ( i_clk               ),
        .i_rst_n    ( i_rst_n && i_snd_on ),
        .i_ce       ( i_ce_68k            ),
        .o_rst_n    (                     ),
        .o_as_n     ( w_as_n              ),
        .o_rd_wr_n  ( w_rd_wr_n           ),
        .o_uds_n    ( w_uds_n             ),
        .o_lds_n    ( w_lds_n             ),
        .i_dtack_n  ( 1'b1                ),  // Gate 7: the SCSP's bus interface
        .o_adr      ( w_adr               ),
        .t_dat      ( w_dat               ),
        .o_fc       ( w_fc                ),
        .i_ipl_n    ( 3'b111              ),  // Gate 7: SCSP interrupts
        .i_berr_n   ( 1'b1                ),
        .t_halt_n   ( w_halt_n            ),
        .i_br_n     ( 1'b1                ),
        .o_bg_n     (                     ),
        .i_bgack_n  ( 1'b1                ),
        .o_e        (                     ),
        .o_vma_n    (                     ),
        .i_vpa_n    ( 1'b1                ),
        .o_clk      (                     ),
        .o_bus_oe_n (                     ));
    /* verilator lint_on PINCONNECTEMPTY */

    //-----------------------------------------------------------------------------------
    // Gate 0: idle
    //-----------------------------------------------------------------------------------
    assign o_b_ready  = i_b_req;
    assign o_b_rdat   = '0;
    assign o_mem_req  = 1'b0;
    assign o_mem_adr  = '0;
    assign o_mem_we   = 1'b0;
    assign o_mem_be   = '0;
    assign o_mem_wdat = '0;
    assign o_smp_ce   = 1'b0;
    assign o_l        = '0;
    assign o_r        = '0;
    assign o_irq      = 1'b0;

    wire unused = &{1'b0, i_ce_scsp, i_b_sel, i_b_ofs, i_b_we, i_b_be, i_b_wdat,
                    i_mem_ready, i_mem_rdat, i_cdda_ce, i_cdda_l, i_cdda_r, w_as_n,
                    w_rd_wr_n, w_uds_n, w_lds_n, w_adr, w_fc, w_dat, w_halt_n};
endmodule
`default_nettype wire
