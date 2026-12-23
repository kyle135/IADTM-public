//---------------------------------------------------------------------------------------
// File Name: ps1.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 Top-Level Wrapper
// This module represents the top-level hardware description of the
// PlayStation 1 (PS1) console.
//
// ┌──────────┬─────────────────────────────────────────────────────────────┐
// │ CPU      │ MIPS R3000A-compatible (LSI CoreWare CW33300) @ 33.8688 MHz │
// │ GPU      │ Custom 2D/3D rasterizer, 1 MB VRAM                          │
// │ SPU      │ 24-channel ADPCM, 512 KB sound RAM                          │
// │ Main RAM │ 2 MB                                                        │
// │ BIOS     │ 512 KB mask ROM                                             │
// │ CD-ROM   │ Disc image (the board's, e.g. an SD card), no mechanism     │
// │ I/O      │ 2x controller/memory-card ports, serial I/O                 │
// └──────────┴─────────────────────────────────────────────────────────────┘
//
// NOTE: ps1_cdrom does not drive a physical CD-ROM mechanism - it reads a disc image
// (sw/tools/ps1_cd_image.py) through the image port, behind the same
// register/DMA/IRQ/CD-audio interfaces the real controller exposes. What holds the
// image is the board's business. See ps1_cdrom.sv for details.
//
// System bus: ps1_cpu is the bus master except while ps1_dma owns it (o_own), when the
// DMA controller's main RAM accesses take its place and the CPU's access waits, unseen
// by the slaves. Address decode below routes each access to exactly one slave; slaves
// drive o_rdat/o_ack only while selected (top level muxes them onto the master's read
// and ack inputs). This mirrors the nes/nes_cpu_map split, just flattened into the top
// level since no dedicated ps1_bus/ps1_cpu_map unit exists yet.
//
//   0x0000_0000 - 0x007F_FFFF : ps1_ram   (2 MB main RAM, mirrored four times)
//   0x1F80_1040 - 0x1F80_105F : ps1_io    (JOY_*/SIO1 registers)
//   0x1F80_1070 - 0x1F80_1077 : ps1_irq   (I_STAT, I_MASK)
//   0x1F80_1080 - 0x1F80_10FF : ps1_dma   (channels 0-6, DPCR, DICR)
//   0x1F80_1100 - 0x1F80_112F : ps1_timers (root counters 0-2)
//   0x1F80_1800 - 0x1F80_1803 : ps1_cdrom (index/command/parameter/response/data)
//   0x1F80_1810, 0x1F80_1814  : ps1_gpu   (GP0, GP1)
//   0x1F80_1820 - 0x1F80_1827 : ps1_mdec  (MDEC0, MDEC1; DMA0 and DMA1)
//   0x1F80_1C00 - 0x1F80_1FFF : ps1_spu   (voice/ADSR/reverb registers)
//   0x1FC0_0000 - 0x1FC7_FFFF : ps1_bios  (512 KB BIOS ROM)
//
// Any other address, and any write to the BIOS, is acknowledged a cycle later
// by an open-bus responder: writes are dropped and reads return 0xFFFFFFFF.
// Without it the CPU would wait forever for an ack (the BIOS writes its POST
// codes to Expansion 2, which nothing decodes). The PS1 raises a bus error for
// some regions instead; that needs COP0 exceptions (Gate 3).
//
// ps1_cpu issues word-aligned addresses with byte enables, so the blocks with byte
// and halfword registers (CD-ROM, SPU, controller I/O) take the word address, the
// byte enables and the whole data bus, and pick their registers by lane (BUG-048).
// The GPU and I/O blocks are stubs until Gates 5 and 7 (they acknowledge every access
// and read 0); the SPU and CD-ROM have the registers that need no sound or commands.
//
// (Scratchpad at 0x1F80_0000 and the instruction cache are private to
// ps1_cpu and never reach this bus. ps1_dma raises IRQ3. The GPU's video timing drives
// VBLANK (IRQ0) and
// the hblank, vblank and dot clock the timers count and synchronize to.)
//
// EXT_MEM = 1 takes main RAM, the BIOS and sound RAM out of the top level: the CPU's
// accesses to them leave on o_mem_* (answered on i_mem_rdat/i_mem_ack, any latency) and
// ps1_spu's sound RAM port on o_sram_*/i_sram_*. ps1_ddr serves both from one AXI3
// master (a Zynq's PS DDR on the ZedBoard). VRAM_ROWS passes to ps1_gpu.
// EXT_VRAM = 1 takes VRAM out of the top level too (FEAT-091): ps1_gpu's port A leaves on
// o_vram_* (held by i_vram_wait) and its scan-out reads on o_scan_* / i_scan_* (on
// i_vga_clk); ps1_vram_ddr serves both from a second AXI3 master. VRAM_ROWS is then unused.
//
// NOTE: real hardware derives the CPU (33.8688 MHz), GPU dot clock, and
// SPU sample clock (44.1 kHz) from a shared master clock through separate
// dividers/PLLs. This sketch runs every block from i_clk directly; real
// clock-domain crossings are deferred to board integration.
//---------------------------------------------------------------------------------------
`default_nettype none
// ps1_cpu's posted stores, for builds that do not set the parameter (the benches)
`ifndef PS1_POSTED_STORES
`define PS1_POSTED_STORES 0
`endif
// ps1_cpu's load slot, likewise
`ifndef PS1_LOAD_SLOT
`define PS1_LOAD_SLOT 0
`endif
// Where the memories are, for builds that do not set the parameters: 0, on chip (the
// benches); the unit's FPGA synthesis defines both as 1
`ifndef PS1_EXT_MEM
`define PS1_EXT_MEM 1'b0
`endif
`ifndef PS1_EXT_VRAM
`define PS1_EXT_VRAM 1'b0
`endif
module ps1
#(
    parameter BIOS_FILE = "",
    parameter bit EXT_MEM   = `PS1_EXT_MEM,  // 1: main RAM, BIOS and sound RAM outside (o_mem_*,
                                        //    o_sram_*), e.g. in a board's DDR
    parameter int VRAM_ROWS = 512,      // ps1_gpu's VRAM rows (a board may hold fewer)
    parameter bit EXT_VRAM  = `PS1_EXT_VRAM, // 1: VRAM outside (o_vram_*, o_scan_*), e.g. in a DDR
    parameter int ICACHE_KB = 4,        // ps1_cpu's instruction cache (4 KB on the PS1)
    parameter int DCACHE_KB = 4,        // ps1_cpu's data cache (the PS1 has none)
    parameter int POSTED_STORES = `PS1_POSTED_STORES, // ps1_cpu's: 1, stores do not hold the core
    parameter bit LOAD_SLOT = `PS1_LOAD_SLOT          // ps1_cpu's: 1, GPR loads do not hold the core
)
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        i_clk,           // Board clock
    input  wire        i_rst_n,         // Active-low reset
    input  wire        i_vga_clk,       // VGA pixel clock (25.175 MHz) for the GPU scan-out
    //----------------------------------//-----------------------------------------------
    // Video (from GPU)                 // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        o_vga_hsync,     // VGA horizontal sync (active low)
    output wire        o_vga_vsync,     // VGA vertical sync (active low)
    output wire [ 7:0] o_vga_r,         // VGA red signal (8-bit)
    output wire [ 7:0] o_vga_g,         // VGA green signal (8-bit)
    output wire [ 7:0] o_vga_b,         // VGA blue signal (8-bit)
    output wire        o_vga_de,        // In the visible 640 x 480
    //----------------------------------//-----------------------------------------------
    // Audio (from SPU)                 // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire [15:0] o_aud_l,         // Left channel PCM sample (signed)
    output wire [15:0] o_aud_r,         // Right channel PCM sample (signed)
    output wire        o_aud_valid,     // Sample-rate strobe (~44.1 kHz)
    output wire        o_spu_late,      // An SPU frame overran (sticky; slow sound RAM)
    //----------------------------------//-----------------------------------------------
    // External memories (EXT_MEM = 1)  // Descriptions
    //----------------------------------//-----------------------------------------------
    // Main RAM and BIOS: the CPU bus while it addresses them (a BIOS write is not
    // passed on). Answer like ps1_ram: i_mem_ack for one cycle, i_mem_rdat with it.
    output wire        o_mem_sel,       // Main RAM or BIOS access
    output wire        o_mem_bios,      // 1: BIOS (byte o_mem_adr[18:0]), 0: main RAM
    output wire [20:0] o_mem_adr,       // Byte address within the RAM, word-aligned
    output wire [31:0] o_mem_wdat,      // Write data
    output wire [ 3:0] o_mem_byte_en,   // Byte-lane enables
    output wire        o_mem_we,        // Write enable (main RAM only)
    output wire        o_mem_re,        // Read enable
    input  wire [31:0] i_mem_rdat,      // Read data, with i_mem_ack
    input  wire [31:0] i_mem_rdat_hi,   // The upper word of the doubleword read, with i_mem_ack
    input  wire        i_mem_ack,       // Access complete
    // Sound RAM: ps1_spu's port (see ps1_spu.sv)
    output wire        o_sram_we,       // Write request (held until i_sram_rdy)
    output wire        o_sram_re,       // Read request (held until i_sram_rdy)
    output wire [17:0] o_sram_addr,     // Halfword address
    output wire [15:0] o_sram_wdat,     // Write data
    input  wire [15:0] i_sram_rdat,     // Read data, the cycle after the read is taken
    input  wire        i_sram_rdy,      // The request in this cycle is taken
    //----------------------------------//-----------------------------------------------
    // External VRAM (EXT_VRAM = 1)     // Descriptions (ps1_gpu's header has the contract)
    //----------------------------------//-----------------------------------------------
    output wire        o_vram_we,       // Port A write
    output wire [18:0] o_vram_waddr,    // Write address {y, x}
    output wire [15:0] o_vram_wdat,     // Write data
    output wire        o_vram_re,       // Port A read
    output wire [18:0] o_vram_raddr,    // Read address {y, x}
    output wire        o_vram_w4,       // With a write: also pixels x + 1 to x + 3
    output wire [ 1:0] o_vram_pf,       // With a read: the line read next (a hint)
    input  wire [15:0] i_vram_rdat,     // Read data
    input  wire        i_vram_wait,     // The request in this cycle is not taken
    output wire [18:0] o_scan_vaddr,    // Scan-out read address (i_vga_clk)
    input  wire [15:0] i_scan_vdat,     // Halfword (x, y), the cycle after
    input  wire [15:0] i_scan_vdat2,    // Halfword (x + 1, y), the cycle after
    output wire        o_scan_lreq_stb, // A VGA line starts: the line after next's span
    output wire [ 8:0] o_scan_lreq_y,   // Its row
    output wire [ 9:0] o_scan_lreq_x,   // Its first halfword
    output wire [10:0] o_scan_lreq_n,   // Its halfwords (0: no picture)
    //----------------------------------//-----------------------------------------------
    // Controller / memory card port 1  // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        o_ctl1_cmd,      // Serial command data to peripheral
    input  wire        i_ctl1_dat,      // Serial data from peripheral
    output wire        o_ctl1_att_n,    // Attention/select (active low)
    output wire        o_ctl1_clk,      // Serial shift clock
    input  wire        i_ctl1_ack_n,    // Acknowledge from peripheral (active low)
    //----------------------------------//-----------------------------------------------
    // Controller / memory card port 2  // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        o_ctl2_cmd,      // Serial command data to peripheral
    input  wire        i_ctl2_dat,      // Serial data from peripheral
    output wire        o_ctl2_att_n,    // Attention/select (active low)
    output wire        o_ctl2_clk,      // Serial shift clock
    input  wire        i_ctl2_ack_n,    // Acknowledge from peripheral (active low)
    //----------------------------------//-----------------------------------------------
    // SIO1 (auxiliary serial port)     // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        o_sio1_tx,       // Serial transmit
    input  wire        i_sio1_rx,       // Serial receive
    //----------------------------------//-----------------------------------------------
    // Disc image (ps1_cdrom)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        i_img_present,   // An image is there; falling: the door was opened
    output wire        o_img_req,       // One clock: send the header or a sector
    output wire        o_img_hdr,       // With o_img_req: the header (512 bytes)
    output wire [19:0] o_img_lba,       // With o_img_req: the sector (2352 bytes)
    input  wire        i_img_valid,     // One byte of it, in order
    input  wire [ 7:0] i_img_data,      // The byte
    // Performance counters (FEAT-087): for a board's ps1_perf. {0, MDEC busy, the CPU has
    // a bus access, the DMA channel, the DMA owns the bus, the CPU's access is a fetch}
    output wire [ 7:0] o_perf
);

    //-----------------------------------------------------------------------------------
    // Internal signals
    //-----------------------------------------------------------------------------------
    // Reset synchronizer                //-----------------------------------------------
    reg  [1:0]  r_rst_n_sync = 2'b00;    // Reset synchronizer shift register (active low)
    wire        w_rst_n;                 // Synchronized system reset (active low)
    // CPU system bus (master)           //-----------------------------------------------
    wire [31:0] w_cpu_adr;               // CPU physical address
    wire [31:0] w_cpu_wdat;              // CPU write data
    wire [31:0] w_cpu_rdat;              // CPU read data (muxed from selected slave)
    wire [ 3:0] w_cpu_byte_en;           // CPU byte-lane enables
    wire        w_cpu_we;                // CPU write enable
    wire        w_cpu_re;                // CPU read enable
    wire        w_cpu_ack;               // CPU access-complete strobe (0 while ps1_dma owns the bus)
    // System bus (the CPU's, or ps1_dma's while it owns it)
    wire [31:0] w_bus_adr;               // Physical address
    wire [31:0] w_bus_wdat;              // Write data
    wire [31:0] w_bus_rdat;              // Read data (muxed from the selected slave)
    wire [ 3:0] w_bus_byte_en;           // Byte-lane enables
    wire        w_bus_we;                // Write enable
    wire        w_bus_re;                // Read enable
    wire        w_bus_ack;               // Access-complete strobe
    // DMA controller                    //-----------------------------------------------
    wire        w_dma_sel;               // ps1_dma's registers selected
    wire [31:0] w_dma_rdat;              // ps1_dma read data
    wire        w_dma_ack;               // ps1_dma access-complete strobe
    wire        w_dma_irq;               // IRQ3
    wire        w_dma_own;               // ps1_dma owns the bus
    wire [31:0] w_dma_adr, w_dma_wdat;   // its RAM accesses
    wire        w_dma_we, w_dma_re;
    wire        w_gpu_dreq, w_gpu_wrdy, w_gpu_rrdy, w_gpu_dma_wr, w_gpu_dma_rd;
    wire [31:0] w_gpu_dma_wdat, w_gpu_dma_rdat;
    wire        w_mdec_sel;              // ps1_mdec selected
    wire [31:0] w_mdec_rdat;             // ps1_mdec read data
    wire        w_mdec_ack;              // ps1_mdec access-complete strobe
    wire        w_mdec_in_dreq, w_mdec_in_wrdy, w_mdec_in_wr;
    wire        w_mdec_out_dreq, w_mdec_out_rrdy, w_mdec_out_rd;
    wire [31:0] w_mdec_in_wdat, w_mdec_out_rdat;
    wire        w_cd_dreq, w_cd_dma_rd;
    wire [31:0] w_cd_dma_rdat;
    wire        w_spu_wreq, w_spu_rreq, w_spu_dma_wr, w_spu_dma_rd, w_spu_dma_ack;
    wire [15:0] w_spu_dma_wdat, w_spu_dma_rdat;
    wire        w_cpu_irq;               // CPU aggregate interrupt request
    wire        w_cpu_fetch;             // the CPU's bus access is a fetch (counters)
    wire [ 2:0] w_dma_ch;                // the DMA's channel (counters)
    wire        w_mdec_busy;             // MDEC status bit 29 (counters)
    // COP2 (GTE) interface              //-----------------------------------------------
    wire [ 4:0] w_cop2_reg_adr;          // GTE register index
    wire        w_cop2_cn;               // GTE data/control register file select
    wire        w_cop2_wr;               // GTE register write strobe
    wire        w_cop2_rd;               // GTE register read strobe
    wire [31:0] w_cop2_wdat;             // GTE register write data
    wire [31:0] w_cop2_rdat;             // GTE register read data
    wire [24:0] w_cop2_cmd;              // GTE command opcode field
    wire        w_cop2_cmd_valid;        // GTE command issue strobe
    wire        w_cop2_busy;             // GTE busy flag
    // Address decode (slave selects)    //-----------------------------------------------
    wire        w_ram_sel;               // ps1_ram selected
    wire        w_bios_sel;              // ps1_bios selected
    wire        w_gpu_sel;               // ps1_gpu selected
    wire        w_gpu_gp1;               // 0 = GP0 access, 1 = GP1 access
    wire        w_spu_sel;               // ps1_spu selected
    wire        w_io_sel;                // ps1_io selected
    wire        w_cdrom_sel;             // ps1_cdrom selected
    wire        w_irq_sel;               // ps1_irq selected
    wire        w_timer_sel;             // ps1_timers selected
    wire [31:0] w_timer_rdat;            // ps1_timers read data
    wire        w_timer_ack;             // ps1_timers access-complete strobe
    wire [ 2:0] w_timer_irq;             // timer 0-2 interrupts (I_STAT bits 4-6)
    wire        w_gpu_dot;               // GPU dot clock pulses
    wire        w_gpu_hblank;            // GPU hblank
    wire        w_gpu_vblank;            // GPU vblank (also IRQ0)
    wire        w_timer_dot;             // timer 0 clock source
    wire        w_timer_hblank;          // timer 0 gate, timer 1 clock source
    wire        w_timer_vblank;          // timer 1 gate
    wire [31:0] w_irq_rdat;              // ps1_irq read data
    wire        w_irq_ack;               // ps1_irq access-complete strobe
    wire [10:0] w_irq_src;               // interrupt sources, I_STAT bit order
    wire        w_open_sel;              // no slave answers: open-bus responder
    reg         r_open_ack;              // open-bus access-complete strobe
    // Slave read data / ack             //-----------------------------------------------
    wire [31:0] w_ram_rdat;              // ps1_ram read data
    wire        w_ram_ack;               // ps1_ram access-complete strobe
    wire [31:0] w_bios_rdat;             // ps1_bios read data
    wire        w_bios_ack;              // ps1_bios access-complete strobe
    wire [31:0] w_gpu_rdat;              // ps1_gpu read data
    wire        w_gpu_ack;               // ps1_gpu access-complete strobe
    wire        w_gpu_irq;               // ps1_gpu interrupt request
    wire [31:0] w_spu_rdat;              // ps1_spu read data
    wire        w_spu_ack;               // ps1_spu access-complete strobe
    wire        w_spu_irq;               // ps1_spu interrupt request
    wire [31:0] w_io_rdat;               // ps1_io read data
    wire        w_io_ack;                // ps1_io access-complete strobe
    wire        w_io_irq_pad;            // ps1_io controller/memory-card interrupt
    wire        w_io_irq_sio1;           // ps1_io SIO1 interrupt
    wire [31:0] w_cdrom_rdat;            // ps1_cdrom read data
    wire        w_cdrom_ack;             // ps1_cdrom access-complete strobe
    wire        w_cdrom_irq;             // ps1_cdrom interrupt request
    wire [15:0] w_cdda_l;                // CD-DA left channel sample (cdrom -> spu)
    wire [15:0] w_cdda_r;                // CD-DA right channel sample (cdrom -> spu)
    wire        w_cdda_valid;            // CD-DA sample-rate strobe (cdrom -> spu)

    //-----------------------------------------------------------------------------------
    // Address decode constants
    //-----------------------------------------------------------------------------------
    // Canonical MIPS boot contract: the CPU resets at KSEG1 0xBFC00000, which the
    // MMU maps to the physical window 0x1FC00000. Keep that link explicit in the PS1
    // wrapper so the BIOS decode matches the CPU reset entry rather than a bench-local
    // convention.
    localparam logic [31:0] MIPS_RESET_VECTOR_VIRTUAL = 32'hBFC0_0000;
    localparam logic [31:0] MIPS_RESET_VECTOR_PHYSICAL = 32'h1FC0_0000;

    localparam ADR_RAM_TOP   = 32'h007F_FFFF;   // 2 MB mirrored four times
    localparam ADR_IO_BASE   = 32'h1F80_1040;
    localparam ADR_IO_TOP    = 32'h1F80_105F;
    localparam ADR_IRQ_BASE  = 32'h1F80_1070;
    localparam ADR_IRQ_TOP   = 32'h1F80_1077;
    localparam ADR_DMA_BASE  = 32'h1F80_1080;
    localparam ADR_DMA_TOP   = 32'h1F80_10FF;
    localparam ADR_TIMER_BASE= 32'h1F80_1100;
    localparam ADR_TIMER_TOP = 32'h1F80_112F;
    localparam ADR_CDROM_BASE= 32'h1F80_1800;
    localparam ADR_CDROM_TOP = 32'h1F80_1803;
    localparam ADR_GPU_GP0   = 32'h1F80_1810;
    localparam ADR_GPU_GP1   = 32'h1F80_1814;
    localparam ADR_MDEC_BASE = 32'h1F80_1820;
    localparam ADR_MDEC_TOP  = 32'h1F80_1827;
    localparam ADR_SPU_BASE  = 32'h1F80_1C00;
    localparam ADR_SPU_TOP   = 32'h1F80_1FFF;
    localparam ADR_BIOS_BASE = MIPS_RESET_VECTOR_PHYSICAL;
    localparam ADR_BIOS_TOP  = 32'h1FC7_FFFF;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // The bus: ps1_dma's RAM accesses while it owns it, else the CPU's
    assign w_bus_adr     = w_dma_own ? w_dma_adr  : w_cpu_adr;
    assign w_bus_wdat    = w_dma_own ? w_dma_wdat : w_cpu_wdat;
    assign w_bus_byte_en = w_dma_own ? 4'hF       : w_cpu_byte_en;
    assign w_bus_we      = w_dma_own ? w_dma_we   : w_cpu_we;
    assign w_bus_re      = w_dma_own ? w_dma_re   : w_cpu_re;
    assign w_cpu_rdat    = w_bus_rdat;
    assign w_cpu_ack     = w_bus_ack && !w_dma_own;

    assign w_ram_sel   = (w_bus_adr <= ADR_RAM_TOP);
    assign w_io_sel    = (w_bus_adr >= ADR_IO_BASE)  && (w_bus_adr <= ADR_IO_TOP);
    assign w_cdrom_sel = (w_bus_adr >= ADR_CDROM_BASE) && (w_bus_adr <= ADR_CDROM_TOP);
    assign w_gpu_gp1   = (w_bus_adr == ADR_GPU_GP1);
    assign w_gpu_sel   = (w_bus_adr == ADR_GPU_GP0) || w_gpu_gp1;
    assign w_mdec_sel  = (w_bus_adr >= ADR_MDEC_BASE) && (w_bus_adr <= ADR_MDEC_TOP);
    assign w_spu_sel   = (w_bus_adr >= ADR_SPU_BASE) && (w_bus_adr <= ADR_SPU_TOP);
    assign w_bios_sel  = (w_bus_adr >= ADR_BIOS_BASE) && (w_bus_adr <= ADR_BIOS_TOP);
    assign w_irq_sel   = (w_bus_adr >= ADR_IRQ_BASE) && (w_bus_adr <= ADR_IRQ_TOP);
    assign w_dma_sel   = (w_bus_adr >= ADR_DMA_BASE) && (w_bus_adr <= ADR_DMA_TOP);
    assign w_timer_sel = (w_bus_adr >= ADR_TIMER_BASE) && (w_bus_adr <= ADR_TIMER_TOP);
    assign w_open_sel  = !(w_ram_sel || w_bios_sel || w_gpu_sel || w_spu_sel || w_cdrom_sel || w_io_sel
                           || w_irq_sel || w_dma_sel || w_timer_sel || w_mdec_sel)
                      || (w_bios_sel && w_bus_we);

    assign w_bus_rdat  = w_ram_sel   ? w_ram_rdat  :
                         w_bios_sel  ? w_bios_rdat :
                         w_gpu_sel   ? w_gpu_rdat  :
                         w_spu_sel   ? w_spu_rdat  :
                         w_cdrom_sel ? w_cdrom_rdat :
                         w_io_sel    ? w_io_rdat   :
                         w_irq_sel   ? w_irq_rdat  :
                         w_dma_sel   ? w_dma_rdat  :
                         w_timer_sel ? w_timer_rdat :
                         w_mdec_sel  ? w_mdec_rdat  : 32'hFFFF_FFFF;

    assign w_bus_ack   = w_open_sel  ? r_open_ack :
                         w_ram_sel   ? w_ram_ack  :
                         w_bios_sel  ? w_bios_ack :
                         w_gpu_sel   ? w_gpu_ack  :
                         w_spu_sel   ? w_spu_ack  :
                         w_cdrom_sel ? w_cdrom_ack :
                         w_io_sel    ? w_io_ack   :
                         w_irq_sel   ? w_irq_ack  :
                         w_dma_sel   ? w_dma_ack  :
                         w_timer_sel ? w_timer_ack :
                         w_mdec_sel  ? w_mdec_ack  : 1'b0;

    // I_STAT bits: 0 VBLANK, 1 GPU, 2 CD-ROM, 3 DMA, 4-6 timers, 7 controller,
    // 8 SIO, 9 SPU, 10 lightpen/PIO
    assign w_irq_src   = {1'b0, w_spu_irq, w_io_irq_sio1, w_io_irq_pad, w_timer_irq, w_dma_irq,
                          w_cdrom_irq, w_gpu_irq, w_gpu_vblank};
    // The timers count and synchronize to the GPU's video timing
    assign w_timer_dot    = w_gpu_dot;
    assign w_timer_hblank = w_gpu_hblank;
    assign w_timer_vblank = w_gpu_vblank;
    assign w_rst_n     = r_rst_n_sync[1];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_rst_n_sync <= 2'b00;
        end else begin
            r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
        end
    end

    // Open-bus responder: the same registered ack as ps1_ram, high from the second
    // cycle of an access no slave claims.
    always_ff @(posedge i_clk or negedge w_rst_n) begin
        if (!w_rst_n) begin
            r_open_ack <= 1'b0;
        end else begin
            r_open_ack <= w_open_sel && (w_bus_we || w_bus_re);
        end
    end

    //-----------------------------------------------------------------------------------
    // Module instantiations
    //-----------------------------------------------------------------------------------
    // CPU: The PS1 is powered by a MIPS R3000A-compatible 32-bit RISC CPU, running at
    // 33.8688 MHz. This CPU was manufactured by LSI Logic Corp. and included a 5 KB L1
    // cache (4 KB instruction cache + 1 KB scratchpad), both private to ps1_cpu.
    ps1_cpu #( .ICACHE_KB ( ICACHE_KB ), .DCACHE_KB ( DCACHE_KB ), .POSTED_STORES ( POSTED_STORES ),
               .LOAD_SLOT ( LOAD_SLOT ) ) u_ps1_cpu
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] CPU clock
        .i_rst_n            ( w_rst_n           ), // [ 1] CPU reset (active low)
        //-----------------------------------------//------------------------------------
        // System bus (master)                     // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_bus_adr          ( w_cpu_adr         ), // [32] Physical address
        .o_bus_wdat         ( w_cpu_wdat        ), // [32] Write data
        .i_bus_rdat         ( w_cpu_rdat        ), // [32] Read data
        .o_bus_byte_en      ( w_cpu_byte_en     ), // [ 4] Byte-lane enables
        .o_bus_we           ( w_cpu_we          ), // [ 1] Write enable
        .o_bus_re           ( w_cpu_re          ), // [ 1] Read enable
        .i_bus_rdat_hi      ( i_mem_rdat_hi     ), // [32] Upper word of the doubleword read
        .i_bus_pair         ( EXT_MEM && (w_ram_sel || w_bios_sel) ), // [ 1] ... is valid
        .i_bus_ack          ( w_cpu_ack         ), // [ 1] Access-complete strobe
        .i_snoop_we         ( w_dma_own && w_dma_we ), // [ 1] The DMA writes main RAM
        .i_snoop_adr        ( w_dma_adr[20:0]   ), // [21] ... at this address
        //-----------------------------------------//------------------------------------
        // Interrupts                              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_irq              ( w_cpu_irq         ), // [ 1] Aggregate interrupt request
        //-----------------------------------------//------------------------------------
        // COP2 (GTE) interface                    // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_cop2_reg_adr     ( w_cop2_reg_adr    ), // [ 5] GTE register index
        .o_cop2_cn          ( w_cop2_cn         ), // [ 1] GTE data/control register select
        .o_cop2_wr          ( w_cop2_wr         ), // [ 1] GTE register write strobe
        .o_cop2_rd          ( w_cop2_rd         ), // [ 1] GTE register read strobe
        .o_cop2_wdat        ( w_cop2_wdat       ), // [32] GTE register write data
        .i_cop2_rdat        ( w_cop2_rdat       ), // [32] GTE register read data
        .o_cop2_cmd         ( w_cop2_cmd        ), // [25] GTE command opcode field
        .o_cop2_cmd_valid   ( w_cop2_cmd_valid  ), // [ 1] GTE command issue strobe
        .i_cop2_busy        ( w_cop2_busy       ), // [ 1] GTE busy flag
        .o_bus_fetch        ( w_cpu_fetch       ));// [ 1] The access is a fetch

    // COP2: Geometry Transformation Engine (GTE), accelerates the 3D pipeline's
    // matrix/vector math (rotation, projection, lighting, clipping).
    ps1_cpu_coprocessor_2 u_ps1_gte
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] CPU clock
        .i_rst_n            ( w_rst_n           ), // [ 1] CPU reset (active low)
        //-----------------------------------------//------------------------------------
        // COP2 register interface                 // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_reg_adr          ( w_cop2_reg_adr    ), // [ 5] Register index
        .i_cn               ( w_cop2_cn         ), // [ 1] Data/control register select
        .i_wr               ( w_cop2_wr         ), // [ 1] Register write strobe
        .i_rd               ( w_cop2_rd         ), // [ 1] Register read strobe
        .i_wdat             ( w_cop2_wdat       ), // [32] Write data
        .o_rdat             ( w_cop2_rdat       ), // [32] Read data
        //-----------------------------------------//------------------------------------
        // COP2 command interface                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_cmd              ( w_cop2_cmd        ), // [25] GTE command opcode field
        .i_cmd_valid        ( w_cop2_cmd_valid  ), // [ 1] Command issue strobe
        .o_busy             ( w_cop2_busy       ));// [ 1] GTE executing a command

    // Interrupt controller: latches the sources in I_STAT and drives the CPU's
    // interrupt through I_MASK.
    ps1_irq u_ps1_irq
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] System bus clock
        .i_rst_n            ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // CPU system bus (slave)                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_sel              ( w_irq_sel         ), // [ 1] Chip select
        .i_adr              ( w_bus_adr[2]      ), // [ 1] 0 = I_STAT, 1 = I_MASK
        .i_wdat             ( w_bus_wdat        ), // [32] Write data
        .i_byte_en          ( w_bus_byte_en     ), // [ 4] Byte-lane enables
        .i_we               ( w_bus_we          ), // [ 1] Write enable
        .i_re               ( w_bus_re          ), // [ 1] Read enable
        .o_rdat             ( w_irq_rdat        ), // [32] Read data
        .o_ack              ( w_irq_ack         ), // [ 1] Access-complete strobe
        //-----------------------------------------//------------------------------------
        // Interrupts                              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_irq_src          ( w_irq_src         ), // [11] Sources, I_STAT bit order
        .o_irq              ( w_cpu_irq         ));// [ 1] To the CPU (Cause.IP2)

    // Root counters: three 16-bit timers on the system clock, the GPU's dot clock and
    // hblank, or system clock / 8, raising IRQ4-6.
    ps1_timers u_ps1_timers
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] System clock
        .i_rst_n            ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // CPU system bus (slave)                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_sel              ( w_timer_sel       ), // [ 1] Chip select
        .i_adr              ( w_bus_adr[5:2]    ), // [ 4] Word offset from 0x1F801100
        .i_wdat             ( w_bus_wdat        ), // [32] Write data
        .i_byte_en          ( w_bus_byte_en     ), // [ 4] Byte-lane enables
        .i_we               ( w_bus_we          ), // [ 1] Write enable
        .i_re               ( w_bus_re          ), // [ 1] Read enable
        .o_rdat             ( w_timer_rdat      ), // [32] Read data
        .o_ack              ( w_timer_ack       ), // [ 1] Access-complete strobe
        //-----------------------------------------//------------------------------------
        // GPU timing                              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_dot              ( w_timer_dot       ), // [ 1] Dot clock
        .i_hblank           ( w_timer_hblank    ), // [ 1] Horizontal blank
        .i_vblank           ( w_timer_vblank    ), // [ 1] Vertical blank
        //-----------------------------------------//------------------------------------
        // Interrupts                              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_irq              ( w_timer_irq       ));// [ 3] IRQ4-6

    // Main RAM and BIOS: on chip, or outside on the o_mem_* port
    assign o_mem_sel     = w_ram_sel || (w_bios_sel && !w_bus_we);
    assign o_mem_bios    = w_bios_sel;
    assign o_mem_adr     = w_bus_adr[20:0];
    assign o_mem_wdat    = w_bus_wdat;
    assign o_mem_byte_en = w_bus_byte_en;
    assign o_mem_we      = w_bus_we && w_ram_sel;
    assign o_mem_re      = w_bus_re;

    generate
        if (EXT_MEM) begin : g_ext_mem
            assign w_ram_rdat  = i_mem_rdat;
            assign w_ram_ack   = i_mem_ack;
            assign w_bios_rdat = i_mem_rdat;
            assign w_bios_ack  = i_mem_ack;
        end else begin : g_mem
        // Main RAM: 2 MB at 0x00000000, mirrored up to 0x007FFFFF (i_adr keeps 21 bits).
        ps1_ram u_ps1_ram
        (   //-----------------------------------------//------------------------------------
            // Global signals                          // Size & Descriptions
            //-----------------------------------------//------------------------------------
            .i_clk              ( i_clk             ), // [ 1] System bus clock
            .i_rst_n            ( w_rst_n           ), // [ 1] Active-low reset
            //-----------------------------------------//------------------------------------
            // CPU system bus (slave)                  // Size & Descriptions
            //-----------------------------------------//------------------------------------
            .i_sel              ( w_ram_sel         ), // [ 1] Chip select
            .i_adr              ( w_bus_adr[20:0]   ), // [21] Byte address within RAM
            .i_wdat             ( w_bus_wdat        ), // [32] Write data
            .i_byte_en          ( w_bus_byte_en     ), // [ 4] Byte-lane enables
            .i_we               ( w_bus_we          ), // [ 1] Write enable
            .i_re               ( w_bus_re          ), // [ 1] Read enable
            .o_rdat             ( w_ram_rdat        ), // [32] Read data
            .o_ack              ( w_ram_ack         ));// [ 1] Access-complete strobe

        // BIOS: 512 KB mask ROM, mapped at 0x1FC00000.
        ps1_bios #(
            .BIOS_FILE         ( BIOS_FILE         )
        ) u_ps1_bios
        (   //-----------------------------------------//------------------------------------
            // Global signals                          // Size & Descriptions
            //-----------------------------------------//------------------------------------
            .i_clk              ( i_clk             ), // [ 1] System bus clock
            //-----------------------------------------//------------------------------------
            // CPU system bus (slave, read-only)       // Size & Descriptions
            //-----------------------------------------//------------------------------------
            .i_sel              ( w_bios_sel        ), // [ 1] Chip select
            .i_adr              ( w_bus_adr[18:0]   ), // [19] Byte address within ROM
            .i_re               ( w_bus_re          ), // [ 1] Read enable
            .o_rdat             ( w_bios_rdat       ), // [32] Read data
            .o_ack              ( w_bios_ack        ));// [ 1] Access-complete strobe
            wire w_unused_mem = &{1'b0, i_mem_rdat, i_mem_rdat_hi, i_mem_ack};
        end
    endgenerate

    // DMA controller: channels 2 (GPU), 3 (CD-ROM), 4 (SPU) and 6 (OTC) move words
    // between main RAM and the devices while the CPU waits.
    ps1_dma u_ps1_dma
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] System bus clock
        .i_rst_n            ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // CPU system bus (slave)                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_sel              ( w_dma_sel         ), // [ 1] Chip select
        .i_adr              ( w_bus_adr[6:2]    ), // [ 5] Word offset from 0x1F801080
        .i_wdat             ( w_bus_wdat        ), // [32] Write data
        .i_byte_en          ( w_bus_byte_en     ), // [ 4] Byte-lane enables
        .i_we               ( w_bus_we          ), // [ 1] Write enable
        .i_re               ( w_bus_re          ), // [ 1] Read enable
        .o_rdat             ( w_dma_rdat        ), // [32] Read data
        .o_ack              ( w_dma_ack         ), // [ 1] Access-complete strobe
        //-----------------------------------------//------------------------------------
        // System bus (master)                     // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_cpu_active       ( w_cpu_we || w_cpu_re ), // [ 1] The CPU has an access on
        .o_own              ( w_dma_own         ), // [ 1] The DMA owns the bus
        .o_mst_adr          ( w_dma_adr         ), // [32] RAM address
        .o_mst_wdat         ( w_dma_wdat        ), // [32] Write data
        .o_mst_we           ( w_dma_we          ), // [ 1] Write enable
        .o_mst_re           ( w_dma_re          ), // [ 1] Read enable
        .i_mst_rdat         ( w_bus_rdat        ), // [32] Read data
        .i_mst_ack          ( w_bus_ack && w_dma_own ), // [ 1] Access complete
        //-----------------------------------------//------------------------------------
        // Devices                                 // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_mdec_in_dreq     ( w_mdec_in_dreq    ), // [ 1] MDEC status 28
        .i_mdec_in_wrdy     ( w_mdec_in_wrdy    ), // [ 1] Input FIFO has room
        .o_mdec_in_wr       ( w_mdec_in_wr      ), // [ 1] Push a word
        .o_mdec_in_wdat     ( w_mdec_in_wdat    ), // [32] The word
        .i_mdec_out_dreq    ( w_mdec_out_dreq   ), // [ 1] MDEC status 27
        .i_mdec_out_rrdy    ( w_mdec_out_rrdy   ), // [ 1] Output FIFO holds a word
        .o_mdec_out_rd      ( w_mdec_out_rd     ), // [ 1] Take a word
        .i_mdec_out_rdat    ( w_mdec_out_rdat   ), // [32] The word
        .i_gpu_dreq         ( w_gpu_dreq        ), // [ 1] GPUSTAT 25
        .i_gpu_wrdy         ( w_gpu_wrdy        ), // [ 1] GP0 FIFO has room
        .i_gpu_rrdy         ( w_gpu_rrdy        ), // [ 1] GPUREAD holds a word
        .o_gpu_wr           ( w_gpu_dma_wr      ), // [ 1] Push a word
        .o_gpu_wdat         ( w_gpu_dma_wdat    ), // [32] The word
        .o_gpu_rd           ( w_gpu_dma_rd      ), // [ 1] Take GPUREAD
        .i_gpu_rdat         ( w_gpu_dma_rdat    ), // [32] GPUREAD
        .i_cd_dreq          ( w_cd_dreq         ), // [ 1] CD-ROM data ready
        .o_cd_rd            ( w_cd_dma_rd       ), // [ 1] Take a word
        .i_cd_rdat          ( w_cd_dma_rdat     ), // [32] The word
        .i_spu_wreq         ( w_spu_wreq        ), // [ 1] SPU transfer mode: DMA write
        .i_spu_rreq         ( w_spu_rreq        ), // [ 1] SPU transfer mode: DMA read
        .o_spu_wr           ( w_spu_dma_wr      ), // [ 1] Write a halfword
        .o_spu_wdat         ( w_spu_dma_wdat    ), // [16] The halfword
        .o_spu_rd           ( w_spu_dma_rd      ), // [ 1] Read a halfword
        .i_spu_rdat         ( w_spu_dma_rdat    ), // [16] The halfword
        .i_spu_ack          ( w_spu_dma_ack     ), // [ 1] Done
        //-----------------------------------------//------------------------------------
        // Interrupt                               // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_irq              ( w_dma_irq         ), // [ 1] IRQ3 (DICR bit 31)
        .o_ch               ( w_dma_ch          ));// [ 3] The channel running

    // MDEC: the motion decoder (FEAT-085), fed by DMA0 and emptied by DMA1.
    ps1_mdec u_ps1_mdec
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] System bus clock
        .i_rst_n            ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // CPU system bus (slave)                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_sel              ( w_mdec_sel        ), // [ 1] Chip select
        .i_adr              ( w_bus_adr[2:2]    ), // [ 1] 0 MDEC0, 1 MDEC1
        .i_wdat             ( w_bus_wdat        ), // [32] Write data
        .i_byte_en          ( w_bus_byte_en     ), // [ 4] Byte-lane enables
        .i_we               ( w_bus_we          ), // [ 1] Write enable
        .i_re               ( w_bus_re          ), // [ 1] Read enable
        .o_rdat             ( w_mdec_rdat       ), // [32] Read data
        .o_ack              ( w_mdec_ack        ), // [ 1] Access-complete strobe
        //-----------------------------------------//------------------------------------
        // DMA0 (in) and DMA1 (out)                // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_in_dreq          ( w_mdec_in_dreq    ), // [ 1] Room for a block
        .o_in_wrdy          ( w_mdec_in_wrdy    ), // [ 1] Room for a word
        .i_in_wr            ( w_mdec_in_wr      ), // [ 1] Push a word
        .i_in_wdat          ( w_mdec_in_wdat    ), // [32] The word
        .o_out_dreq         ( w_mdec_out_dreq   ), // [ 1] A block is ready
        .o_out_rrdy         ( w_mdec_out_rrdy   ), // [ 1] A word is ready
        .i_out_rd           ( w_mdec_out_rd     ), // [ 1] Take a word
        .o_out_rdat         ( w_mdec_out_rdat   ), // [32] The word
        .o_busy             ( w_mdec_busy       ));// [ 1] Status bit 29

    assign o_perf = {1'b0, w_mdec_busy, w_cpu_we || w_cpu_re, w_dma_ch, w_dma_own, w_cpu_fetch};

    // GPU: 2D/3D rasterizer, 1 MB VRAM, GP0/GP1 register interface.
    ps1_gpu #(
        .VRAM_ROWS          ( VRAM_ROWS         ),
        .EXT_VRAM           ( EXT_VRAM          )
    ) u_ps1_gpu
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] System bus clock
        .i_rst_n            ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // CPU system bus (slave)                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_sel              ( w_gpu_sel         ), // [ 1] Chip select
        .i_gp1              ( w_gpu_gp1         ), // [ 1] GP0 (data) vs GP1 (control) access
        .i_wdat             ( w_bus_wdat        ), // [32] Write data
        .i_we               ( w_bus_we          ), // [ 1] Write enable
        .i_re               ( w_bus_re          ), // [ 1] Read enable
        .o_rdat             ( w_gpu_rdat        ), // [32] Read data
        .o_ack              ( w_gpu_ack         ), // [ 1] Access-complete strobe
        //-----------------------------------------//------------------------------------
        // DMA2 (GPU) FIFO feed                    // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_dma_wr           ( w_gpu_dma_wr      ), // [ 1] Push a word into the GP0 FIFO
        .i_dma_wdat         ( w_gpu_dma_wdat    ), // [32] The word
        .o_dma_wrdy         ( w_gpu_wrdy        ), // [ 1] The FIFO has room
        .i_dma_rd           ( w_gpu_dma_rd      ), // [ 1] Take GPUREAD
        .o_dma_rdat         ( w_gpu_dma_rdat    ), // [32] GPUREAD
        .o_dma_rrdy         ( w_gpu_rrdy        ), // [ 1] GPUREAD holds a word
        .o_dma_req          ( w_gpu_dreq        ), // [ 1] GPUSTAT 25
        //-----------------------------------------//------------------------------------
        // Video timing / pixel output              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_vclk             ( i_vga_clk         ), // [ 1] VGA pixel clock
        .o_vga_hsync        ( o_vga_hsync       ), // [ 1] VGA horizontal sync
        .o_vga_vsync        ( o_vga_vsync       ), // [ 1] VGA vertical sync
        .o_vga_r            ( o_vga_r           ), // [ 8] VGA red signal
        .o_vga_g            ( o_vga_g           ), // [ 8] VGA green signal
        .o_vga_b            ( o_vga_b           ), // [ 8] VGA blue signal
        .o_vga_de           ( o_vga_de          ), // [ 1] In the visible 640 x 480
        //-----------------------------------------//------------------------------------
        // Video timing                            // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_hblank           ( w_gpu_hblank      ), // [ 1] Horizontal blank
        .o_vblank           ( w_gpu_vblank      ), // [ 1] Vertical blank (IRQ0)
        .o_dot              ( w_gpu_dot         ), // [ 1] Dot clock pulses
        //-----------------------------------------//------------------------------------
        // VRAM outside the GPU (EXT_VRAM = 1; with 0 the inputs are not used)
        //-----------------------------------------//------------------------------------
        .o_vram_we          ( o_vram_we         ), // [ 1] Port A write
        .o_vram_waddr       ( o_vram_waddr      ), // [19] Write address
        .o_vram_wdat        ( o_vram_wdat       ), // [16] Write data
        .o_vram_re          ( o_vram_re         ), // [ 1] Port A read
        .o_vram_raddr       ( o_vram_raddr      ), // [19] Read address
        .o_vram_w4          ( o_vram_w4         ), // [ 1] The write is of four pixels
        .o_vram_pf          ( o_vram_pf         ), // [ 2] The line read next
        .i_vram_rdat        ( i_vram_rdat       ), // [16] Read data
        .i_vram_wait        ( i_vram_wait       ), // [ 1] Hold the drawing engine
        .o_scan_vaddr       ( o_scan_vaddr      ), // [19] Scan-out address
        .i_scan_vdat        ( i_scan_vdat       ), // [16] Scan-out data
        .i_scan_vdat2       ( i_scan_vdat2      ), // [16] Scan-out data, x + 1
        .o_scan_lreq_stb    ( o_scan_lreq_stb   ), // [ 1] Scan-out read-ahead
        .o_scan_lreq_y      ( o_scan_lreq_y     ), // [ 9]
        .o_scan_lreq_x      ( o_scan_lreq_x     ), // [10]
        .o_scan_lreq_n      ( o_scan_lreq_n     ), // [11]
        //-----------------------------------------//------------------------------------
        // Interrupt                               // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_irq              ( w_gpu_irq         ));// [ 1] GPU interrupt request (IRQ1)

    // SPU: 24-channel ADPCM, 512 KB dedicated sound RAM.
    ps1_spu #(
        .EXT_RAM            ( EXT_MEM           )
    ) u_ps1_spu
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] System bus clock
        .i_rst_n            ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // CPU system bus (slave)                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_sel              ( w_spu_sel         ), // [ 1] Chip select
        .i_adr              ( w_bus_adr[9:2]    ), // [ 8] Word offset from 0x1F801C00
        .i_wdat             ( w_bus_wdat        ), // [32] Write data
        .i_byte_en          ( w_bus_byte_en     ), // [ 4] Byte-lane enables
        .i_we               ( w_bus_we          ), // [ 1] Write enable
        .i_re               ( w_bus_re          ), // [ 1] Read enable
        .o_rdat             ( w_spu_rdat        ), // [32] Read data
        .o_ack              ( w_spu_ack         ), // [ 1] Access-complete strobe
        //-----------------------------------------//------------------------------------
        // DMA4 (SPU) transfer FIFO                // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_dma_wr           ( w_spu_dma_wr      ), // [ 1] Write a halfword (held)
        .i_dma_wdat         ( w_spu_dma_wdat    ), // [16] The halfword
        .i_dma_rd           ( w_spu_dma_rd      ), // [ 1] Read a halfword (held)
        .o_dma_rdat         ( w_spu_dma_rdat    ), // [16] The halfword
        .o_dma_ack          ( w_spu_dma_ack     ), // [ 1] Done
        .o_dma_req          ( w_spu_wreq        ), // [ 1] Transfer mode: DMA write
        .o_dma_rreq         ( w_spu_rreq        ), // [ 1] Transfer mode: DMA read
        //-----------------------------------------//------------------------------------
        // CD digital audio (from ps1_cdrom)       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_cdda_l           ( w_cdda_l          ), // [16] Left channel CD-DA sample
        .i_cdda_r           ( w_cdda_r          ), // [16] Right channel CD-DA sample
        .i_cdda_valid       ( w_cdda_valid      ), // [ 1] CD-DA sample-rate strobe
        //-----------------------------------------//------------------------------------
        // Audio output                            // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_aud_l            ( o_aud_l           ), // [16] Left channel PCM sample
        .o_aud_r            ( o_aud_r           ), // [16] Right channel PCM sample
        .o_aud_valid        ( o_aud_valid       ), // [ 1] Sample-rate strobe
        .o_late             ( o_spu_late        ), // [ 1] A frame overran (sticky)
        .o_ff_move          (                   ), // [ 1] The transfer FIFO moves (benches)
        //-----------------------------------------//------------------------------------
        // External sound RAM (EXT_MEM = 1)        // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_ram_we           ( o_sram_we         ), // [ 1] Write request
        .o_ram_re           ( o_sram_re         ), // [ 1] Read request
        .o_ram_addr         ( o_sram_addr       ), // [18] Halfword address
        .o_ram_wdat         ( o_sram_wdat       ), // [16] Write data
        .i_ram_rdat         ( i_sram_rdat       ), // [16] Read data
        .i_ram_rdy          ( i_sram_rdy        ), // [ 1] Request taken
        //-----------------------------------------//------------------------------------
        // Interrupt                               // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_irq              ( w_spu_irq         ));// [ 1] SPU interrupt request (IRQ9)

    // CD-ROM: disc image streamed from an SD card over SPI in place of a physical drive.
    ps1_cdrom u_ps1_cdrom
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] System bus clock
        .i_rst_n            ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // CPU system bus (slave)                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_sel              ( w_cdrom_sel       ), // [ 1] Chip select
        .i_wdat             ( w_bus_wdat        ), // [32] Write data (register n in lane n)
        .i_byte_en          ( w_bus_byte_en     ), // [ 4] Byte-lane enables
        .i_we               ( w_bus_we          ), // [ 1] Write enable
        .i_re               ( w_bus_re          ), // [ 1] Read enable
        .o_rdat             ( w_cdrom_rdat      ), // [32] Read data
        .o_ack              ( w_cdrom_ack       ), // [ 1] Access-complete strobe
        //-----------------------------------------//------------------------------------
        // DMA3 (CDROM) sector readout             // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_dma_rd           ( w_cd_dma_rd       ), // [ 1] Take a word
        .o_dma_rdat         ( w_cd_dma_rdat     ), // [32] The word
        .o_dma_req          ( w_cd_dreq         ), // [ 1] Data ready
        //-----------------------------------------//------------------------------------
        // CD digital audio (to SPU mixer)         // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_cdda_l           ( w_cdda_l          ), // [16] Left channel CD-DA sample
        .o_cdda_r           ( w_cdda_r          ), // [16] Right channel CD-DA sample
        .o_cdda_valid       ( w_cdda_valid      ), // [ 1] Sample-rate strobe
        //-----------------------------------------//------------------------------------
        // Disc image                              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_img_present      ( i_img_present     ), // [ 1] An image is there
        .o_img_req          ( o_img_req         ), // [ 1] Send the header or a sector
        .o_img_hdr          ( o_img_hdr         ), // [ 1] The header
        .o_img_lba          ( o_img_lba         ), // [20] The sector
        .i_img_valid        ( i_img_valid       ), // [ 1] One byte of it
        .i_img_data         ( i_img_data        ), // [ 8] The byte
        //-----------------------------------------//------------------------------------
        // Interrupt                               // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_irq              ( w_cdrom_irq       ));// [ 1] CD-ROM interrupt request (IRQ2)

    // I/O: 2x controller/memory-card ports, SIO1 auxiliary serial port.
    ps1_io u_ps1_io
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] System bus clock
        .i_rst_n            ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // CPU system bus (slave)                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_sel              ( w_io_sel          ), // [ 1] Chip select
        .i_adr              ( w_bus_adr[4:2]    ), // [ 3] Word offset from 0x1F801040
        .i_wdat             ( w_bus_wdat        ), // [32] Write data
        .i_byte_en          ( w_bus_byte_en     ), // [ 4] Byte-lane enables
        .i_we               ( w_bus_we          ), // [ 1] Write enable
        .i_re               ( w_bus_re          ), // [ 1] Read enable
        .o_rdat             ( w_io_rdat         ), // [32] Read data
        .o_ack              ( w_io_ack          ), // [ 1] Access-complete strobe
        //-----------------------------------------//------------------------------------
        // Controller / memory card port 1         // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_ctl1_cmd         ( o_ctl1_cmd        ), // [ 1] Serial command data to peripheral
        .i_ctl1_dat         ( i_ctl1_dat        ), // [ 1] Serial data from peripheral
        .o_ctl1_att_n       ( o_ctl1_att_n      ), // [ 1] Attention/select (active low)
        .o_ctl1_clk         ( o_ctl1_clk        ), // [ 1] Serial shift clock
        .i_ctl1_ack_n       ( i_ctl1_ack_n      ), // [ 1] Acknowledge (active low)
        //-----------------------------------------//------------------------------------
        // Controller / memory card port 2         // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_ctl2_cmd         ( o_ctl2_cmd        ), // [ 1] Serial command data to peripheral
        .i_ctl2_dat         ( i_ctl2_dat        ), // [ 1] Serial data from peripheral
        .o_ctl2_att_n       ( o_ctl2_att_n      ), // [ 1] Attention/select (active low)
        .o_ctl2_clk         ( o_ctl2_clk        ), // [ 1] Serial shift clock
        .i_ctl2_ack_n       ( i_ctl2_ack_n      ), // [ 1] Acknowledge (active low)
        //-----------------------------------------//------------------------------------
        // SIO1 (auxiliary serial port)            // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_sio1_tx          ( o_sio1_tx         ), // [ 1] Serial transmit
        .i_sio1_rx          ( i_sio1_rx         ), // [ 1] Serial receive
        //-----------------------------------------//------------------------------------
        // Interrupts                              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_irq_pad          ( w_io_irq_pad      ), // [ 1] Controller/memory-card interrupt (IRQ7)
        .o_irq_sio1         ( w_io_irq_sio1     ));// [ 1] SIO1 interrupt (IRQ8)

endmodule : ps1
`default_nettype wire
