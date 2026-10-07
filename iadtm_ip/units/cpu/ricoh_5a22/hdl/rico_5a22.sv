//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        rico_5a22.sv
//  Module:      rico_5a22
//  Description:
//      Top level of the Ricoh 5A22, the Super Nintendo S-CPU: a custom processor
//      built around a WDC 65C816 16-bit core with an 8-bit external data bus and a
//      24-bit bank:offset address bus. It exposes the 65C816 bus-status signalling
//      (VDA/VPA cycle qualifiers, VPB vector pull, MLB memory lock, and the M/X and
//      E mode-status pins) and instantiates ricoh_5a22_core, which currently runs
//      emulation mode. The SNES integration blocks (clock divider, DMA/HDMA,
//      interrupt timing, joypad auto-read) are added incrementally as sub-modules.
//
//  Date:        2026-07-21
//---------------------------------------------------------------------------------------
`default_nettype none
module rico_5a22
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 24,                   // Address bus width in bits (bank:offset)
    parameter integer D = 8                     // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // CPU bus clock (PHI2-equivalent)
    input  wire          i_rst_n,                // [/RES] Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Bus arbitration and flow control         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_be,                  // [BE] Bus enable; low tri-states A/D/RWB
    input  wire          i_rdy,                 // [RDY] Ready; low inserts wait states
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_irq_n,               // [/IRQ] Active-low maskable interrupt
    input  wire          i_nmi_n,               // [/NMI] Active-low non-maskable interrupt
    input  wire          i_abort_n,             // [/ABORT] Active-low instruction abort
    //------------------------------------------//---------------------------------------
    // Address and data bus (A-bus)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_dat,                 // [D0-D7] Read data bus
    output logic [D-1:0] o_dat,                 // [D0-D7] Write data bus
    output logic [A-1:0] o_adr,                 // [A0-A23] Address bus (bank:offset)
    output logic         o_rd_wr_n,             // [RWB] Read (1) / write (0) strobe
    //------------------------------------------//---------------------------------------
    // Bus status qualifiers (65C816)           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_vda,                 // [VDA] Valid data address
    output logic         o_vpa,                 // [VPA] Valid program address
    output logic         o_vp_n,                // [VPB] Vector pull (active-low)
    output logic         o_ml_n,                // [MLB] Memory lock (active-low, RMW)
    output logic         o_mx,                  // [M/X] M and X flag status (multiplexed)
    output logic         o_e                    // [E] Emulation-mode status (1=emu,0=nat)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic w_ready;                              // Bus cycles complete only with RDY and BE high
    logic w_unused;                             // Sink for not-yet-consumed inputs

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // BE low stalls the core rather than tri-stating (separate read/write data buses).
    assign w_ready  = i_rdy & i_be;

    // IRQ/NMI/ABORT are sampled from Gate 7; the core is fixed at A=24, D=8.
    assign w_unused = &{1'b0, i_irq_n, i_nmi_n, i_abort_n};

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    ricoh_5a22_core u_core (
        .i_clk     (i_clk),
        .i_rst_n   (i_rst_n),
        .i_ready   (w_ready),
        .i_dat     (i_dat),
        .o_dat     (o_dat),
        .o_adr     (o_adr),
        .o_rd_wr_n (o_rd_wr_n),
        .o_vda     (o_vda),
        .o_vpa     (o_vpa),
        .o_vp_n    (o_vp_n),
        .o_ml_n    (o_ml_n),
        .o_mx      (o_mx),
        .o_e       (o_e)
    );

    // TODO: 5A22 SNES integration blocks (clock divider, DMA/HDMA, interrupt timing,
    //       joypad auto-read) as they are implemented.

endmodule : rico_5a22
`default_nettype wire
