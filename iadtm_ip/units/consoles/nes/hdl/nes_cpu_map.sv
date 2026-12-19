// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_cpu_map.sv
//  Module:      nes_cpu_map
//  Description:
//      Minimal NES CPU memory map wrapper for a 6502 core.
//      Implemented regions:
//        - 2 KB internal RAM mirrored at $0000-$1FFF
//        - PPU register window mirrored at $2000-$3FFF
//        - APU register window at $4000-$4015/$4017
//        - Joypad I/O at $4016/$4017
//        - Mapper-selected PRG ROM at $8000-$FFFF
//
// Architecture Note:
// This module is the CPU-facing interconnect for the NES memory map.
// The 6502 core only drives address, read/write direction, and write data.
// Here we decode those signals and route each access to one logical region:
//   1) $0000-$1FFF : 2KB internal RAM mirrored repeatedly
//   2) $2000-$3FFF : PPU register window (8 registers mirrored)
//   3) $4016/$4017 : joypad serial interfaces
//   4) $8000-$FFFF : mapper-selected PRG ROM bytes
//
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
`include "nes_runtime_cart.svh"
`include "nes_mmc5.svh"
`include "nes_mmc2.svh"
module nes_cpu_map
(   //----------------------------------------------//-----------------------------------
    // Global Signals                               // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire        i_clk,                       // Clock input
    input  wire        i_rst_n,                     // Active low reset input
    //----------------------------------------------//-----------------------------------
    // CPU Interface                                // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire [15:0] i_cpu_adr,                   // CPU address bus
    input  wire        i_cpu_rd_wr_n,               // CPU read/write direction (1=read, 0=write)
    input  wire [7:0]  i_cpu_wdat,                  // CPU write data bus
    output logic [7:0] o_cpu_rdat,                  // CPU read data bus
    output logic       o_cpu_rdy_n,                 // Active low while OAM DMA owns the bus
    //----------------------------------------------//-----------------------------------
    // Joy Pad                                      // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire [7:0]  i_joypad1_buttons,           // Joypad 1 button states
    input  wire [7:0]  i_joypad2_buttons,           // Joypad 2 button states
    input  wire        i_ppu_vblank,                // PPU VBlank signal
    input  wire        i_ppu_vbl_first_dot,         // vblank began in the first dot of a CPU cycle
    input  wire        i_ppu_vblend_first_dot,      // vblank ended in the first dot of a CPU cycle
    input  wire [4:0]  i_ppu_scroll_ev,             // The 2C02's steps of v in this CPU cycle (nes_ppu_regs)
    input wire        i_ppu_a12,                   // PPU pattern-fetch A12 for MMC3 IRQ clocking
    input  wire        i_ppu_sprite0_hit,            // PPU sprite 0 hit status
    input  wire        i_ppu_sprite_overflow,        // PPU sprite overflow status
    input  wire [7:0]  i_ppu_dat_in,                // PPU data bus
    input  wire [7:0]  i_ppu_dat_underlay,          // PPU data underlay bus
    output wire        o_cpu_nmi_n,                 // Active low NMI output to CPU
    output wire        o_cpu_irq_n,                 // Active low combined APU/MMC3 IRQ output
    //----------------------------------------------//-----------------------------------
    // Pixel Processing Unit (PPU) Register Bank    // Descriptions
    //----------------------------------------------//-----------------------------------
    output logic [7:0] o_ppu_ctrl,                  // PPU control register
    output logic [7:0] o_ppu_mask,                  // PPU mask register
    output logic [7:0] o_ppu_scroll_x,              // PPU scroll X register
    output logic [7:0] o_ppu_scroll_y,              // PPU scroll Y register
    output logic [7:0] o_ppu_adr_hi,                // PPU address high register
    output logic [7:0] o_ppu_adr_lo,                // PPU address low register
    output logic [7:0] o_ppu_dat_out,               // PPU data output register
    output logic       o_ppu_dat_wr,                // PPU data write strobe
    output logic       o_ppu_bus_a12,               // v[12], PPU bus A12 when not rendering
    output logic [14:0] o_ppu_v,                    // v, the 2C02's scroll counter and PPUDATA address
    output logic       o_ppu_oam_wr,                // PPU OAM write strobe
    output logic [7:0] o_ppu_oam_adr,               // PPU OAM address register
    output logic [7:0] o_ppu_oam_dat,               // PPU OAM data register
    //----------------------------------------------//-----------------------------------
    // Audio Processing Unit (APU) Register Bank    // Descriptions
    //----------------------------------------------//-----------------------------------
    output logic       o_apu_beep,                  // APU beep output
    output logic [7:0] o_apu_level,                 // APU audio level output
    output logic [4:0] o_cart_chr_bank0,
    output logic [4:0] o_cart_chr_bank1,
    output logic [1:0] o_cart_mirror_mode,
    output logic       o_cart_mapper1_active,
    output logic       o_cart_chr_4k_mode
    ,output logic [4:0] o_cart_mapper3_chr_bank
    ,output logic       o_cart_mapper3_active
    ,output logic [7:0] o_cart_mapper4_chr_bank0_2k
    ,output logic [7:0] o_cart_mapper4_chr_bank1_2k
    ,output logic [7:0] o_cart_mapper4_chr_bank2_1k
    ,output logic [7:0] o_cart_mapper4_chr_bank3_1k
    ,output logic [7:0] o_cart_mapper4_chr_bank4_1k
    ,output logic [7:0] o_cart_mapper4_chr_bank5_1k
    ,output logic       o_cart_mapper4_chr_2k_mode
    ,output logic       o_cart_mapper4_active
    // MMC5 (mapper 5; zero for other mappers)
    ,input  wire  [8:0] i_ppu_scanline              // 2C02 scanline, for the MMC5 scanline IRQ
    ,input  wire  [7:0] i_cart_exram_rdat           // ExRAM byte at o_cart_exram_adr
    ,output wire        o_cart_exram_wr             // ExRAM write strobe (CPU clock)
    ,output wire  [9:0] o_cart_exram_adr            // ExRAM address (CPU bus)
    ,output wire  [7:0] o_cart_exram_wdat           // ExRAM write data
    ,output wire  [`NES_MMC5_W-1:0] o_cart_mmc5     // MMC5 state bus
    ,output wire  [`NES_MMC2_W-1:0] o_cart_mmc2     // MMC2 CHR banks (mapper 9; zero for others)
    `NES_EXT_PRG_PORTS
    `NES_RT_PORTS
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // Internal RAM and PRG ROM read data buses.    //-----------------------------------
    wire  [ 7:0] r_ram_rdat;                        // RAM read data bus
    logic [ 7:0] r_open_bus;                        // Open bus value (last CPU write or read)
    logic [ 7:0] r_prg_rdat;                        // Cartridge PRG read data bus
    logic        w_cart_sel;                         // Cartridge claims current bus address
    logic [ 4:0] w_cart_chr_bank0;
    logic [ 4:0] w_cart_chr_bank1;
    logic [ 1:0] w_cart_mirror_mode;
    logic        w_cart_mapper1_active;
    logic        w_cart_chr_4k_mode;
    logic [4:0]  w_cart_mapper3_chr_bank;
    logic        w_cart_mapper3_active;
    logic [15:0] w_bus_adr;                         // CPU bus address after DMA overrides
    logic [ 7:0] w_bus_rdat;                        // CPU bus read data after DMA overrides
    // CPU read/write split signals                 //------------------------------------
    logic        w_cpu_raw_wr;                      // Raw CPU write signal (1=write, 0=read)
    logic        w_cpu_rd;                          // CPU read signal (1=read, 0=write)
    logic        w_cpu_wr;                          // CPU write signal (1=write, 0=read)
    // Pixel Processing Unit (PPU)                  //-----------------------------------
    logic        w_ppu_sel;                         // PPU register space select
    logic [ 2:0] w_ppu_reg;                         // PPU register index (mirrored)
    logic        w_ppu_rd;                          // PPU register read strobe
    logic        w_dma_rd;                          // OAM DMA read cycle
    logic        w_ppu_wr;                          // PPU register write strobe
    logic [ 7:0] w_ppu_rdat;                        // PPU register read data bus
    // Audio Processing Unit (APU)                  //-----------------------------------
    logic        w_apu_rd;                          // APU register read strobe
    logic        w_apu_wr;                          // APU register write strobe
    logic [ 4:0] w_apu_reg;                         // APU register index
    logic [ 7:0] w_apu_rdat;                        // APU register read data bus
    logic        w_apu_irq_n;                       // Active low IRQ output from APU
    logic        w_cart_mapper4_irq_n;              // Active low IRQ output from MMC3
    logic [7:0]  w_cart_mapper4_chr_bank0_2k;
    logic [7:0]  w_cart_mapper4_chr_bank1_2k;
    logic [7:0]  w_cart_mapper4_chr_bank2_1k;
    logic [7:0]  w_cart_mapper4_chr_bank3_1k;
    logic [7:0]  w_cart_mapper4_chr_bank4_1k;
    logic [7:0]  w_cart_mapper4_chr_bank5_1k;
    logic        w_cart_mapper4_chr_2k_mode;
    logic        w_cart_mapper4_active;
    // Joypad I/O                                   //-----------------------------------
    logic        w_joy_strobe;                      // Joypad strobe signal (1=strobe, 0=shift)
    logic        w_joy1_rd_pulse;                   // Joypad 1 read pulse (1=read, 0=idle)
    logic        w_joy2_rd_pulse;                   // Joypad 2 read pulse (1=read, 0=idle)
    logic        w_joy1_dat;                        // Joypad 1 serial data output (1=button pressed, 0=button released)
    logic        w_joy2_dat;                        // Joypad 2 serial data output (1=button pressed, 0=button released)
    // OAM DMA and DMC DMA                          //-----------------------------------
    logic        r_dma_wr_held;                     // OAM DMA write strobe held flag
    logic        r_cpu_cycle_odd;                   // Free-running CPU cycle parity
    logic        w_dma_start;                       // OAM DMA start strobe (1=start, 0=idle)
    logic        w_dma_act;                         // OAM DMA active flag (1=active, 0=idle)
    logic [15:0] w_dma_src_adr;                     // OAM DMA source address (page << 8)
    logic        w_dma_oam_wr;                      // OAM DMA write strobe (1=write, 0=idle)
    logic [ 7:0] w_dma_oam_adr;                     // OAM DMA address (0-255)
    logic [ 7:0] w_dma_oam_dat;                     // OAM DMA data (from source page)
    logic        w_dmc_dma_req;                     // DMC DMA request strobe (1=request, 0=idle)
    logic        w_dmc_dma_load;                    // DMC DMA request is a load ($4015)
    logic        w_dmc_dma_get;                     // DMC DMA get cycle (its own bus read)
    logic        w_alias_sel;                       // Get cycle while the CPU reads $4000-$401F
    logic [15:0] w_reg_adr;                         // Address the 2A03's internal registers decode
    logic        w_joy1_rd;                         // $4016 read in this cycle
    logic        w_joy2_rd;                         // $4017 read in this cycle
    logic        r_joy1_rd;                         // $4016 read in the last cycle
    logic        r_joy2_rd;                         // $4017 read in the last cycle
    logic [15:0] w_dmc_dma_adr;                     // DMC DMA source address (from APU)
    logic        w_dmc_dma_act;                     // DMC DMA active flag (1=active, 0=idle)
    logic [15:0] w_dmc_dma_bus_adr;                 // DMC DMA bus address (from source page)
    logic        w_dmc_dma_valid;                   // DMC DMA data valid flag (1=valid, 0=invalid)
    logic [ 7:0] w_dmc_dma_dat;                     // DMC DMA data (from source page)
    logic        w_ppu_oam_wr;                      // PPU OAM write strobe (1=write, 0=idle)
    logic [ 7:0] w_ppu_oam_adr;                     // PPU OAM address (0-255)
    logic [ 7:0] w_ppu_oam_dat;                     // PPU OAM data (from CPU or DMA)

    assign o_cart_chr_bank0 = w_cart_chr_bank0;
    assign o_cart_chr_bank1 = w_cart_chr_bank1;
    assign o_cart_mirror_mode = w_cart_mirror_mode;
    assign o_cart_mapper1_active = w_cart_mapper1_active;
    assign o_cart_chr_4k_mode = w_cart_chr_4k_mode;
    assign o_cart_mapper3_chr_bank = w_cart_mapper3_chr_bank;
    assign o_cart_mapper3_active = w_cart_mapper3_active;
    assign o_cart_mapper4_chr_bank0_2k = w_cart_mapper4_chr_bank0_2k;
    assign o_cart_mapper4_chr_bank1_2k = w_cart_mapper4_chr_bank1_2k;
    assign o_cart_mapper4_chr_bank2_1k = w_cart_mapper4_chr_bank2_1k;
    assign o_cart_mapper4_chr_bank3_1k = w_cart_mapper4_chr_bank3_1k;
    assign o_cart_mapper4_chr_bank4_1k = w_cart_mapper4_chr_bank4_1k;
    assign o_cart_mapper4_chr_bank5_1k = w_cart_mapper4_chr_bank5_1k;
    assign o_cart_mapper4_chr_2k_mode = w_cart_mapper4_chr_2k_mode;
    assign o_cart_mapper4_active = w_cart_mapper4_active;
    assign o_cart_exram_adr  = w_bus_adr[9:0];
    assign o_cart_exram_wdat = i_cpu_wdat;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // Read/write split from R/W# pin convention used by this 6502 core:
    //   1 -> read cycle, 0 -> write cycle.
    // DMC DMA (nes_dmc_dma) halts the CPU only on a read. In its halt, dummy and
    // alignment cycles the halted CPU's read stays on the bus and is a read like any
    // other (a $2007 read increments v again, a $4016 read clocks the pad, ...); only
    // the get cycle reads the sample address. The CPU never writes while it is halted.
    assign w_cpu_raw_wr = ~i_cpu_rd_wr_n;
    assign w_cpu_rd = i_cpu_rd_wr_n & ~w_dma_act & ~w_dmc_dma_get;
    assign w_cpu_wr = w_cpu_raw_wr & ~w_dma_act & ~w_dmc_dma_act;
    assign w_bus_adr = w_dma_act ? w_dma_src_adr :
                        w_dmc_dma_get ? w_dmc_dma_bus_adr : i_cpu_adr;
    // The 2A03 decodes its own registers from address bits 15-5 of the CPU core and
    // bits 4-0 of the DMA address, so a get cycle while the halted CPU reads
    // $4000-$401F also reads register $4000 + (sample address & $1F) (nesdev "DMA").
    assign w_alias_sel = w_dmc_dma_get && (i_cpu_adr[15:5] == 11'h200) && i_cpu_rd_wr_n;
    assign w_reg_adr   = w_alias_sel ? {11'h200, w_dmc_dma_bus_adr[4:0]} : i_cpu_adr;
    // A $4014 write cannot meet a DMC DMA: the DMC halts the CPU only on a read, and
    // the CPU issues no write while it is halted.
    assign w_dma_start = w_cpu_raw_wr && (i_cpu_adr == 16'h4014) &&
                         !r_dma_wr_held && !w_dma_act;
    assign o_cpu_rdy_n = ~(w_dma_act || w_dmc_dma_act);
    assign o_cpu_irq_n = w_apu_irq_n & w_cart_mapper4_irq_n;
    assign o_ppu_oam_wr = w_dma_act ? w_dma_oam_wr : w_ppu_oam_wr;
    assign o_ppu_oam_adr = w_dma_act ? w_dma_oam_adr : w_ppu_oam_adr;
    assign o_ppu_oam_dat = w_dma_act ? w_dma_oam_dat : w_ppu_oam_dat;

    // PPU register space selection and mirrored sub-register index extraction.
    // i_cpu_adr[2:0] maps to $2000..$2007 regardless of upper mirrored bits.
    // Decoded from the bus address, so an OAM DMA read from $2000-$3FFF reads the PPU
    // register it addresses, with its side effects ($2007 increments, $2002 clears).
    assign w_ppu_sel = (w_bus_adr >= 16'h2000) && (w_bus_adr <= 16'h3FFF);
    assign w_ppu_reg = w_bus_adr[2:0];
    assign w_ppu_rd  = w_ppu_sel & (w_cpu_rd | w_dma_rd);
    assign w_ppu_wr  = w_ppu_sel & w_cpu_wr;

    assign w_apu_reg = w_reg_adr[4:0];
    assign w_apu_rd  = (w_cpu_rd | w_alias_sel) & (w_reg_adr == 16'h4015);
    assign w_apu_wr  = w_cpu_wr & (((i_cpu_adr >= 16'h4000) && (i_cpu_adr <= 16'h4013)) ||
                                   (i_cpu_adr == 16'h4015) || (i_cpu_adr == 16'h4017));

    // Joypad ports are read-driven shift interfaces. The 2A03 holds a port's /OE low
    // through consecutive reads of it, so a controller sees one clock per run of reads
    // (DMC DMA repeats a halted $4016 read; the get cycle ends the run unless it aliases
    // to the same port).
    assign w_joy1_rd = (w_cpu_rd | w_alias_sel) & (w_reg_adr == 16'h4016);
    assign w_joy2_rd = (w_cpu_rd | w_alias_sel) & (w_reg_adr == 16'h4017);
    assign w_joy1_rd_pulse = w_joy1_rd & ~r_joy1_rd;
    assign w_joy2_rd_pulse = w_joy2_rd & ~r_joy2_rd;

    always_comb begin
        w_bus_rdat = r_open_bus;

        // Priority-ordered read mux. This deterministic order is part of the
        // software-visible contract and should be changed only intentionally.
        if (w_bus_adr <= 16'h1FFF) begin
            w_bus_rdat = r_ram_rdat;
        end else if ((w_bus_adr >= 16'h2000) && (w_bus_adr <= 16'h3FFF)) begin
            w_bus_rdat = w_ppu_rdat;
        end else if (w_bus_adr == 16'h4015) begin
            w_bus_rdat = w_apu_rdat;
        end else if (w_bus_adr == 16'h4016) begin
            w_bus_rdat = {r_open_bus[7:1], w_joy1_dat};
        end else if (w_bus_adr == 16'h4017) begin
            w_bus_rdat = {r_open_bus[7:1], w_joy2_dat};
        end else if (w_cart_sel) begin
            w_bus_rdat = r_prg_rdat;
        end

        o_cpu_rdat = w_bus_rdat;
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    // Bus-side registers: DMA write hold, CPU cycle parity, open bus, joypad strobe.
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            w_joy_strobe <= 1'b0;
            r_dma_wr_held <= 1'b0;
            r_cpu_cycle_odd <= 1'b0;
            r_open_bus   <= 8'h00;
            r_joy1_rd    <= 1'b0;
            r_joy2_rd    <= 1'b0;
        end else begin
            r_joy1_rd <= w_joy1_rd;
            r_joy2_rd <= w_joy2_rd;
            r_dma_wr_held <= w_cpu_raw_wr && (i_cpu_adr == 16'h4014);
            r_cpu_cycle_odd <= ~r_cpu_cycle_odd;

            if (w_cpu_wr)
                r_open_bus <= i_cpu_wdat;
            else if (w_cpu_rd)
                r_open_bus <= w_bus_rdat;

            // Joypad strobe control at $4016 bit0.
            // When software toggles this bit, nes_joypad modules handle load/shift.
            if (w_cpu_wr && (i_cpu_adr == 16'h4016)) begin
                w_joy_strobe <= i_cpu_wdat[0];
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    // Cartridge/mapper module owns PRG ROM storage and (in later phases) WRAM and
    // mapper bank-select registers and mapper IRQ routing.
    nes_cart u_nes_cart
    (   //-------------------------------------------//----------------------------------
        // Global Signals                            // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_clk             ( i_clk                ), // [ 1] Clock input
        .i_rst_n           ( i_rst_n              ), // [ 1] Active low reset input
        //-------------------------------------------//----------------------------------
        // CPU Interface                             // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_cpu_adr         ( w_bus_adr            ), // [16] CPU address bus
        .i_cpu_wr          ( w_cpu_wr             ), // [ 1] CPU write strobe
        .i_cpu_wdat        ( i_cpu_wdat           ), // [ 8] CPU write data bus
        .i_ppu_a12         ( i_ppu_a12            ), // [ 1] PPU pattern-fetch A12
        .i_cpu_rd          ( w_cpu_rd             ), // [ 1] CPU read cycle
        .i_ppu_scanline    ( i_ppu_scanline       ), // [ 9] 2C02 scanline
        .i_ppu_rendering   ( o_ppu_mask[3] | o_ppu_mask[4] ), // [ 1] Rendering enabled
        .i_exram_rdat      ( i_cart_exram_rdat    ), // [ 8] MMC5 ExRAM read data
        .o_exram_wr        ( o_cart_exram_wr      ), // [ 1] MMC5 ExRAM write
        .o_mmc5            ( o_cart_mmc5          ), // [146] MMC5 state bus
        .o_mmc2            ( o_cart_mmc2          ), // [21] MMC2 CHR banks
        .o_cpu_rdat        ( r_prg_rdat           ), // [ 8] Cartridge read data bus
        .o_cpu_sel         ( w_cart_sel           ), // [ 1] Cart owns PRG RAM/ROM read data
        .o_chr_bank0       ( w_cart_chr_bank0     ),
        .o_chr_bank1       ( w_cart_chr_bank1     ),
        .o_mirror_mode     ( w_cart_mirror_mode   ),
        .o_mapper1_active  ( w_cart_mapper1_active),
        .o_chr_4k_mode     ( w_cart_chr_4k_mode   ),
        .o_mapper3_chr_bank( w_cart_mapper3_chr_bank),
        .o_mapper3_active  ( w_cart_mapper3_active),
        .o_mapper4_chr_bank0_2k(w_cart_mapper4_chr_bank0_2k),
        .o_mapper4_chr_bank1_2k(w_cart_mapper4_chr_bank1_2k),
        .o_mapper4_chr_bank2_1k(w_cart_mapper4_chr_bank2_1k),
        .o_mapper4_chr_bank3_1k(w_cart_mapper4_chr_bank3_1k),
        .o_mapper4_chr_bank4_1k(w_cart_mapper4_chr_bank4_1k),
        .o_mapper4_chr_bank5_1k(w_cart_mapper4_chr_bank5_1k),
        .o_mapper4_chr_2k_mode(w_cart_mapper4_chr_2k_mode),
        .o_mapper4_active  ( w_cart_mapper4_active),
        .o_mapper4_irq_n   ( w_cart_mapper4_irq_n  ) `NES_EXT_PRG_CONN `NES_RT_CONN);

    // Dedicated CPU RAM module handles internal RAM storage and read/write operations.
    nes_cpu_ram u_cpu_ram
    (   //-------------------------------------------//----------------------------------
        // Global Signals                            // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_clk             ( i_clk                ), // [ 1] Clock input
        .i_rst_n           ( i_rst_n              ), // [ 1] Active low reset input
        //-------------------------------------------//----------------------------------
        // CPU Interface                             // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_rd_adr          ( w_bus_adr[10:0]      ), // [11] Read address (CPU or DMA); the RAM samples it on the falling edge
        .i_wr_adr          ( i_cpu_adr[10:0]      ), // [11] Write address bus (unregistered)
        .i_wr              ( w_cpu_wr &&             // [ 1] Write strobe (1=write, 0=read)
                           (i_cpu_adr <= 16'h1FFF)), //
        .i_wdat            ( i_cpu_wdat           ), // [ 8] Write data bus
        .o_rdat            ( r_ram_rdat           ));// [ 8] Read data bus

    // PPU register bank is a separate control-plane module.
    // It owns register semantics (latches, status side-effects, NMI policy),
    // while this module owns decode/routing.
    nes_ppu_regs u_nes_ppu_regs
    (   //-------------------------------------------//----------------------------------
        // Global Signals                            // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_clk             ( i_clk                ), // [ 1] Clock input
        .i_rst_n           ( i_rst_n              ), // [ 1] Active low reset input
        //-------------------------------------------//----------------------------------
        // CPU Interface                             // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_cpu_rd          ( w_ppu_rd             ), // [ 1] CPU read strobe (1=read, 0=idle)
        .i_cpu_wr          ( w_ppu_wr             ), // [ 1] CPU write strobe (1=write, 0=idle)
        .i_cpu_reg_adr     ( w_ppu_reg            ), // [ 3] CPU register index (mirrored)
        .i_cpu_wdat        ( i_cpu_wdat           ), // [ 8] CPU write data bus
        .i_cpu_open_bus    ( r_open_bus           ), // [ 8] CPU open bus value
        .i_ppu_vblank      ( i_ppu_vblank         ), // [ 1] PPU VBlank signal
        .i_ppu_vbl_first_dot( i_ppu_vbl_first_dot ), // [ 1] vblank began in a CPU cycle's first dot
        .i_ppu_vblend_first_dot( i_ppu_vblend_first_dot ), // [ 1] vblank ended in a CPU cycle's first dot
        .i_ppu_sprite0_hit ( i_ppu_sprite0_hit    ), // [ 1] PPU sprite 0 hit status
        .i_ppu_sprite_overflow( i_ppu_sprite_overflow ), // [ 1] PPU sprite overflow status
        .i_ppu_dat_in      ( i_ppu_dat_in         ), // [ 8] PPU data bus
        .i_ppu_dat_underlay( i_ppu_dat_underlay   ), // [ 8] PPU data underlay bus
        .o_cpu_rdat        ( w_ppu_rdat           ), // [ 8] CPU read data bus
        .o_nmi_n           ( o_cpu_nmi_n          ), // [ 1] Active low NMI output to CPU
        .o_ppu_ctrl        ( o_ppu_ctrl           ), // [ 8] PPU control register
        .o_ppu_mask        ( o_ppu_mask           ), // [ 8] PPU mask register
        .o_oam_adr         ( w_ppu_oam_adr        ), // [ 8] PPU OAM address register
        .o_oam_dat         ( w_ppu_oam_dat        ), // [ 8] PPU OAM data register
        .o_ppu_scroll_x    ( o_ppu_scroll_x       ), // [ 8] PPU scroll X register
        .o_ppu_scroll_y    ( o_ppu_scroll_y       ), // [ 8] PPU scroll Y register
        .o_ppu_adr_hi      ( o_ppu_adr_hi         ), // [ 8] PPU address high register
        .o_ppu_adr_lo      ( o_ppu_adr_lo         ), // [ 8] PPU address low register
        .o_ppu_dat_out     ( o_ppu_dat_out        ), // [ 8] PPU data output register
        .o_ppu_dat_wr      ( o_ppu_dat_wr         ), // [ 1] PPU data write strobe
        .o_ppu_bus_a12     ( o_ppu_bus_a12        ), // [ 1] v[12], PPU bus A12 when not rendering
        .i_ppu_scroll_ev   ( i_ppu_scroll_ev      ), // [ 5] The 2C02's steps of v
        .o_ppu_v           ( o_ppu_v              ), // [15] v
        .o_oam_wr          ( w_ppu_oam_wr         ), // [ 1] PPU OAM write strobe
        .i_dma_oam_wr      ( w_dma_oam_wr         ), // [ 1] OAM DMA write (keeps the $2004 read copy current)
        .i_dma_oam_adr     ( w_dma_oam_adr        ), // [ 8] OAM DMA address
        .i_dma_oam_dat     ( w_dma_oam_dat        ));// [ 8] OAM DMA data

    nes_oam_dma u_nes_oam_dma
    (   //-------------------------------------------//----------------------------------
        // Global Signals                            // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_clk             ( i_clk                ), // [ 1] Clock input
        .i_rst_n           ( i_rst_n              ), // [ 1] Active low reset input
        //-------------------------------------------//----------------------------------
        // CPU Interface                             // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_start           ( w_dma_start          ), // [ 1] OAM DMA start strobe (1=start, 0=idle)
        .i_cpu_cycle_odd   ( r_cpu_cycle_odd      ), // [ 1] CPU cycle parity
        .i_page            ( i_cpu_wdat           ), // [ 8] OAM DMA source page (from CPU write)
        .i_oam_start_adr   ( w_ppu_oam_adr        ), // [ 8] OAM DMA start address (from PPU)
        .i_src_dat         ( w_bus_rdat           ), // [ 8] OAM DMA source data (from CPU read)
        .o_act             ( w_dma_act            ), // [ 1] OAM DMA active flag (1=active, 0=idle)
        .o_rd              ( w_dma_rd             ), // [ 1] OAM DMA read cycle
        .o_src_adr         ( w_dma_src_adr        ), // [16] OAM DMA source address (page << 8)
        .o_oam_wr          ( w_dma_oam_wr         ), // [ 1] OAM DMA write strobe (1=write, 0=idle)
        .o_oam_adr         ( w_dma_oam_adr        ), // [ 8] OAM DMA address (0-255)
        .o_oam_dat         ( w_dma_oam_dat        ));// [ 8] OAM DMA data (from source page)

    nes_dmc_dma u_nes_dmc_dma
    (   //-------------------------------------------//-----------------------------------
        // Global Signals                            // Size & Descriptions
        //-------------------------------------------//-----------------------------------
        .i_clk             ( i_clk                ), // [ 1] Clock input
        .i_rst_n           ( i_rst_n              ), // [ 1] Active low reset input
        //-------------------------------------------//-----------------------------------
        // CPU Interface                             // Size & Descriptions
        //-------------------------------------------//-----------------------------------
        .i_req             ( w_dmc_dma_req        ), // [ 1] DMC DMA request (level)
        .i_req_load        ( w_dmc_dma_load       ), // [ 1] Load ($4015) rather than reload
        .i_get             ( !r_cpu_cycle_odd     ), // [ 1] Get cycle (OAM DMA reads on these)
        .i_cpu_rd          ( i_cpu_rd_wr_n        ), // [ 1] The CPU reads in this cycle
        .i_block           ( w_dma_act            ), // [ 1] OAM DMA active (its start is a write cycle)
        .i_src_adr         ( w_dmc_dma_adr        ), // [16] DMC DMA source address (from APU)
        .i_src_dat         ( w_bus_rdat           ), // [ 8] DMC DMA source data (from CPU read)
        .o_act             ( w_dmc_dma_act        ), // [ 1] DMC DMA active flag (1=active, 0=idle)
        .o_get             ( w_dmc_dma_get        ), // [ 1] DMC DMA get cycle
        .o_bus_adr         ( w_dmc_dma_bus_adr    ), // [16] DMC DMA bus address (from source page)
        .o_dat_val         ( w_dmc_dma_valid      ), // [ 1] DMC DMA data valid flag (1=valid, 0=invalid)
        .o_dat             ( w_dmc_dma_dat        ));// [ 8] DMC DMA data (from source page)

    // Joypad modules implement serial button read protocol.
    nes_joypad u_nes_joypad_p1
    (   //-------------------------------------------//----------------------------------
        // Globals Signals                           // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_clk             ( i_clk                ), // [ 1] Clock input
        .i_rst_n           ( i_rst_n              ), // [ 1] Active low reset input
        //-------------------------------------------//----------------------------------
        // Joy Pad                                   // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_strobe          ( w_joy_strobe         ), // [ 1] Joypad strobe signal (1=strobe, 0=shift)
        .i_rd_pulse        ( w_joy1_rd_pulse      ), // [ 1] Joypad 1 read pulse (1=read, 0=idle)
        .i_buttons         ( i_joypad1_buttons    ), // [ 8] Joypad 1 button states
        .o_serial_dat      ( w_joy1_dat           ));// [ 1] Joypad 1 serial data output (1=button pressed, 0=button released)

    nes_joypad u_nes_joypad_p2
    (   //-------------------------------------------//-----------------------------------
        // Globals Signals                           // Size & Descriptions
        //-------------------------------------------//-----------------------------------
        .i_clk             ( i_clk                ), // [ 1] Clock input
        .i_rst_n           ( i_rst_n              ), // [ 1] Active low reset input
        //-------------------------------------------//----------------------------------
        // Joy Pad                                   // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_strobe          ( w_joy_strobe         ), // [ 1] Joypad strobe signal (1=strobe, 0=shift)
        .i_rd_pulse        ( w_joy2_rd_pulse      ), // [ 1] Joypad 2 read pulse (1=read, 0=idle)
        .i_buttons         ( i_joypad2_buttons    ), // [ 8] Joypad 2 button states
        .o_serial_dat      ( w_joy2_dat           ));// [ 1] Joypad 2 serial data output (1=button pressed, 0=button released)

    nes_apu u_nes_apu
    (   //-------------------------------------------//----------------------------------
        // Global Signals                            // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_clk             ( i_clk                ), // [ 1] Clock input
        .i_rst_n           ( i_rst_n              ), // [ 1] Active low reset input
        //-------------------------------------------//-----------------------------------
        // CPU Interface                             // Size & Descriptions
        //-------------------------------------------//-----------------------------------
        .i_cpu_rd          ( w_apu_rd             ), // [ 1] CPU read strobe (1=read, 0=idle)
        .i_cpu_wr          ( w_apu_wr             ), // [ 1] CPU write strobe (1=write, 0=idle)
        .i_cpu_reg_adr     ( w_apu_reg            ), // [ 5] CPU register index
        .i_cpu_wdat        ( i_cpu_wdat           ), // [ 8] CPU write data bus
        .o_cpu_rdat        ( w_apu_rdat           ), // [ 8] CPU read data bus
        .o_dmc_dma_req     ( w_dmc_dma_req        ), // [ 1] DMC DMA request strobe (1=request, 0=idle)
        .o_dmc_dma_load    ( w_dmc_dma_load       ), // [ 1] DMC DMA request is a load
        .o_dmc_dma_adr     ( w_dmc_dma_adr        ), // [16] DMC DMA source address (from APU)
        .i_dmc_dma_val     ( w_dmc_dma_valid      ), // [ 1] DMC DMA data valid flag (1=valid, 0=invalid)
        .i_dmc_dma_dat     ( w_dmc_dma_dat        ), // [ 8] DMC DMA data (from source page)
        .i_exp_audio       ( 8'h00                ), // [ 8] Reserved cartridge expansion-audio hook
        .o_irq_n           ( w_apu_irq_n          ), // [ 1] Active low IRQ output from APU
        //-------------------------------------------//----------------------------------
        // Audio Output                              // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .o_audio_beep      ( o_apu_beep           ), // [ 1] Audio beep output
        .o_audio_level     ( o_apu_level          ));// [ 3] Audio level output

endmodule : nes_cpu_map
`default_nettype wire
