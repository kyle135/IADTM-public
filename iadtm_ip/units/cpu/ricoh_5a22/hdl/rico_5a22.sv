//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        rico_5a22.sv
//  Module:      rico_5a22
//  Description:
//      Top-level structural skeleton for the Ricoh 5A22, the Super Nintendo S-CPU.
//      It is a custom processor built around a WDC 65C816 16-bit core with an 8-bit
//      external data bus and a 24-bit bank:offset address bus. This baseline defines
//      the external interface and the 65C816 bus-status signalling (VDA/VPA cycle
//      qualifiers, VPB vector pull, MLB memory lock, and the M/X and E mode-status
//      pins). The internal datapath and SNES integration blocks (clock divider,
//      DMA/HDMA, interrupt timing, joypad auto-read) are added incrementally as
//      sub-modules.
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
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Reset-state values for the 65C816 mode/status outputs. On /RES the core enters
    // 6502 emulation mode with an 8-bit accumulator/index (E = M = X = 1); the bus idles
    // with no valid address (VDA = VPA = 0) and read asserted (RWB = 1).
    localparam logic RESET_E  = 1'b1;           // Emulation mode active after reset
    localparam logic RESET_MX = 1'b1;           // M and X flags set (8-bit) after reset

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic w_unused;                             // Sink for not-yet-consumed inputs (skeleton)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // TODO: replace these skeleton tie-offs once the 65C816 datapath and SNES
    //       integration sub-modules drive the external bus. The values below hold the
    //       interface in its safe post-reset idle state.
    assign o_adr     = '0;                      // Address bus idle
    assign o_dat     = '0;                      // Write data idle
    assign o_rd_wr_n = 1'b1;                    // Bus idles in read
    assign o_vda     = 1'b0;                    // No valid data address
    assign o_vpa     = 1'b0;                    // No valid program address
    assign o_vp_n    = 1'b1;                    // Vector pull inactive
    assign o_ml_n    = 1'b1;                    // Memory lock inactive
    assign o_mx      = RESET_MX;                // M/X status (8-bit after reset)
    assign o_e       = RESET_E;                 // Emulation-mode status after reset

    // Sink driven-but-unread inputs to silence UNUSED lint (no functional effect;
    // removed as the datapath consumes each signal).
    assign w_unused  = &{1'b0, i_clk, i_rst_n, i_be, i_rdy, i_irq_n, i_nmi_n,
                         i_abort_n, i_dat};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // TODO: architectural state (PC/PBR/DBR, A/X/Y, S, D, P) implemented as
    //       always_ff-based sub-modules, with a synchronous active-low reset per
    //       CODING_STANDARDS.md sections 6 and 11.

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // TODO: instantiate the 65C816 core datapath (instruction fetch/decode, ALU,
    //       register file, address generator, bus interface) and the 5A22 SNES
    //       integration blocks (clock divider, DMA/HDMA, interrupt timing, joypad
    //       auto-read) as they are implemented.

endmodule : rico_5a22
`default_nettype wire
