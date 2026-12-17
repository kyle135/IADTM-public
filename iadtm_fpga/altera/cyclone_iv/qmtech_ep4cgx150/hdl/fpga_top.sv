//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        fpga_top.sv
//  Module:      fpga_top
//  Target:      "XU" Cyclone IV GX core board (EP4CGX150DF27I7, 672-FBGA)
//                 + custom I/O daughterboard on J4/J5
//  Source:      Core board: AliExpress Cyclone IV GX core board, sch Rev 1.0 / 2010-06
//
//  Description:
//      Top-level wrapper for the quad-core MIPS32 (4× mips32_1x4) SoC on the EP4CGX150 GX
//      core board with the custom I/O daughterboard. Multi-core variant with per-core
//      I-cache stubs and shared AHB arbiters. All cores share dual SDR SDRAM (core board
//      + J5 daughterboard), 12-bit VGA, a UART (CP2102 USB-TTL module), and SPI-NOR (BIOS)
//      + microSD (disk) memory tier.
//
//      Physical memory map (MIPS: kseg0 cached @ 0x8000_0000, kseg1 uncached @ 0xA000_0000):
//          0x0000_0000 .. 0x01FF_FFFF   SDRAM #1  (32 MB, core board bank 6)  main memory
//          0x0200_0000 .. 0x05FF_FFFF   SDRAM #2  (64 MB, J5 Tang PMOD)       main memory, contiguous with #1
//        (any other address that is not the boot ROM or the APB window reaches SDRAM #1 and
//         wraps at its 32 MB, as before)
//          0x1000_0000 .. 0x1000_01FF   APB peripheral window (8 x 64 B slots; see below)
//          0x1FC0_0000 .. 0x1FC0_3FFF   boot ROM  (16 KB, M9K)  reset vector; stage-0 loader
//
//      JTAG debug (HW-017, DEBUG_ENABLE): virtual JTAG node 0 on the USB-Blaster drives
//      mips32_1x4_debug, a data-bus master that reads and writes any of the above, holds
//      or releases each core, and samples each core's fetch address. Host tool:
//      iadtm_ip/units/cpu/mips32_1x4/host/mips32_1x4_dbg.py.
//
//      Memory / storage tiers:
//        Block RAM (M9K) - boot ROM @ 0x1FC0_0000 (16 KB; fastest). One 16-M9K copy per
//                          CPU port: the i_ port fetches stage-0, the d_ port reads its
//                          .rodata and .data image (32 M9K blocks in all).
//        SDR SDRAM #1    - 256 Mbit (16M x 16), core board bank 6; CPU main memory (arbiter).
//        SDR SDRAM #2    - Sipeed Tang PMOD 64 MB dual-particle (2x 256Mbit x16, 143 MHz),
//                          J5/CONN B; CPU main memory at 0x0200_0000 (apb_sdram's halfword memory
//                          port, driven by the same sequencer as SDRAM #1) and an APB register
//                          window at slot 6. TANG SDRAM V1.1 = dual 256Mbit x16 dies,
//                          single CS0, no CKE (tied on-module); 13 row/9 col/2 bank + a
//                          die-select bit = 64 MB. sdram_512m16_controller (COL=10, A9=die-select)
//                          drives the full 64 MB (ported from LicheeTang25k_SDRAM). The
//                          controller runs on the 50 MHz PLL tap (sys_pll c1) via a CDC in
//                          apb_sdram; the APB register file stays at 25 MHz.
//        microSD "disk"  - iCESugar Pmod SDCARD (J5/CONN B); apb_sdcard 4-bit SDIO at slot 7.
//        SPI-NOR flash   - Digilent Pmod SF3 (32 MB / 256 Mbit QSPI), J4/CONN A; firmware
//                          store (stage-1 loader + Linux kernel/DTB), read via apb_spi_nor
//                          = apb_spi master at slot 3 (SC=8/SA=32/SD=32; single-lane SPI
//                          out of reset, 1-1-4 / 1-4-4 quad reads via its QSPI register).
//
//      Boot flow (first-stage bootloader model):
//        1. Reset -> 0xBFC0_0000 (kseg1). Fetch from the boot ROM (stage-0, in block RAM,
//           loaded from EPCS with the FPGA bitstream).
//        2. Stage-0 (first-stage bootloader): bring up console, then copy the Linux kernel
//           (+ optional stage-1 loader) from SPI-NOR (SF3) via apb_spi_nor into SDRAM #1.
//        3. Jump to the image in SDRAM #1 (kseg0 @ 0x8000_0000, cached).
//        4. Linux enables MMU/TLB and mounts the ext4 rootfs on the microSD (apb_sdcard).
//        NOTE: apb_spi_nor is implemented at slot 3 (apb_peripherals) -- an APB SPI master
//        (apb_spi) driving the Pmod SF3 NOR, single-lane or quad I/O.
//
//      APB peripheral window (64-byte slots, d_ port, HADDR[31:16]==0x1000, PADDR[8:6]=slot):
//          0x1000_0000 .. 0x1000_003F   apb_vga (12-bit RGB)   (slot 0)
//          0x1000_0040 .. 0x1000_007F   -- reserved --         (slot 1)
//          0x1000_0080 .. 0x1000_00BF   apb_uart (CP2102 USB-TTL) (slot 2)
//          0x1000_00C0 .. 0x1000_00FF   apb_spi_nor (SF3 NOR)  (slot 3)
//          0x1000_0100 .. 0x1000_013F   -- reserved --         (slot 4)
//          0x1000_0140 .. 0x1000_017F   -- reserved --         (slot 5)
//          0x1000_0180 .. 0x1000_01BF   apb_sdram (SDRAM #2)   (slot 6)
//          0x1000_01C0 .. 0x1000_01FF   apb_sdcard (disk)      (slot 7)
//        (Slots 1/4/5 are reserved -- they return PSLVERR. apb_spi_nor (SF3 NOR flash)
//         occupies slot 3.)
//
//      Current state:
//        - Port list and structure FINAL for the board hardware + I/O-board decisions
//          (12-bit VGA, UART via CP2102 USB-TTL module, SPI-NOR + microSD).
//        - Reset synchronizer + LED[0] heartbeat real. All CPUs run from the PLL-derived 25 MHz
//          clock (50 MHz input ÷ 2).
//        - Multi-core (4×) architecture with per-core I-cache stubs and shared AHB arbiters
//          (priority: CPU0 > CPU1 > CPU2 > CPU3 for deterministic boot).
//        - SDRAM arbiter updated to handle 4-core contention (still i_ priority over d_).
//        - >>PORT-MAP RECONCILIATION<<: the apb_peripherals / sdram / new-IP instances
//          below assume the updated module interfaces for this board (12-bit VGA buses,
//          UART, SPI-NOR + microSD slots, 256 Mbit controller). Reconcile every
//          line tagged >>VERIFY<< against your actual module port lists.
//
//      Status (this list was a TODO list; the first two items are done):
//        - 256 Mbit SDRAM controller = sdram_256m16_controller (re-param of the
//          controller engine: ROW_BITS=13, COL_BITS=9, T_REFI_NS=7800). Done.
//        - 12-bit VGA: apb_vga at slot 0. Done. apb_sdcard (disk, 4-bit SDIO) at slot 7
//          and apb_sdram (SDRAM #2, 64 MB dual-particle) at slot 6 are both implemented and wired.
//          apb_spi_nor (BIOS) drives the Pmod SF3 flash pins (assigned on J4/CONN A) via
//          an apb_spi master at slot 3 (single-lane or quad I/O).
//        - Provisioned-but-unpopulated footprints (7-seg, buzzer, IR) tied off.
//        - top_tb.sv (multi-core variant).
//
//  Date:        2026-06-04
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none
module fpga_top
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter SYS_CLK_HZ = 50_000_000,      // System clock frequency in Hz (from the on-board oscillator)
    parameter CPU_CLK_HZ = 25_000_000,      // CPU clock frequency in Hz (PLL-derived: 50 MHz ÷ 2 for all 4 cores)
    parameter BOOT_ROM_HEX = "../../../../../iadtm_ip/units/cpu/mips32_1x4/hdl/boot_rom.hex", // Stage-0 image for both boot ROM ports ($readmemh; relative to syn/ for Quartus)
    parameter bit DCACHE_ENABLE = 1'b1,     // Per-core D-caches (mips32_1x4 DCACHE_ENABLE); syn/fpga_top_nodc.qsf sets 0
    parameter bit DEBUG_ENABLE = 1'b1       // JTAG debug block (mips32_1x4 DEBUG_ENABLE, HW-017) on virtual JTAG node 0
)  (//--------------------------------------//-------------------------------------------
    // Clocks and reset                     // DescriptionS
    //--------------------------------------//-------------------------------------------
    input  wire        I_CLK,               // 50 MHz on-board oscillator
    input  wire        I_RST_N,             // Active-low reset push-button
    //--------------------------------------//-------------------------------------------
    // User LEDs / buttons                  // DescriptionS
    //--------------------------------------//-------------------------------------------
    output wire [ 1:0] O_LEDS,              // user LEDs D1/D2, active-low (low = lit)
    // KEY0 is I_RST_N and KEY1 is unused; the carrier has no other buttons.
    //--------------------------------------//-------------------------------------------
    // SDR SDRAM #1  (core board, bank 6)   // 256 Mbit (16M x 16)
    //--------------------------------------//-------------------------------------------
    output wire        O_SD_CLK,            // SDRAM clock
    output wire        O_SD_CKE,            // Clock enable
    output wire        O_SD_CS_N,           // Chip select (active-low)
    output wire        O_SD_RAS_N,          // Row address strobe (active-low)
    output wire        O_SD_CAS_N,          // Column address strobe (active-low)
    output wire        O_SD_WE_N,           // Write enable (active-low)
    output wire        O_SD_LDQM,           // DQ0..7  mask
    output wire        O_SD_UDQM,           // DQ8..15 mask
    output wire [ 1:0] O_SD_BS,             // Bank select
    output wire [12:0] O_SD_A,              // Row/column address (A0-A12)
    inout  wire [15:0] T_SD_DQ,             // 16-bit data bus
    //--------------------------------------//-------------------------------------------
    // 12-bit VGA (resistor ladder)         // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_VGA_HSYNC,         // Horizontal sync
    output wire        O_VGA_VSYNC,         // Vertical sync
    output wire [ 3:0] O_VGA_R,             // Red (MSB..LSB into the ladder)
    output wire [ 3:0] O_VGA_G,             // Green
    output wire [ 3:0] O_VGA_B,             // Blue
    //--------------------------------------//-------------------------------------------
    // UART                                 // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_UART_TXD,          // FPGA TX -> on-board CH340 RXD (V21)
    input  wire        I_UART_RXD,          // FPGA RX <- on-board CH340 TXD (W22)
    output wire        O_UART_GND,          // CP2102 GND ref - FPGA drives low (CONN A pin 25 / B15)
    //--------------------------------------//-------------------------------------------
    // SPI-NOR flash - Pmod SF3 (J4/CONN A) // Digilent 410-341, 32 MB / 256 Mbit QSPI
    //--------------------------------------//-------------------------------------------
    output wire        O_FLASH_CS_N,        // Chip select (active-low)
    output wire        O_FLASH_CLK,         // Serial clock
    inout  wire [ 3:0] T_FLASH_IO,          // QSPI data IO0..IO3 (IO0=MOSI,IO1=MISO)
    //--------------------------------------//-------------------------------------------
    // microSD  (disk, 4-bit SD mode)       // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_SD_CARD_CLK,       // SD clock  (iCESugar SDCARD: SD_CLK)
    inout  wire        T_SD_CARD_CMD,       // SD command (SD_CMD)
    inout  wire [ 3:0] T_SD_CARD_DAT,       // SD data DAT0..DAT3 (SD_D0..D3)
    // NOTE: the iCESugar Pmod-SDCARD has no card-detect pin, so I_SD_CARD_CD is removed;
    //       apb_sdcard's CD input is tied "present" below.
    //--------------------------------------//-------------------------------------------
    // SDR SDRAM #2 (Sipeed Tang PMOD, J5)  // 64 MB dual-particle (2x 256Mbit x16, 143 MHz), 16-bit bus
    //--------------------------------------//-------------------------------------------
    output wire        O_SD2_CLK,           // SDRAM #2 clock
    output wire        O_SD2_CS_N,          // Chip select (active-low)
    output wire        O_SD2_RAS_N,         // Row address strobe (active-low)
    output wire        O_SD2_CAS_N,         // Column address strobe (active-low)
    output wire        O_SD2_WE_N,          // Write enable (active-low)
    output wire        O_SD2_LDQM,          // DQ0..7  mask
    output wire        O_SD2_UDQM,          // DQ8..15 mask
    output wire [ 1:0] O_SD2_BS,            // Bank select
    output wire [12:0] O_SD2_A,             // Row/column address (A0-A12)
    inout  wire [15:0] T_SD2_DQ             // 16-bit data bus
    // NOTE: J5/CONN B carries no SDRAM CKE pin; the Tang module ties CKE high.
    // The Tang VIN/GND and SD-card VCC/GND balls are NOT driven by the FPGA -- power comes
    // from the power carrier's 3V3/GND rails, so those balls are left unused (see the QSF).
    // The carrier has no buzzer or IR receiver (HW-015 withdrawn), so the O_BEEP and
    // I_IR ports of the earlier I/O-board design are gone.
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {                      // State encoding for the shared i_/d_ to SDRAM arbiter/sequencer.
        ST_SDRAM_IDLE     = 3'd0,                   // Waiting for a request from either port
        ST_SDRAM_ISSUE_LO = 3'd1,                   // Issuing the 1st SDRAM command
        ST_SDRAM_WAIT_LO  = 3'd2,                   // Waiting for the response to the 1st SDRAM command
        ST_SDRAM_ISSUE_HI = 3'd3,                   // Issuing the 2nd SDRAM command for a 32-bit transfer
        ST_SDRAM_WAIT_HI  = 3'd4,                   // Waiting for the response to the 2nd SDRAM command
        ST_SDRAM_LB_WAIT  = 3'd5                    // FEAT-043: waiting for a word of the line being read into the line buffer
    } sdram_arb_state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Resets and clock generation                  //-----------------------------------
    wire        w_pll_locked;                       // PLL Locked
    wire        w_clk_100mhz;                       // 100MHz PLL output
    wire        w_clk_50mhz;                        // 50MHz PLL output
    wire        w_clk_25mhz;                        // 25 MHz CPU clock
    reg  [31:0] r_rst_n_sr_100mhz;                  // Reset shift register for 100 MHz
    reg  [31:0] r_rst_n_sr_50mhz;                   // Reset shift register for 50 MHz
    reg  [31:0] r_rst_n_sr_25mhz;                   // Reset shift register, 25 MHz domain
    wire        w_rst_n_100mhz;                     // Synchronized reset for 100 MHz
    wire        w_rst_n_50mhz;                      // Synchronized reset for 50 MHz
    wire        w_rst_n_25mhz;                      // Synchronized reset, 25 MHz domain
    reg  [24:0] r_heartbeat   = 25'd0;              // Heartbeat counter for LED blinky
    // CPU / bus control signals.                   //-----------------------------------
    wire        w_cpu_clk;                          // CPU clock (SYS_CLK/2)
    wire        w_cpu_rst_n;                         // CPU reset (asynchronous, active-high)
    wire        w_periph_hsel;                      // Peripheral window select
    wire        w_i_bootrom_sel;                    // Instruction boot ROM select
    reg         r_i_bootrom_dphase = 1'b0;          // Last accepted i_ address phase was a boot ROM fetch
    wire        w_d_bootrom_sel;                    // Data boot ROM select
    wire [31:0] w_d_bootrom_HRDATA;                 // Data boot ROM read data
    reg         r_d_bootrom_dphase = 1'b0;          // Last accepted d_ address phase was a boot ROM read
    reg         r_d_periph_dphase = 1'b0;           // Accepted d_ address phase selected APB
    wire        w_i_sdram_req;                      // Instruction port SDRAM request
    wire        w_d_sdram_req;                      // Data port SDRAM request
    wire        w_i_HREADY;                         // Instruction port ready
    wire        w_i_win;                            // Instruction port SDRAM access window 
    wire        w_d_win;                            // Data port SDRAM access window
    wire [31:0] w_i_HRDATA_mux;                     // Instruction port HRDATA mux
    wire [31:0] w_d_HRDATA_mux;                     // Data port HRDATA mux
    wire        w_bridge_HREADY;                    // Peripheral bridge HREADY
    wire [31:0] w_bridge_HRDATA;                    // Peripheral bridge HRDATA
    // APB peripheral control signals               //-----------------------------------
    wire        w_apb_psel;                         // APB peripheral select
    wire        w_apb_penable;                      // APB peripheral enable
    wire        w_apb_pwrite;                       // APB peripheral write
    wire [31:0] w_apb_paddr;                        // APB peripheral address
    wire [31:0] w_apb_pwdata;                       // APB peripheral write data
    wire [31:0] w_apb_prdata;                       // APB peripheral read data
    wire        w_apb_pready;                       // APB peripheral ready
    wire        w_apb_pslverr;                      // APB peripheral slave error
    // CPU AHB master control signals               //-----------------------------------
    wire        w_cpu_i_HSEL;                       // CPU Instruction HSEL
    wire        w_cpu_d_HSEL;                       // CPU Data HSEL
    wire        w_cpu_i_HWRITE;                     // CPU Instruction HWRITE
    wire        w_cpu_d_HWRITE;                     // CPU Data HWRITE
    wire [ 1:0] w_cpu_i_HTRANS;                     // CPU Instruction HTRANS
    wire [ 1:0] w_cpu_d_HTRANS;                     // CPU Data HTRANS
    wire [ 2:0] w_cpu_i_HSIZE;                      // CPU Instruction HSIZE
    wire [ 2:0] w_cpu_d_HSIZE;                      // CPU Data HSIZE
    wire [ 3:0] w_cpu_i_HPROT;                      // CPU Instruction HPROT
    wire [ 3:0] w_cpu_d_HPROT;                      // CPU Data HPROT
    wire [31:0] w_cpu_i_HADDR;                      // CPU Instruction HADDR
    wire [31:0] w_cpu_d_HADDR;                      // CPU Data HADDR
    wire [31:0] w_cpu_i_HWDATA;                     // CPU Instruction HWDATA
    wire [31:0] w_cpu_d_HWDATA;                     // CPU Data HWDATA
    wire [31:0] w_cpu_i_HRDATA;                     // CPU Instruction HRDATA
    wire [31:0] w_d_HRDATA;                         // CPU Data HRDATA
    wire        w_d_HREADY;                         // CPU Data HREADY
    wire        w_d_sdram_ready;                    // No d_ SDRAM data phase waits; a d_ address phase may be taken (BUG-052)
    // SDRAM controller interface signals           //-----------------------------------
    wire        w_sdram_cmd_ready;                  // Command ready, from the target of the current transaction
    wire        w_sdram_rsp_valid;                  // Response valid, from that target
    wire [15:0] w_sdram_rsp_rdata;                  // Response read data, from that target
    wire        w_sdram1_cmd_ready;                 // SDRAM #1 controller: command ready
    wire        w_sdram1_rsp_valid;                 // SDRAM #1 controller: response valid
    wire [15:0] w_sdram1_rsp_rdata;                 // SDRAM #1 controller: response read data
    wire [2:0]  w_sdram1_wr_beat;                   // SDRAM #1 controller: write beat being taken (BURST_LEN = 2)
    wire        w_sdram1_rd_valid;                  // SDRAM #1 controller: read beat valid
    wire [2:0]  w_sdram1_rd_beat;                   // SDRAM #1 controller: index of that read beat (0-7 in a line read)
    wire [15:0] w_sdram1_rd_data;                   // SDRAM #1 controller: data of that read beat
    wire        w_sdram2_cmd_ready;                 // SDRAM #2 memory port: command ready
    wire        w_sdram2_rsp_valid;                 // SDRAM #2 memory port: command done
    wire [15:0] w_sdram2_rsp_rdata;                 // SDRAM #2 memory port: read data
    wire        w_sdram_init_done;                  // SDRAM initialization done
    wire        w_sdram_busy;                       // SDRAM busy with a command (can't accept new commands)
    reg         r_sdram_cmd_valid = 1'b0;           // SDRAM command valid
    reg         r_sdram_cmd_write = 1'b0;           // SDRAM command write (vs. read)
    reg  [24:0] r_sdram_cmd_addr  = 25'd0;          // SDRAM command address (halfword indexed for 16-bit data bus; SDRAM #1 uses [23:0])
    reg         r_sdram_sel2       = 1'b0;          // Target of the current transaction: SDRAM #2 (vs. SDRAM #1)
    reg  [15:0] r_sdram_cmd_wdata = 16'd0;          // SDRAM command write data (halfword)
    reg  [1:0]  r_sdram_cmd_wstrb = 2'b11;          // SDRAM command write strobe (which byte lanes are valid in r_sdram_cmd_wdata; for writes only)
    reg         r_sdram_owner_is_i = 1'b0;          // Flag to track whether the current SDRAM transaction is from the i_ port (vs. d_ port)
    reg         r_sdram_xact_write = 1'b0;          // write or read flag for the current SDRAM transaction
    reg  [ 2:0] r_sdram_xact_hsize = 3'b010;        // Word Size Access
    reg  [31:0] r_sdram_xact_addr  = 32'd0;         // Full 32-bit address
    reg  [31:0] r_sdram_xact_wdata = 32'd0;         // Full 32-bit write data 
    reg  [24:0] r_sdram_cmd0_addr  = 25'd0;         // Halfword address for the 1st SDRAM command
    reg  [24:0] r_sdram_cmd1_addr  = 25'd0;         // Halfword address for the 2nd SDRAM command
    reg  [15:0] r_sdram_cmd0_wdata = 16'd0;         // Write data for the 1st SDRAM command
    reg  [15:0] r_sdram_cmd1_wdata = 16'd0;         // Write data for the 2nd SDRAM command
    reg  [ 1:0] r_sdram_cmd0_wstrb = 2'b11;         // Write strobe for the 1st SDRAM command
    reg  [ 1:0] r_sdram_cmd1_wstrb = 2'b11;         // Write strobe for the 2nd SDRAM command
    reg         r_sdram_cmd0_upper = 1'b0;          // Upper halfword flag for the 1st SDRAM command
    reg         r_sdram_cmd1_upper = 1'b1;          // Upper halfword flag for the 2nd SDRAM command
    reg         r_sdram_need_cmd1  = 1'b1;          // Flag to track whether a 2nd SDRAM command is needed
    reg         r_sdram_burst2     = 1'b0;          // FEAT-043: a word to SDRAM #1 as one burst of two halfwords
    reg  [2:0]  r_sdram_cmd_len    = 3'd0;          // SDRAM #1 i_cmd_len: beats with data - 1 (7 for a line read)
    // FEAT-043 line buffer: the last 16-byte line read from SDRAM #1. Every SDRAM #1 read is
    // served from it; a miss reads the whole line as one chained read (eight halfwords,
    // the requested word first), and the word is returned as soon as it arrives while the
    // rest of the line streams in. Writes to the buffered line are merged into it.
    reg  [20:0] r_lb_tag           = 21'd0;         // byte address A[24:4] of the buffered line
    reg         r_lb_tag_valid     = 1'b0;          // the buffer holds (or is filling) that line
    reg  [3:0]  r_lb_valid         = 4'd0;          // words of the line that have arrived
    reg  [31:0] r_lb_data [0:3];                    // the line, by word
    reg  [1:0]  r_lb_start         = 2'd0;          // word the line read started at (beat 0)
    reg         r_lb_filling       = 1'b0;          // a line read is in flight
    reg  [1:0]  r_lb_want          = 2'd0;          // word ST_SDRAM_LB_WAIT is waiting for
    reg         r_sdram_fill       = 1'b0;          // the transaction in ISSUE_LO is a line read
    reg  [31:0] r_sdram_read_accum = 32'd0;         // Accumulate read data from the SDRAM
    reg  [31:0] r_sdram_read_mask  = 32'hFFFF_FFFF; // Mask to apply to the accumulated SDRAM read data
    reg  [31:0] r_sdram_i_rdata    = 32'd0;         // Read data
    reg  [31:0] r_sdram_d_rdata    = 32'd0;         // Read Data
    reg         r_sdram_done_i     = 1'b0;          // Done signal for the CPU i_ port
    reg         r_sdram_done_d     = 1'b0;          // Done signal for the CPU d_ port
    sdram_arb_state_t r_sdram_state = ST_SDRAM_IDLE;// State register for the shared i_/d_ to SDRAM arbiter/sequencer.
    wire [ 7:0] w_cpu_irq;                          // CPU interrupt request lines
    wire        w_dbg_tck;                          // Virtual JTAG node 0 (mips32_1x4 debug): TCK
    wire        w_dbg_tdi;                          //   TDI
    wire        w_dbg_tdo;                          //   TDO
    wire        w_dbg_cdr;                          //   Capture-DR
    wire        w_dbg_sdr;                          //   Shift-DR
    wire        w_dbg_udr;                          //   Update-DR
    wire        w_periph_irq;                       // microSD (apb_sdcard) IRQ
    wire        w_flash_cs_n;                       // SPI-NOR (apb_spi_nor) chip select
    wire        w_flash_sclk;                       // SPI-NOR serial clock
    wire [ 3:0] w_flash_io;                         // SPI-NOR DQ0..DQ3 out (DQ0 = MOSI)
    wire [ 3:0] w_flash_io_oe;                      // SPI-NOR DQ0..DQ3 output enables

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Clock/reset generation and peripheral window select.
    assign w_rst_n_100mhz = r_rst_n_sr_100mhz[31];  // Synchronized reset for the 100MHz
    assign w_rst_n_50mhz = r_rst_n_sr_50mhz[31];    // Synchronized reset for 50MHz
    assign w_rst_n_25mhz = r_rst_n_sr_25mhz[31];    // Synchronized reset, 25 MHz domain
    //
    assign w_periph_hsel   = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:16] == 16'h1000);
    assign w_i_bootrom_sel = w_cpu_i_HSEL & (w_cpu_i_HADDR[31:14] == 18'h07F00); // 16 KB: 0x1FC0_0000-0x1FC0_3FFF
    assign w_d_bootrom_sel = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:14] == 18'h07F00); // same window on the d_ port
    assign w_i_sdram_req   = w_cpu_i_HSEL & w_cpu_i_HTRANS[1] & ~w_i_bootrom_sel;
    assign w_d_sdram_req   = w_cpu_d_HSEL & w_cpu_d_HTRANS[1] & ~w_periph_hsel & ~w_d_bootrom_sel;
    // Which SDRAM serves a non-ROM, non-peripheral access is decided at the start of a
    // transaction (SDRAM_ARB): SDRAM #2 owns 0x0200_0000-0x05FF_FFFF (the 64 MB just above
    // SDRAM #1; A[31:27] = 0 and A[26:25] = 01 or 10); every other address goes to SDRAM #1
    // as before, wrapping at its 32 MB.
    // The sequencer's command interface to its target (SDRAM #1 controller or SDRAM #2 memory port)
    assign w_sdram_cmd_ready = r_sdram_sel2 ? w_sdram2_cmd_ready : w_sdram1_cmd_ready;
    assign w_sdram_rsp_valid = r_sdram_sel2 ? w_sdram2_rsp_valid : w_sdram1_rsp_valid;
    assign w_sdram_rsp_rdata = r_sdram_sel2 ? w_sdram2_rsp_rdata : w_sdram1_rsp_rdata;
    // HRDATA muxes: instruction port can see either boot ROM or SDRAM data; data port 
    // can see either peripheral bridge or SDRAM data. The winning port(s) for the SDRAM
    // access windows will see the SDRAM data and have their HREADY delayed until the 
    // SDRAM transaction completes, while the losing port(s) will see the peripheral 
    // bridge data (which is typically safe to return immediately since peripherals 
    // should be designed to respond within a single cycle, but if they don't then the 
    // CPU will just have to wait until they do). Boot ROM reads are selected by
    // r_i_bootrom_dphase / r_d_bootrom_dphase, not by the live address: see
    // BOOTROM_DPHASE.
    assign w_i_HRDATA_mux  = r_i_bootrom_dphase ? w_cpu_i_HRDATA : r_sdram_i_rdata;
    assign w_d_HRDATA_mux  = r_d_bootrom_dphase ? w_d_bootrom_HRDATA
                           : (r_d_periph_dphase || w_periph_hsel) ? w_bridge_HRDATA
                           : r_sdram_d_rdata;
    // SDRAM access windows: when a request is valid and the SDRAM is idle, the 
    // corresponding port wins access to the SDRAM. If both ports request access 
    // simultaneously, the instruction port wins (to prioritize fetches and reduce 
    // stalling of the CPU pipeline). Once a port wins, it holds the window until the 
    // transaction completes (SDRAM response valid), even if new requests arrive from 
    // either port in the meantime. The losing port(s) will see their HREADY deasserted
    // until the SDRAM is done, at which point they can contend for the next access.
    assign w_i_win = w_i_sdram_req & (r_sdram_state == ST_SDRAM_IDLE);
    assign w_d_win = w_d_sdram_req & (r_sdram_state == ST_SDRAM_IDLE) & ~w_i_sdram_req;
    // HRDATA and HREADY assignments to the CPU ports, based on the current access 
    // windows and peripheral select. If a port is in its SDRAM access window, it sees 
    // the SDRAM data and waits for the SDRAM transaction to complete (HREADY deasserted
    //  until done). If it's not in the SDRAM access window, it sees the peripheral 
    // bridge data (which should be ready immediately if the peripheral is designed well;
    // if not, the CPU will just wait).    
    // BUG-052: HREADY follows the data phase in progress, not the address on the bus. The
    // arbiters put the next master's address phase on the shared bus while the current
    // data phase waits, so a boot-ROM (i_) or peripheral (d_) address from another core
    // must not complete an SDRAM data phase that is still waiting: that core would take
    // stale read data, or the sequencer would take the next transfer's write data.
    // w_d_sdram_ready: no SDRAM data phase of the d_ port is waiting, and a d_ SDRAM
    // address phase can be accepted. The APB bridge takes an address phase whenever it
    // sees one (it has no HREADY input), so its HSEL is gated with it too.
    assign w_d_sdram_ready = (r_sdram_state == ST_SDRAM_IDLE) ? ~(w_i_sdram_req & w_d_sdram_req)
                           : r_sdram_owner_is_i ? ~w_d_sdram_req : r_sdram_done_d;
    assign w_d_HRDATA = w_d_HRDATA_mux;
    assign w_d_HREADY = r_d_periph_dphase ? w_bridge_HREADY
                       : w_d_sdram_ready & (w_periph_hsel ? w_bridge_HREADY : 1'b1);
    assign w_i_HREADY = (r_sdram_state == ST_SDRAM_IDLE) ? 1'b1
                       : r_sdram_owner_is_i ? r_sdram_done_i : ~w_i_sdram_req;
    // CPU interrupt assembly from available APB peripheral IRQ sources (only microSD now).
    assign w_cpu_irq = {7'd0, w_periph_irq};
    // LEDs: heartbeat (D1) + instruction-fetch activity (D2).
    assign O_LEDS[0] = ~r_heartbeat[24];
    assign O_LEDS[1] = ~w_cpu_i_HADDR[2];
    // SPI-NOR flash (Pmod SF3, J4/CONN A): driven by apb_spi_nor (apb_peripherals slot 3).
    // Each DQ lane is a tristate with the core's output enable. In single-lane phases
    // DQ0 = MOSI (driven), DQ1 = MISO (input) and DQ2/DQ3 = WP#/HOLD# driven high, so
    // those functions never trigger; quad phases drive or release all four.
    assign O_FLASH_CS_N  = w_flash_cs_n;  // active-low chip select
    assign O_FLASH_CLK   = w_flash_sclk;  // serial clock
    genvar g_dq;
    generate
        for (g_dq = 0; g_dq < 4; g_dq = g_dq + 1) begin : G_FLASH_DQ
            assign T_FLASH_IO[g_dq] = w_flash_io_oe[g_dq] ? w_flash_io[g_dq] : 1'bz;
        end
    endgenerate
    // CONN B power/ground balls (Tang VIN/GND, SD-card VCC/GND) are no longer driven --
    // the power carrier supplies them from its 3V3/GND rails; the balls are left unused.
    assign O_UART_GND = 1'b0;             // CP2102 module GND reference (CONN A pin 25) -> drive low

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_clk_100mhz)
        if (!w_pll_locked) r_rst_n_sr_100mhz <= 32'd0;
        else               r_rst_n_sr_100mhz <= {r_rst_n_sr_100mhz[30:0], 1'b1};
        
    always_ff @(posedge w_clk_50mhz)
        if (!w_pll_locked) r_rst_n_sr_50mhz <= 32'd0;
        else               r_rst_n_sr_50mhz <= {r_rst_n_sr_50mhz[30:0], 1'b1};

    always_ff @(posedge w_clk_25mhz)
        if (!w_pll_locked) r_rst_n_sr_25mhz <= 32'd0;
        else               r_rst_n_sr_25mhz <= {r_rst_n_sr_25mhz[30:0], 1'b1};

    // Heartbeat: bit 24 of a free-running 25 MHz count toggles every 0.67 s (O_LEDS[0]),
    // so the LED blinks while the PLL runs and stays dark (or lit) if the clock stops.
    always_ff @(posedge w_clk_25mhz)
        r_heartbeat <= r_heartbeat + 25'd1;

    // Boot ROM read data selects. mips32_1 samples HRDATA in a data-phase state that
    // drives HTRANS = IDLE (one cycle after the address phase on the i_ port; two on
    // the d_ port, which also drives HADDR = 0), so the arbiter drops HSEL and the
    // select cannot come from the live address. Each port's select is registered when
    // an address phase is accepted and held until the next one; each ROM copy holds
    // the word it read until its next selected address phase.
    always_ff @(posedge w_clk_25mhz) begin : BOOTROM_DPHASE
        if (!w_rst_n_25mhz) begin
            r_i_bootrom_dphase <= 1'b0;
            r_d_bootrom_dphase <= 1'b0;
            r_d_periph_dphase  <= 1'b0;
        end else begin
            if (w_cpu_i_HSEL && w_cpu_i_HTRANS[1] && w_i_HREADY)
                r_i_bootrom_dphase <= w_i_bootrom_sel;
            if (w_cpu_d_HSEL && w_cpu_d_HTRANS[1] && w_d_HREADY) begin
                r_d_bootrom_dphase <= w_d_bootrom_sel;
                r_d_periph_dphase  <= w_periph_hsel;
            end else if (r_d_periph_dphase && w_bridge_HREADY) begin
                r_d_periph_dphase <= 1'b0;
            end
        end
    end : BOOTROM_DPHASE


    // Shared i_/d_ to SDRAM sequencer: HSIZE-aware byte/halfword/word transfers.
    // (Carried over from the rzrd top; the 24-bit halfword command address indexes the
    //  full 16M-halfword / 256 Mbit space.) FEAT-043: on SDRAM #1 a word write is one burst
    //  of two halfwords, and every read is served from a one-line buffer (r_lb_*): a hit
    //  completes with no wait state, and a miss reads the 16-byte line as one chained read
    //  of eight halfwords from the requested word, which is returned as soon as it arrives
    //  while the rest of the line streams in. Writes to the buffered line are merged into it.
    //  SDRAM #2 still takes two halfword commands per word.
    always_ff @(posedge w_clk_25mhz) begin : SDRAM_ARB
        if (!w_rst_n_25mhz) begin                   // On reset, go to the idle state and clear all command signals and tracking flags.
            r_sdram_state      <= ST_SDRAM_IDLE;    // Reset to the idle state, where we wait for a request from either port.
            r_sdram_cmd_valid  <= 1'b0;             // Default to no command being valid.
            r_sdram_cmd_write  <= 1'b0;             // Default to read (vs. write) commands.
            r_sdram_cmd_addr   <= 25'd0;            // Command address defaults to 0 (halfword indexed for 16-bit data bus).
            r_sdram_sel2       <= 1'b0;             // Default to SDRAM #1 as the target.
            r_sdram_cmd_wdata  <= 16'd0;            // Command write data defaults to 0.
            r_sdram_cmd_wstrb  <= 2'b11;            // Default to all byte lanes valid for writes (ignored for reads).
            r_sdram_owner_is_i <= 1'b0;             // Default to the i_ port as the owner (arbitrary, since there's no transaction yet).
            r_sdram_xact_write <= 1'b0;             // Default to read (vs. write)
            r_sdram_xact_hsize <= 3'b010;           // Default to word (4-byte) accesses
            r_sdram_xact_addr  <= 32'd0;            // Address defaults to 0.
            r_sdram_xact_wdata <= 32'd0;            // Write data defaults to 0.
            r_sdram_cmd0_addr  <= 25'd0;            // Default the 1st command address to 0.
            r_sdram_cmd1_addr  <= 25'd0;            // Default the 2nd command address to 0.
            r_sdram_cmd0_wdata <= 16'd0;            // Default the 1st command write data to 0.
            r_sdram_cmd1_wdata <= 16'd0;            // Default the 2nd command write data to 0.
            r_sdram_cmd0_wstrb <= 2'b11;            // Default the 1st command write strobe to all byte lanes valid.
            r_sdram_cmd1_wstrb <= 2'b11;            // Default the 2nd command write strobe to all byte lanes valid.
            r_sdram_cmd0_upper <= 1'b0;             // Default the 1st command upper flag to 0.
            r_sdram_cmd1_upper <= 1'b1;             // Default the 2nd command upper flag to 1 (for the default word access).
            r_sdram_need_cmd1  <= 1'b1;             // Default to needing a 2nd command (for the default word access).
            r_sdram_burst2     <= 1'b0;             // No burst until a word access to SDRAM #1.
            r_sdram_cmd_len    <= 3'd0;             // One beat.
            r_lb_tag_valid     <= 1'b0;             // Line buffer empty.
            r_lb_valid         <= 4'd0;
            r_lb_filling       <= 1'b0;
            r_sdram_fill       <= 1'b0;
            r_sdram_read_accum <= 32'd0;            // Clear the read data accumulator.
            r_sdram_read_mask  <= 32'hFFFF_FFFF;    // Default the read mask to all bits valid (for the default word access).
            r_sdram_i_rdata    <= 32'd0;            // Clear the i_ port read data register.
            r_sdram_d_rdata    <= 32'd0;            // Clear the d_ port read data register.
            r_sdram_done_i     <= 1'b0;             // Clear the i_ port done signal.
            r_sdram_done_d     <= 1'b0;             // Clear the d_ port done signal.
        end else begin                              // 
            r_sdram_cmd_valid <= 1'b0;              //
            r_sdram_done_i    <= 1'b0;              // No instruction transaction done 
            r_sdram_done_d    <= 1'b0;              // No data transaction done

            unique case (r_sdram_state)
                ST_SDRAM_IDLE: begin
                    if (w_i_win || w_d_win) begin
                        logic [31:0] v_addr;
                        logic [31:0] v_wdata;
                        logic [2:0]  v_hsize;
                        logic        v_sel2;
                        logic [24:0] v_half;
                        logic [24:0] v_word_base_half;
                        logic [1:0]  v_byte_lane;
                        logic [7:0]  v_byte_data;

                        r_sdram_owner_is_i <= w_i_win;
                        r_sdram_xact_write <= w_i_win ? w_cpu_i_HWRITE : w_cpu_d_HWRITE;
                        r_sdram_xact_hsize <= w_i_win ? w_cpu_i_HSIZE  : w_cpu_d_HSIZE;
                        r_sdram_xact_addr  <= w_i_win ? w_cpu_i_HADDR  : w_cpu_d_HADDR;
                        r_sdram_xact_wdata <= w_i_win ? w_cpu_i_HWDATA : w_cpu_d_HWDATA;

                        r_sdram_read_accum <= 32'd0;
                        r_sdram_read_mask  <= 32'hFFFF_FFFF;

                        v_addr           = w_i_win ? w_cpu_i_HADDR  : w_cpu_d_HADDR;
                        v_wdata          = w_i_win ? w_cpu_i_HWDATA : w_cpu_d_HWDATA;
                        v_hsize          = w_i_win ? w_cpu_i_HSIZE  : w_cpu_d_HSIZE;
                        // SDRAM #2 (0x0200_0000-0x05FF_FFFF): byte offset {A[26], A[24:0]}, 64 MB.
                        // SDRAM #1: A[24:0], 32 MB (the halfword address's top bit stays 0).
                        v_sel2           = (v_addr[31:27] == 5'd0) & (v_addr[26] ^ v_addr[25]);
                        v_half           = {v_sel2 & v_addr[26], v_addr[24:1]};
                        v_word_base_half = {v_sel2 & v_addr[26], v_addr[24:2], 1'b0};
                        v_byte_lane      = v_addr[1:0];
                        v_byte_data      = v_wdata[(8*v_byte_lane) +: 8];
                        r_sdram_sel2     <= v_sel2;

                        // Defaults for 32-bit word transfer: one burst of two halfwords on
                        // SDRAM #1 (FEAT-043), two halfword commands on SDRAM #2.
                        r_sdram_cmd0_addr  <= v_word_base_half;
                        r_sdram_cmd0_wdata <= v_wdata[15:0];
                        r_sdram_cmd0_wstrb <= 2'b11;
                        r_sdram_cmd0_upper <= 1'b0;
                        r_sdram_cmd1_addr  <= v_word_base_half + 25'd1;
                        r_sdram_cmd1_wdata <= v_wdata[31:16];
                        r_sdram_cmd1_wstrb <= 2'b11;
                        r_sdram_cmd1_upper <= 1'b1;
                        r_sdram_need_cmd1  <= v_sel2;
                        r_sdram_burst2     <= ~v_sel2;

                        unique case (v_hsize)
                            3'b000: begin
                                // Byte access -> one SDRAM halfword command w/ lane strobes.
                                r_sdram_cmd0_addr  <= v_half;
                                r_sdram_cmd0_wstrb <= v_addr[0] ? 2'b10 : 2'b01;
                                r_sdram_cmd0_wdata <= v_addr[0] ? {v_byte_data, 8'h00}
                                                               : {8'h00, v_byte_data};
                                r_sdram_cmd0_upper <= v_addr[1];
                                r_sdram_need_cmd1  <= 1'b0;
                                r_sdram_burst2     <= 1'b0;
                                r_sdram_read_mask  <= (32'h0000_00FF << (8*v_byte_lane));
                            end
                            3'b001: begin
                                // Halfword access -> one SDRAM halfword command.
                                r_sdram_cmd0_addr  <= v_half;
                                r_sdram_cmd0_wdata <= v_addr[1] ? v_wdata[31:16] : v_wdata[15:0];
                                r_sdram_cmd0_wstrb <= 2'b11;
                                r_sdram_cmd0_upper <= v_addr[1];
                                r_sdram_need_cmd1  <= 1'b0;
                                r_sdram_burst2     <= 1'b0;
                                r_sdram_read_mask  <= v_addr[1] ? 32'hFFFF_0000 : 32'h0000_FFFF;
                            end
                            default: begin
                                // Word access -> one burst of two (SDRAM #1) or two halfword commands (SDRAM #2).
                                r_sdram_read_mask  <= 32'hFFFF_FFFF;
                            end
                        endcase

                        r_sdram_fill  <= 1'b0;
                        r_sdram_state <= ST_SDRAM_ISSUE_LO;
                        // FEAT-043: SDRAM #1 reads go through the line buffer
                        if (!(w_i_win ? w_cpu_i_HWRITE : w_cpu_d_HWRITE) && !v_sel2) begin
                            logic [31:0] v_mask;
                            logic        v_line;
                            unique case (v_hsize)
                                3'b000:  v_mask = 32'h0000_00FF << (8*v_byte_lane);
                                3'b001:  v_mask = v_addr[1] ? 32'hFFFF_0000 : 32'h0000_FFFF;
                                default: v_mask = 32'hFFFF_FFFF;
                            endcase
                            v_line = r_lb_tag_valid && (r_lb_tag == v_addr[24:4]);
                            if (v_line && r_lb_valid[v_addr[3:2]]) begin
                                // Hit: the data phase completes next cycle with no wait state
                                if (w_i_win) begin r_sdram_i_rdata <= r_lb_data[v_addr[3:2]] & v_mask; r_sdram_done_i <= 1'b1; end
                                else         begin r_sdram_d_rdata <= r_lb_data[v_addr[3:2]] & v_mask; r_sdram_done_d <= 1'b1; end
                                r_sdram_state <= ST_SDRAM_IDLE;
                            end else if (v_line && r_lb_filling) begin
                                r_lb_want     <= v_addr[3:2];   // on its way in the line read
                                r_sdram_state <= ST_SDRAM_LB_WAIT;
                            end else begin
                                r_sdram_fill  <= 1'b1;          // read the line (ISSUE_LO)
                            end
                        end
                    end
                end
                ST_SDRAM_LB_WAIT: begin
                    // The wanted word is in the buffer, or its upper half arrives this cycle
                    logic [31:0] v_word;
                    logic        v_have;
                    v_word = r_lb_data[r_lb_want];
                    v_have = r_lb_valid[r_lb_want];
                    if (r_lb_filling && w_sdram1_rd_valid && w_sdram1_rd_beat[0] &&
                        (2'(r_lb_start + w_sdram1_rd_beat[2:1]) == r_lb_want)) begin
                        v_word[31:16] = w_sdram1_rd_data;
                        v_have        = 1'b1;
                    end
                    if (v_have) begin
                        if (r_sdram_owner_is_i) begin r_sdram_i_rdata <= v_word & r_sdram_read_mask; r_sdram_done_i <= 1'b1; end
                        else                    begin r_sdram_d_rdata <= v_word & r_sdram_read_mask; r_sdram_done_d <= 1'b1; end
                        r_sdram_state <= ST_SDRAM_IDLE;
                    end
                end
                ST_SDRAM_ISSUE_LO: begin
                    logic [31:0] v_wdata;
                    v_wdata = r_sdram_owner_is_i ? w_cpu_i_HWDATA : w_cpu_d_HWDATA;
                    if (w_sdram_cmd_ready) begin
                        r_sdram_cmd_valid <= 1'b1;
                        r_sdram_cmd_write <= r_sdram_xact_write;
                        r_sdram_cmd_addr  <= r_sdram_cmd0_addr;
                        if (r_sdram_xact_write) begin
                            r_sdram_xact_wdata <= v_wdata;
                            case (r_sdram_xact_hsize)
                                3'b000: begin
                                    logic [7:0] v_byte_data;
                                    v_byte_data = v_wdata[(8*r_sdram_xact_addr[1:0]) +: 8];
                                    r_sdram_cmd_wdata <= r_sdram_xact_addr[0]
                                                       ? {v_byte_data, 8'h00}
                                                       : {8'h00, v_byte_data};
                                end
                                3'b001: r_sdram_cmd_wdata <= r_sdram_xact_addr[1]
                                                            ? v_wdata[31:16] : v_wdata[15:0];
                                default: r_sdram_cmd_wdata <= v_wdata[15:0];
                            endcase
                        end else begin
                            r_sdram_cmd_wdata <= r_sdram_cmd0_wdata;
                        end
                        r_sdram_cmd_wstrb <= r_sdram_cmd0_wstrb;
                        r_sdram_cmd_len   <= {2'b00, r_sdram_burst2};
                        r_sdram_state     <= ST_SDRAM_WAIT_LO;
                        if (r_sdram_fill) begin
                            // Line read: eight halfwords from the requested word, wrapping in the line
                            r_sdram_cmd_addr <= {r_sdram_sel2 & r_sdram_xact_addr[26], r_sdram_xact_addr[24:2], 1'b0};
                            r_sdram_cmd_len  <= 3'd7;
                            r_lb_tag         <= r_sdram_xact_addr[24:4];
                            r_lb_tag_valid   <= 1'b1;
                            r_lb_valid       <= 4'd0;
                            r_lb_start       <= r_sdram_xact_addr[3:2];
                            r_lb_filling     <= 1'b1;
                            r_lb_want        <= r_sdram_xact_addr[3:2];
                            r_sdram_state    <= ST_SDRAM_LB_WAIT;
                        end
                        // A write to the buffered line updates it (any line read has finished:
                        // the controller was busy until then)
                        if (r_sdram_xact_write && !r_sdram_sel2 && r_lb_tag_valid &&
                            r_lb_tag == r_sdram_xact_addr[24:4]) begin
                            logic [3:0]  v_lanes;
                            logic [31:0] v_w;
                            unique case (r_sdram_xact_hsize)
                                3'b000:  v_lanes = 4'b0001 << r_sdram_xact_addr[1:0];
                                3'b001:  v_lanes = r_sdram_xact_addr[1] ? 4'b1100 : 4'b0011;
                                default: v_lanes = 4'b1111;
                            endcase
                            v_w = r_lb_data[r_sdram_xact_addr[3:2]];
                            for (int b = 0; b < 4; b++) if (v_lanes[b]) v_w[8*b +: 8] = v_wdata[8*b +: 8];
                            r_lb_data[r_sdram_xact_addr[3:2]] <= v_w;
                        end
                    end
                end
                ST_SDRAM_WAIT_LO: begin
                    // A burst's second beat (the word's upper half) arrives before the response
                    if (r_sdram_burst2 && w_sdram1_rd_valid && w_sdram1_rd_beat)
                        r_sdram_read_accum[31:16] <= w_sdram1_rd_data;
                    if (w_sdram_rsp_valid) begin
                        if (!r_sdram_xact_write) begin
                            if (r_sdram_cmd0_upper) r_sdram_read_accum[31:16] <= w_sdram_rsp_rdata;
                            else                    r_sdram_read_accum[15:0]  <= w_sdram_rsp_rdata;
                        end

                        if (r_sdram_need_cmd1) begin
                            r_sdram_state <= ST_SDRAM_ISSUE_HI;
                        end
                        else begin
                            logic [31:0] v_read_data;
                            v_read_data = 32'd0;
                            if (!r_sdram_xact_write) begin
                                if (r_sdram_cmd0_upper) v_read_data[31:16] = w_sdram_rsp_rdata;
                                else                    v_read_data[15:0]  = w_sdram_rsp_rdata;
                                if (r_sdram_burst2)     v_read_data[31:16] = r_sdram_read_accum[31:16];
                                if (r_sdram_owner_is_i) r_sdram_i_rdata <= (v_read_data & r_sdram_read_mask);
                                else                    r_sdram_d_rdata <= (v_read_data & r_sdram_read_mask);
                            end
                            if (r_sdram_owner_is_i) r_sdram_done_i <= 1'b1;
                            else                    r_sdram_done_d <= 1'b1;
                            r_sdram_state <= ST_SDRAM_IDLE;
                        end
                    end
                end
                ST_SDRAM_ISSUE_HI: begin
                    logic [31:0] v_wdata;
                    v_wdata = r_sdram_owner_is_i ? w_cpu_i_HWDATA : w_cpu_d_HWDATA;
                    if (w_sdram_cmd_ready) begin
                        r_sdram_cmd_valid <= 1'b1;
                        r_sdram_cmd_write <= r_sdram_xact_write;
                        r_sdram_cmd_addr  <= r_sdram_cmd1_addr;
                        r_sdram_cmd_wdata <= r_sdram_xact_write ? v_wdata[31:16]
                                                                 : r_sdram_cmd1_wdata;
                        r_sdram_cmd_wstrb <= r_sdram_cmd1_wstrb;
                        r_sdram_state     <= ST_SDRAM_WAIT_HI;
                    end
                end
                ST_SDRAM_WAIT_HI: begin
                    if (w_sdram_rsp_valid) begin
                        if (!r_sdram_xact_write) begin
                            logic [31:0] v_read_data;
                            v_read_data = r_sdram_read_accum;
                            if (r_sdram_cmd1_upper) v_read_data[31:16] = w_sdram_rsp_rdata;
                            else                    v_read_data[15:0]  = w_sdram_rsp_rdata;
                            if (r_sdram_owner_is_i) r_sdram_i_rdata <= (v_read_data & r_sdram_read_mask);
                            else                    r_sdram_d_rdata <= (v_read_data & r_sdram_read_mask);
                        end
                        if (r_sdram_owner_is_i) r_sdram_done_i <= 1'b1;
                        else                    r_sdram_done_d <= 1'b1;
                        r_sdram_state <= ST_SDRAM_IDLE;
                    end
                end
                default: r_sdram_state <= ST_SDRAM_IDLE;
            endcase

            // Line-read beats, whatever state the sequencer is in: beat k is half k[0] of
            // word r_lb_start + k[2:1] (the read starts at the requested word and wraps)
            if (r_lb_filling && w_sdram1_rd_valid) begin
                logic [1:0] v_j;
                v_j = 2'(r_lb_start + w_sdram1_rd_beat[2:1]);
                if (w_sdram1_rd_beat[0]) begin
                    r_lb_data[v_j][31:16] <= w_sdram1_rd_data;
                    r_lb_valid[v_j]       <= 1'b1;
                end else
                    r_lb_data[v_j][15:0]  <= w_sdram1_rd_data;
            end
            if (r_lb_filling && w_sdram1_rsp_valid) r_lb_filling <= 1'b0;
        end
    end : SDRAM_ARB

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    sys_pll u_sys_pll                          //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Inputs                       // Size & Descriptions
        //-------------------------------------//----------------------------------------
	    .areset          ( ~I_RST_N         ), // [ 1] PLL reset (active-high): KEY0 pressed (I_RST_N low)
	    .inclk0          ( I_CLK            ), // [ 1] PLL input clock (50 MHz from the board oscillator)
        //-------------------------------------//----------------------------------------
        // Global Outputs                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
	    .c0              ( w_clk_100mhz     ), // [ 1] PLL output clock 0
	    .c1              ( w_clk_50mhz      ), // [ 1] PLL output clock 1
	    .c2              ( w_clk_25mhz      ), // [ 1] PLL output clock 2
	    .locked          ( w_pll_locked     ));// [ 1] PLL locked indicator

    // JTAG debug (HW-017): virtual JTAG node 0 on the USB-Blaster cable, served by
    // mips32_1x4_debug (host tool: iadtm_ip/units/cpu/mips32_1x4/host/mips32_1x4_dbg.py)
    generate
        if (DEBUG_ENABLE) begin : JTAG_DEBUG
            wire [0:0] w_dbg_ir;                   // Virtual IR (1 bit, unused)

            sld_virtual_jtag
            #(  .sld_auto_instance_index ( "NO" ),
                .sld_instance_index      ( 0    ),
                .sld_ir_width            ( 1    ))
            u_dbg_vjtag
            (   .tck                ( w_dbg_tck  ),
                .tdi                ( w_dbg_tdi  ),
                .tdo                ( w_dbg_tdo  ),
                .ir_in              ( w_dbg_ir   ),
                .ir_out             ( w_dbg_ir   ),
                .virtual_state_cdr  ( w_dbg_cdr  ),
                .virtual_state_sdr  ( w_dbg_sdr  ),
                .virtual_state_e1dr (            ),
                .virtual_state_pdr  (            ),
                .virtual_state_e2dr (            ),
                .virtual_state_udr  ( w_dbg_udr  ),
                .virtual_state_cir  (            ),
                .virtual_state_uir  (            ));
        end
        else begin : NO_JTAG_DEBUG
            assign w_dbg_tck = 1'b0;
            assign w_dbg_tdi = 1'b0;
            assign w_dbg_cdr = 1'b0;
            assign w_dbg_sdr = 1'b0;
            assign w_dbg_udr = 1'b0;
        end
    endgenerate

    mips32_1x4                                 //----------------------------------------
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .ADDR_BITS       ( 32               ), // Address width of AHB interfaces
        .DATA_BITS       ( 32               ), // Data width of AHB interfaces
        .NUM_CORES       ( 4                ), // Number of CPU cores (quad-core)
        .DCACHE_ENABLE   ( DCACHE_ENABLE    ), // Per-core D-caches on (1) or built as wires (0)
        .CORE_RUN_RESET  ( 4'b0001          ), // Cores 1-3 held in reset until core 0 releases them
        .DEBUG_ENABLE    ( DEBUG_ENABLE     )) // JTAG debug block (HW-017)
    u_cpu                                      //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .clk             ( w_clk_25mhz      ), // [ 1] Unified CPU clock (25 MHz)
        .rst_n            ( w_rst_n_25mhz    ), // [ 1] Active-low reset (for all 4 cores)
        //-------------------------------------//----------------------------------------
        // AHB instruction bus (i_* port)      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_HSEL          ( w_cpu_i_HSEL     ), // [ 1] HSEL for I-bus arbiter output
        .i_HWRITE        ( w_cpu_i_HWRITE   ), // [ 1] HWRITE from I-bus arbiter
        .i_HTRANS        ( w_cpu_i_HTRANS   ), // [ 2] HTRANS from I-bus arbiter
        .i_HSIZE         ( w_cpu_i_HSIZE    ), // [ 3] HSIZE from I-bus arbiter
        .i_HPROT         ( w_cpu_i_HPROT    ), // [ 4] HPROT from I-bus arbiter
        .i_HADDR         ( w_cpu_i_HADDR    ), // [32] HADDR from I-bus arbiter
        .i_HWDATA        ( w_cpu_i_HWDATA   ), // [32] HWDATA from I-bus arbiter
        .i_HRDATA        ( w_i_HRDATA_mux   ), // [32] HRDATA to I-bus arbiter
        .i_HREADY        ( w_i_HREADY       ), // [ 1] HREADY to I-bus arbiter
        //-------------------------------------//----------------------------------------
        // AHB data bus (d_* port)             // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .d_HSEL          ( w_cpu_d_HSEL     ), // [ 1] HSEL for D-bus arbiter output
        .d_HWRITE        ( w_cpu_d_HWRITE   ), // [ 1] HWRITE from D-bus arbiter
        .d_HTRANS        ( w_cpu_d_HTRANS   ), // [ 2] HTRANS from D-bus arbiter
        .d_HSIZE         ( w_cpu_d_HSIZE    ), // [ 3] HSIZE from D-bus arbiter
        .d_HPROT         ( w_cpu_d_HPROT    ), // [ 4] HPROT from D-bus arbiter
        .d_HADDR         ( w_cpu_d_HADDR    ), // [32] HADDR from D-bus arbiter
        .d_HWDATA        ( w_cpu_d_HWDATA   ), // [32] HWDATA from D-bus arbiter
        .d_HRDATA        ( w_d_HRDATA       ), // [32] HRDATA to D-bus arbiter
        .d_HREADY        ( w_d_HREADY       ), // [ 1] HREADY to D-bus arbiter
        //-------------------------------------//----------------------------------------
        // Interrupts                          // Size & Descriptions
        // ------------------------------------//----------------------------------------
        .hw_irq          ( w_cpu_irq[5:0]   ), // [ 6] Routed per core by IRQ_MASK
        .nmi             ( 4'b0             ), // [ 4] No NMI source (FEAT-051)
        .soft_reset      ( 4'b0             ), // [ 4] No soft-reset source
        .dint            ( 4'b0             ), // [ 4] No EJTAG probe (EJTAG = 0)
        //-------------------------------------//----------------------------------------
        // JTAG debug (virtual JTAG node 0)    // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .dbg_tck         ( w_dbg_tck        ), // [ 1] TCK
        .dbg_tdi         ( w_dbg_tdi        ), // [ 1] TDI
        .dbg_tdo         ( w_dbg_tdo        ), // [ 1] TDO
        .dbg_cdr         ( w_dbg_cdr        ), // [ 1] Capture-DR
        .dbg_sdr         ( w_dbg_sdr        ), // [ 1] Shift-DR
        .dbg_udr         ( w_dbg_udr        ), // [ 1] Update-DR
        //-------------------------------------//----------------------------------------
        // EJTAG TAP chain (FEAT-086)          // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .ej_tck          ( 1'b0             ), // [ 1] No EJTAG probe (EJTAG = 0)
        .ej_tms          ( 1'b0             ), // [ 1]
        .ej_tdi          ( 1'b0             ), // [ 1]
        .ej_trst_n       ( 1'b0             ), // [ 1] Holds the TAPs in reset
        .ej_tdo          (                  ), // [ 1]
        .ej_tdo_oe       (                  ), // [ 1]
        .ej_prrst        (                  ), // [ 1]
        .ej_perrst       (                  ));// [ 1]

    mips32_1x4_boot_rom_ahb                   //----------------------------------------
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .DEPTH_WORDS     ( 4096             ), // 16 KB = 4 K x 32-bit words (16 M9K blocks)
        .HEX_FILE        ( BOOT_ROM_HEX     )) // Stage-0 image
    u_boot_rom                                 //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .clk             ( w_clk_25mhz      ), // [ 1] Clock
        .rst_n            ( w_rst_n_25mhz    ), // [ 1] Active-low reset
        //-------------------------------------//----------------------------------------
        // AHB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .HSEL            ( w_i_bootrom_sel  ), // [ 1] Boot ROM select
        .HWRITE          ( w_cpu_i_HWRITE   ), // [ 1] Write enable (ignored by ROM)
        .HTRANS          ( w_cpu_i_HTRANS   ), // [ 2] Transfer type
        .HSIZE           ( w_cpu_i_HSIZE    ), // [ 3] Transfer size
        .HADDR           ( w_cpu_i_HADDR    ), // [32] Address from CPU i_ port
        .HWDATA          ( w_cpu_i_HWDATA   ), // [32] Write data (ignored by ROM)
        .HRDATA          ( w_cpu_i_HRDATA   ), // [32] Read data to CPU i_ port
        .HREADY          (                  ));// [ 1] Always-ready output (unused)

    // Second copy of the boot ROM on the data port, for stage-0's .rodata and .data
    // image. A copy keeps boot_rom_ahb single-ported (its other users are unchanged)
    // at the cost of 16 more M9K blocks; both copies load the same BOOT_ROM_HEX.
    mips32_1x4_boot_rom_ahb                    //----------------------------------------
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .DEPTH_WORDS     ( 4096             ), // 16 KB = 4 K x 32-bit words (16 M9K blocks)
        .HEX_FILE        ( BOOT_ROM_HEX     )) // Stage-0 image
    u_boot_rom_data                            //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .clk             ( w_clk_25mhz      ), // [ 1] Clock
        .rst_n            ( w_rst_n_25mhz    ), // [ 1] Active-low reset
        //-------------------------------------//----------------------------------------
        // AHB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .HSEL            ( w_d_bootrom_sel  ), // [ 1] Boot ROM select (d_ port)
        .HWRITE          ( w_cpu_d_HWRITE   ), // [ 1] Write enable (ignored by ROM)
        .HTRANS          ( w_cpu_d_HTRANS   ), // [ 2] Transfer type
        .HSIZE           ( w_cpu_d_HSIZE    ), // [ 3] Transfer size
        .HADDR           ( w_cpu_d_HADDR    ), // [32] Address from CPU d_ port
        .HWDATA          ( w_cpu_d_HWDATA   ), // [32] Write data (ignored by ROM)
        .HRDATA          ( w_d_bootrom_HRDATA), // [32] Read data to the d_ port HRDATA mux
        .HREADY          (                  ));// [ 1] Always-ready output (unused)

    ahb_to_apb_bridge                          //----------------------------------------
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .ADDR_BITS       ( 32               ), // Address width of the AHB master interface (CPU d_ port)
        .DATA_BITS       ( 32               )) // Data width of the AHB master interface (CPU d_ port) and APB slave interface (to APB bridge)
    u_d_bridge                                 //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .clk             ( w_clk_25mhz      ), // [ 1] Bridge clock (CPU clock domain)
        .rst_n            ( w_rst_n_25mhz    ), // [ 1] Active-high reset
        //-------------------------------------//----------------------------------------
        // AHB master interface (CPU d_ port)  // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .HSEL            ( w_periph_hsel & w_d_sdram_ready ), // [ 1] HSEL for accesses to the peripheral bridge, only once an SDRAM data phase is done (BUG-052)
        .HWRITE          ( w_cpu_d_HWRITE   ), // [ 1] HWRITE from CPU d_ port
        .HTRANS          ( w_cpu_d_HTRANS   ), // [ 2] HTRANS from CPU d_ port
        .HSIZE           ( w_cpu_d_HSIZE    ), // [ 3] HSIZE from CPU d_ port
        .HADDR           ( w_cpu_d_HADDR    ), // [32] HADDR from CPU d_ port
        .HWDATA          ( w_cpu_d_HWDATA   ), // [32] HWDATA from CPU d_ port
        .HRDATA          ( w_bridge_HRDATA  ), // [32] HRDATA to CPU d_ port (from APB bridge)
        .HREADY          ( w_bridge_HREADY  ), // [ 1] HREADY to CPU d_ port (from APB bridge, after muxing with SDRAM done signal)
        .PSEL            ( w_apb_psel       ), // [ 1] APB peripheral select (to APB bridge)
        .PENABLE         ( w_apb_penable    ), // [ 1] APB enable (high during the access, after the address and write signal are set; to APB bridge)
        .PWRITE          ( w_apb_pwrite     ), // [ 1] APB write signal (1 for write, 0 for read; to APB bridge)
        .PADDR           ( w_apb_paddr      ), // [ 8] APB address (256 bytes of peripheral address space; upper bits are ignored; to APB bridge)
        .PWDATA          ( w_apb_pwdata     ), // [32] APB write data (to APB bridge)
        .PRDATA          ( w_apb_prdata     ), // [32] APB read data (from APB bridge)
        .PREADY          ( w_apb_pready     ), // [ 1] APB ready signal (from APB bridge)
        .PSLVERR         ( w_apb_pslverr    ));// [ 1] APB slave error signal (from APB bridge)

    // APB peripheral cluster for this board: 12-bit VGA (slot 0), UART (slot 2, CP2102
    // USB-TTL), apb_spi_nor (slot 3, SF3 NOR), apb_sdram (slot 6, SDRAM #2), apb_sdcard
    // (slot 7, microSD). Slots 1/4/5 are reserved (return PSLVERR).
    apb_peripherals u_apb_peripherals          //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Description(s)
        //-------------------------------------//----------------------------------------
        .i_clk           ( w_clk_25mhz      ), // [ 1] APB clock (25 MHz)
        .i_rst_n          ( w_rst_n_25mhz    ), // [ 1] Active-high reset
        .i_clk_sdram     ( w_clk_50mhz      ), // [ 1] SDRAM #2 controller clock (50 MHz, sys_pll c1)
        //-------------------------------------//---------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_apb_psel      ( w_apb_psel       ), // [ 1] APB peripheral select
        .i_apb_penable   ( w_apb_penable    ), // [ 1] APB enable (high during the access, after the address and write signal are set)
        .i_apb_pwrite    ( w_apb_pwrite     ), // [ 1] APB write signal (1 for write, 0 for read)
        .i_apb_paddr     ( w_apb_paddr      ), // [ 8] APB address (256 bytes of peripheral address space; upper bits are ignored)
        .i_apb_pwdata    ( w_apb_pwdata     ), // [32] APB write data
        .o_apb_prdata    ( w_apb_prdata     ), // [32] APB read data
        .o_apb_pready    ( w_apb_pready     ), // [ 1] APB ready signal
        .o_apb_pslverr   ( w_apb_pslverr    ), // [ 1] APB slave error signal
        //-------------------------------------//---------------------------------------
        // UART                                // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_uart_rxd      ( I_UART_RXD       ), // [ 1] FPGA RX
        .o_uart_txd      ( O_UART_TXD       ), // [ 1] FPGA TX
        //-------------------------------------//---------------------------------------
        // SPI-NOR flash (slot 3, Pmod SF3)    // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_flash_cs_n    ( w_flash_cs_n     ), // [ 1] chip select (active-low)
        .o_flash_sclk    ( w_flash_sclk     ), // [ 1] serial clock
        .o_flash_io      ( w_flash_io       ), // [ 4] DQ0..DQ3 out
        .o_flash_io_oe   ( w_flash_io_oe    ), // [ 4] DQ0..DQ3 output enables
        .i_flash_io      ( T_FLASH_IO       ), // [ 4] DQ0..DQ3 in
        //-------------------------------------//---------------------------------------
        // 12-bit VGA                          // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_vga_hsync     ( O_VGA_HSYNC      ), // [ 1] Horizontal sync
        .o_vga_vsync     ( O_VGA_VSYNC      ), // [ 1] Vertical sync
        .o_vga_r         ( O_VGA_R          ), // [ 4] Red   (MSB..LSB into the ladder)
        .o_vga_g         ( O_VGA_G          ), // [ 4] Green (MSB..LSB into the ladder)
        .o_vga_b         ( O_VGA_B          ), // [ 4] Blue  (MSB..LSB into the ladder)
        //-------------------------------------//---------------------------------------
        // microSD "disk" (slot 7, 4-bit SD)   // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_sd_card_clk   ( O_SD_CARD_CLK    ), // [ 1] SD clock
        .t_sd_card_cmd   ( T_SD_CARD_CMD    ), // [ 1] SD command (bidir)
        .t_sd_card_dat   ( T_SD_CARD_DAT    ), // [ 4] SD data DAT[3:0] (bidir)
        .i_sd_card_cd    ( 1'b0             ), // [ 1] no CD on iCESugar SDCARD -> tie present (>>VERIFY<< polarity)
        //-------------------------------------//---------------------------------------
        // SDRAM #2 (slot 6, J5 Tang PMOD)     // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_sd2_clk       ( O_SD2_CLK        ), // [ 1] clock
        .o_sd2_cs_n      ( O_SD2_CS_N       ), // [ 1] chip select
        .o_sd2_ras_n     ( O_SD2_RAS_N      ), // [ 1] RAS#
        .o_sd2_cas_n     ( O_SD2_CAS_N      ), // [ 1] CAS#
        .o_sd2_we_n      ( O_SD2_WE_N       ), // [ 1] WE#
        .o_sd2_ldqm      ( O_SD2_LDQM       ), // [ 1] LDQM
        .o_sd2_udqm      ( O_SD2_UDQM       ), // [ 1] UDQM
        .o_sd2_bs        ( O_SD2_BS         ), // [ 2] BA[1:0]
        .o_sd2_a         ( O_SD2_A          ), // [13] A[12:0]
        .io_sd2_dq       ( T_SD2_DQ         ), // [16] DQ[15:0]
        //-------------------------------------//---------------------------------------
        // SDRAM #2 memory port (CPU main mem) // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_sd2_mem_valid ( r_sdram_cmd_valid & r_sdram_sel2 ), // [ 1] halfword command strobe (SDRAM_ARB)
        .o_sd2_mem_ready ( w_sdram2_cmd_ready ), // [ 1] port idle
        .i_sd2_mem_write ( r_sdram_cmd_write ), // [ 1] write (1) / read (0)
        .i_sd2_mem_addr  ( r_sdram_cmd_addr ), // [25] halfword address
        .i_sd2_mem_wdata ( r_sdram_cmd_wdata), // [16] write data
        .i_sd2_mem_wstrb ( r_sdram_cmd_wstrb), // [ 2] byte enables
        .o_sd2_mem_done  ( w_sdram2_rsp_valid), // [ 1] command complete (pulse)
        .o_sd2_mem_rdata ( w_sdram2_rsp_rdata), // [16] read data
        //-------------------------------------//---------------------------------------
        // Interrupts                          // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_irq           ( w_periph_irq     ));// [ 1] microSD (apb_sdcard) IRQ

    // 256 Mbit SDR SDRAM controller. >>VERIFY<< this is the 256Mb re-param of the
    // controller engine (ROW_BITS=13, COL_BITS=9, T_REFI_NS=7800); same cmd/rsp
    // interface as sdram_hy57v641620_controller. sd_a is 13-bit here.
    sdram_256m16_controller                    //----------------------------------------
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .CLK_HZ          ( 25_000_000       ), // Controller clock frequency in Hz
        .BURST_LEN       ( 2                ), // FEAT-043: a CPU word is one burst of two halfwords
        .READ_BURSTS     ( 4                )) // FEAT-043: a line read chains four of them (eight halfwords)
    u_sdram_controller                         //---------------------------------------
    (   //-------------------------------------//---------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_clk           ( w_clk_25mhz      ), // [ 1] Controller clock (25 MHz)
        .i_rst_n          ( w_rst_n_25mhz    ), // [ 1] Active-high reset
        //-------------------------------------//---------------------------------------
        // Command interface                   // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_cmd_valid     ( r_sdram_cmd_valid & ~r_sdram_sel2), // [ 1] Command valid strobe (1 cycle), SDRAM #1 transactions only
        .i_cmd_write     ( r_sdram_cmd_write), // [ 1] Command type: 1=write, 0=read
        .i_cmd_addr      ( r_sdram_cmd_addr[23:0]), // [24] Halfword-aligned SDRAM address (A0=0 for word, A0=1 for upper half)
        .i_cmd_wdata     ( (w_sdram1_wr_beat == 3'd1) ? r_sdram_xact_wdata[31:16] : r_sdram_cmd_wdata), // [16] Write data: beat 0, then the word's upper half for beat 1
        .i_cmd_wstrb     ( r_sdram_cmd_wstrb), // [ 2] Write strobe (for write commands; bit 0 = lower half, bit 1 = upper half)
        .i_cmd_len       ( r_sdram_cmd_len  ), // [ 3] Beats with data - 1: 7 for a line read, 1 for a word write, 0 for a byte or halfword
        .o_cmd_ready     ( w_sdram1_cmd_ready), // [ 1] Command ready / accept (1 cycle)
        .o_rsp_valid     ( w_sdram1_rsp_valid), // [ 1] Response valid strobe (1 cycle)
        .o_rsp_rdata     ( w_sdram1_rsp_rdata), // [16] Read data (for read commands)
        .o_wr_beat       ( w_sdram1_wr_beat ), // [ 3] Write beat taken this cycle
        .o_rd_valid      ( w_sdram1_rd_valid), // [ 1] Read beat valid
        .o_rd_beat       ( w_sdram1_rd_beat ), // [ 3] Index of that read beat
        .o_rd_data       ( w_sdram1_rd_data ), // [16] Data of that read beat
        .o_init_done     ( w_sdram_init_done), // [ 1] Initialization done (controller ready)
        .o_busy          ( w_sdram_busy     ), // [ 1] Busy flag (controller is processing a command)
        //-------------------------------------//---------------------------------------
        // SDRAM interface                     // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_sd_clk        ( O_SD_CLK         ), // [ 1] SDRAM clock (connect to board pin; SDRAM receives this directly, so no phase shift here)
        .o_sd_cke        ( O_SD_CKE         ), // [ 1] SDRAM clock enable
        .o_sd_cs_n       ( O_SD_CS_N        ), // [ 1] SDRAM chip select (active-low)
        .o_sd_ras_n      ( O_SD_RAS_N       ), // [ 1] SDRAM row address strobe (active-low)
        .o_sd_cas_n      ( O_SD_CAS_N       ), // [ 1] SDRAM column address strobe (active-low)
        .o_sd_we_n       ( O_SD_WE_N        ), // [ 1] SDRAM write enable (active-low)
        .o_sd_ldqm       ( O_SD_LDQM        ), // [ 1] SDRAM DQ0..7 mask (active-high)
        .o_sd_udqm       ( O_SD_UDQM        ), // [ 1] SDRAM DQ8..15 mask (active-high)
        .o_sd_bs         ( O_SD_BS          ), // [ 2] SDRAM bank select
        .o_sd_a          ( O_SD_A           ), // [13] SDRAM address bus (A0-A12)
        .t_sd_dq         ( T_SD_DQ          ));// [16] SDRAM data bus (DQ0-DQ15, bidirectional)

    // SDRAM #2 (Sipeed Tang PMOD on J5/CONN B): apb_peripherals slot 6 (u_apb_sdram ->
    // sdram_512m16_controller, 64 MB) drives the O_SD2_*/T_SD2_DQ pins, so no dedicated
    // controller is instantiated here. It is both an APB register window and, through
    // apb_sdram's memory port (the i_sd2_mem_* pins above), CPU main memory at 0x0200_0000.
    // CKE is tied high on the Pmod (no FPGA pin).

endmodule : fpga_top
`default_nettype wire
