//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        huc6280.sv
//  Module:      huc6280
//  Description:
//      Top-level structural skeleton for the Hudson Soft HuC6280, the CMOS 8-bit CPU
//      of the PC Engine / TurboGrafx-16. It couples a WDC 65C02-derived core with an
//      on-chip memory management unit (eight 8-bit MPRs mapping the 16-bit logical
//      space into a 21-bit / 2 MB physical space), a 6-channel programmable sound
//      generator, an interval timer, and an 8-bit parallel I/O port. This baseline
//      defines the external interface (21-bit physical address bus, 8-bit data bus,
//      chip-enable decode, interrupt and flow-control pins); the internal datapath and
//      integrated peripherals are added incrementally as sub-modules.
//
//  Date:        2026-07-21
//---------------------------------------------------------------------------------------
`default_nettype none
module huc6280
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 21,                   // Physical address bus width in bits
    parameter integer D = 8                     // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Global signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [OSC] 21.47727 MHz master clock input
    output logic         o_clk_n,               // [SX] Inverted system-clock out (unconn.)
    input  wire          i_rstn,                // [/RST] Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Chip selects                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_cer_n,               // [/CER] Work-RAM enable (banks $F8-$FB)
    output logic         o_ce7_n,               // [/CE7] HuC6270 VDC enable ($FF:$0000-03FF)
    output logic         o_cek_n,               // [/CEK] HuC6260 VCE enable ($FF:$0400-07FF)
    //------------------------------------------//---------------------------------------
    // CPU bus                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [A-1:0] o_adr,                 // [PA0-PA20] 21-bit physical address bus
    inout  wire  [D-1:0] t_dat,                 // [D0-D7] Bidirectional data bus
    output logic         o_rd_n,                // [/RD] Read strobe (active-low)
    output logic         o_wr_n,                // [/WR] Write strobe (active-low)
    //------------------------------------------//---------------------------------------
    // Parallel I/O port                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  7:0] i_gpi,                 // [K0-K7] Input, $FF:$1000-$13FF read
    output logic [  7:0] o_gpo,                 // [O0-O7] Output, $FF:$1000-$13FF write
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_irq1_n,              // [/IRQ1] Maskable interrupt from the VDC
    input  wire          i_irq2_n,              // [/IRQ2] Maskable interrupt (HuCard/expn.)
    input  wire          i_nmi_n,               // [/NMI] Non-maskable interrupt (expansion)
    //------------------------------------------//---------------------------------------
    // Flow control                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  3:0] i_eat,                 // [/EAT,/EA3..1] CPU test inputs (U-bus)
    output logic         o_hsm,                 // [HSM] High-speed mode active (7.16 MHz)
    output logic         o_sync,                // [SYNC] Asserted during opcode fetch
    input  wire          i_rdy                  // [RDY] Ready; low halts the CPU
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [15:0] w_cpu_adr;                     // Gate-3 logical CPU address
    logic [D-1:0] w_cpu_rdata;                  // CPU read data
    logic [D-1:0] w_cpu_wdata;                  // CPU write data
    logic         w_cpu_write;                  // High during CPU write cycles
    logic         w_cpu_sync;                   // Baseline opcode-fetch indicator
    logic         w_cpu_hsm;                    // HuC6280 high-speed mode
    logic         w_unused;                     // Sink for deferred peripheral inputs

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_clk_n   = ~i_clk;                  // Inverted system-clock output
    assign o_adr     = {{(A-16){1'b0}}, w_cpu_adr};
    assign w_cpu_rdata = t_dat;
    assign o_rd_n    =  w_cpu_write;
    assign o_wr_n    = ~w_cpu_write;
    assign o_cer_n   = 1'b1;                    // Work-RAM chip enable deasserted
    assign o_ce7_n   = 1'b1;                    // VDC chip enable deasserted
    assign o_cek_n   = 1'b1;                    // VCE chip enable deasserted
    assign o_gpo     = '0;                      // I/O port output idle
    assign o_hsm     = w_cpu_hsm;
    assign o_sync    = w_cpu_sync;

    // Sink driven-but-unread inputs to silence UNUSED lint (no functional effect;
    // removed as the datapath consumes each signal).
    assign w_unused  = &{1'b0, i_eat, i_gpi};

    genvar data_bit;
    generate
        for (data_bit = 0; data_bit < D; data_bit = data_bit + 1) begin : DATA_BUS_DRIVERS
            bufif1 u_write_driver(t_dat[data_bit], w_cpu_wdata[data_bit], w_cpu_write);
        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // TODO: architectural state (PC, A/X/Y, S, P), the eight MMU MPR registers, and the
    //       timer/PSG state implemented as always_ff-based sub-modules, with a
    //       synchronous active-low reset per CODING_STANDARDS.md sections 6 and 11.

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    huc_6280_core u_baseline_core (
        .i_clk              ( i_clk                  ),
        .i_rstn             ( i_rstn                 ),
        .i_rdy              ( i_rdy                  ),
        .i_data             ( w_cpu_rdata            ),
        .i_irq1_n           ( i_irq1_n               ),
        .i_irq2_n           ( i_irq2_n               ),
        .i_nmi_n            ( i_nmi_n                ),
        .i_tiq_n            ( 1'b1                   ),
        .o_addr             ( w_cpu_adr              ),
        .o_data             ( w_cpu_wdata            ),
        .o_write            ( w_cpu_write            ),
        .o_sync             ( w_cpu_sync             ),
        .o_hsm              ( w_cpu_hsm              )
    );

endmodule : huc6280
`default_nettype wire
