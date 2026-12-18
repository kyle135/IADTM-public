//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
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
    parameter integer D = 8,                    // Data bus width in bits
    parameter integer TIMER_PRESCALE_CYCLES = 3072
)  (//------------------------------------------//---------------------------------------
    // Global signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [OSC] 21.47727 MHz master clock input
    output logic         o_clk_n,               // [SX] Inverted system-clock out (unconn.)
    input  wire          i_rst_n,                // [/RST] Active-low synchronous reset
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
    output wire  [  9:0] o_audio,               // Unsigned PSG mix for board conversion
    output wire signed [15:0] o_audio_left,     // PSG left, signed, after balance
    output wire signed [15:0] o_audio_right,    // PSG right
    output wire          o_st,                  // The cycle is an ST0/ST1/ST2 write
    input  wire          i_rdy                  // [RDY] Ready; low halts the CPU
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [15:0] w_cpu_adr;                     // Gate-3 logical CPU address
    logic [A-1:0] w_physical_adr;               // MMU-translated physical address
    logic [D-1:0] w_cpu_rdata;                  // CPU read data
    logic [D-1:0] w_cpu_wdata;                  // CPU write data
    logic         w_cpu_write;                  // High during CPU write cycles
    logic         w_cpu_sync;                   // Baseline opcode-fetch indicator
    logic         w_cpu_hsm;                    // HuC6280 high-speed mode
    logic         w_mpr_write;                  // TAM register-write strobe
    logic [7:0]   w_mpr_mask;                   // TAM/TMA register-select mask
    logic [7:0]   w_mpr_wdata;                  // TAM accumulator value
    logic [7:0]   w_mpr_rdata;                  // TMA selected register value
    logic         w_psg_cs;                     // PSG physical-address window select
    logic         w_timer_cs;                   // Timer physical-address window select
    logic         w_gpio_cs;                    // GPIO physical-address window select
    logic         w_internal_cs;                // Any integrated peripheral selected
    logic [7:0]   w_psg_rdata;                  // PSG CPU read value
    logic [7:0]   w_timer_rdata;                // Timer counter read value
    logic [7:0]   w_gpio_rdata;                 // Parallel-input read value
    logic [9:0]   w_psg_audio;                  // Internal PSG digital mix
    logic signed [15:0] w_psg_audio_left;       // Internal left PSG mix
    logic signed [15:0] w_psg_audio_right;      // Internal right PSG mix
    logic         w_timer_tiq_n;                // Active-low timer interrupt request
    logic         w_timer_irq_ack;              // Timer IRQ acknowledge strobe
    logic         w_external_write;             // External-bus write enable
    logic         w_unused;                     // Sink for deferred interface signals

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_clk_n   = ~i_clk;                  // Inverted system-clock output
    assign o_adr     = w_physical_adr;
    assign w_psg_cs = (w_physical_adr[20:10] == 11'h7FA);
    assign w_timer_cs = (w_physical_adr[20:10] == 11'h7FB);
    assign w_gpio_cs = (w_physical_adr[20:10] == 11'h7FC);
    assign w_internal_cs = w_psg_cs || w_timer_cs || w_gpio_cs;
    assign w_cpu_rdata = w_psg_cs ? w_psg_rdata :
                            w_timer_cs ? w_timer_rdata :
                            w_gpio_cs ? w_gpio_rdata : t_dat;
    assign w_external_write = w_cpu_write && !w_internal_cs;
    assign o_rd_n    = w_cpu_write || w_internal_cs;
    assign o_wr_n    = ~w_external_write;
    assign o_hsm     = w_cpu_hsm;
    assign o_sync    = w_cpu_sync;
    assign o_audio   = w_psg_audio;
    assign o_audio_left  = w_psg_audio_left;
    assign o_audio_right = w_psg_audio_right;

    // Sink driven-but-unread inputs to silence UNUSED lint (no functional effect;
    // removed as the datapath consumes each signal).
    assign w_unused  = &{1'b0, i_eat};

    assign t_dat = w_external_write ? w_cpu_wdata : {D{1'bz}};

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    huc_6280_mmu u_mmu (
        .i_clk              ( i_clk                  ),
        .i_rst_n             ( i_rst_n                 ),
        .i_logical_addr     ( w_cpu_adr              ),
        .i_mpr_write        ( w_mpr_write            ),
        .i_mpr_mask         ( w_mpr_mask             ),
        .i_mpr_wdata        ( w_mpr_wdata            ),
        .o_mpr_rdata        ( w_mpr_rdata            ),
        .o_physical_addr    ( w_physical_adr         ),
        .o_cer_n            ( o_cer_n                ),
        .o_ce7_n            ( o_ce7_n                ),
        .o_cek_n            ( o_cek_n                )
    );

    huc_6280_core u_baseline_core (
        .i_clk              ( i_clk                  ),
        .i_rst_n             ( i_rst_n                 ),
        .i_rdy              ( i_rdy                  ),
        .i_data             ( w_cpu_rdata            ),
        .i_irq1_n           ( i_irq1_n               ),
        .i_irq2_n           ( i_irq2_n               ),
        .i_nmi_n            ( i_nmi_n                ),
        .i_tiq_n            ( w_timer_tiq_n          ),
        .i_mpr_rdata        ( w_mpr_rdata            ),
        .o_addr             ( w_cpu_adr              ),
        .o_data             ( w_cpu_wdata            ),
        .o_write            ( w_cpu_write            ),
        .o_sync             ( w_cpu_sync             ),
        .o_hsm              ( w_cpu_hsm              ),
        .o_mpr_write        ( w_mpr_write            ),
        .o_mpr_mask         ( w_mpr_mask             ),
        .o_mpr_wdata        ( w_mpr_wdata            ),
        .o_tiq_ack          ( w_timer_irq_ack        ),
        .o_st               ( o_st                   )
    );

    huc_6280_timer #(
        .PRESCALE_CYCLES    ( TIMER_PRESCALE_CYCLES  )
    ) u_timer (
        .i_clk              ( i_clk                  ),
        .i_rst_n             ( i_rst_n                 ),
        .i_cs               ( w_timer_cs             ),
        .i_write            ( w_cpu_write            ),
        .i_addr             ( w_physical_adr[0]      ),
        .i_wdata            ( w_cpu_wdata            ),
        .i_irq_ack          ( w_timer_irq_ack        ),
        .o_rdata            ( w_timer_rdata          ),
        .o_tiq_n            ( w_timer_tiq_n          )
    );

`ifdef XILINX_ISE
    assign w_psg_rdata = 8'h00;
    assign w_psg_audio = 10'd0;
    assign w_psg_audio_left = 16'sd0;
    assign w_psg_audio_right = 16'sd0;
`else
    huc_6280_psg u_psg (
        .i_clk              ( i_clk                  ),
        .i_rst_n             ( i_rst_n                 ),
        .i_cs               ( w_psg_cs               ),
        .i_write            ( w_cpu_write            ),
        .i_addr             ( w_physical_adr[3:0]    ),
        .i_wdata            ( w_cpu_wdata            ),
        .o_rdata            ( w_psg_rdata            ),
        .o_audio            ( w_psg_audio            ),
        .o_audio_left       ( w_psg_audio_left       ),
        .o_audio_right      ( w_psg_audio_right      )
    );
`endif

    huc_6280_gpio u_gpio (
        .i_clk              ( i_clk                  ),
        .i_rst_n             ( i_rst_n                 ),
        .i_cs               ( w_gpio_cs              ),
        .i_write            ( w_cpu_write            ),
        .i_wdata            ( w_cpu_wdata            ),
        .i_gpi              ( i_gpi                  ),
        .o_rdata            ( w_gpio_rdata           ),
        .o_gpo              ( o_gpo                  )
    );

endmodule : huc6280
`default_nettype wire
