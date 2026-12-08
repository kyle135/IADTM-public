//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        fpga_top.sv
//  Module:      fpga_top
//  Target:      rzrd Altera Cyclone IV E starter board V3.0 (EP4CE6E22C8, TQFP-144)
//  Source:      http://rzrd.net/product/?79_502.html
//
//  Description:
//      Top-level wrapper for the rzrd EP4CE6 starter board, integrating a MOS 6502
//      core with low on-chip RAM, an SDRAM-backed user-RAM window, a boot ROM, and
//      the APB peripheral cluster.
//
//      Memory map (unified 6502 bus, 64 KB):
//          $0000 .. $02FF   Low RAM    (block RAM): zero page, stack, page-2 vectors
//          $0300 .. $0FFF   User RAM   (SDRAM-backed, wait-stated)
//          $1000 .. $11FF   APB peripheral window (512 B, 8 x 64 B slots)
//          $1200 .. $BFFF   User RAM   (SDRAM-backed, wait-stated)
//          $C000 .. $FFFF   Boot ROM   (EhBASIC + SoC monitor, or smoke image)
//
//      Peripheral window slots ($1000 base, 64 B each, decoded on APB paddr[8:6]):
//          $1000  slot 0  apb_vga                      ON BOARD
//          $1040  slot 1  apb_ps2_controller           PMOD-PS2 Module PS 2 Mouse Keyboard Socket Compatible
//          $1080  slot 2  apb_uart                     PMOD-USB to TTL serial UART For STC <- EhBASIC console I/O lives here
//          $10C0  slot 3  apb_i2c bus 0                ???
//          $1100  slot 4  apb_i2c bus 1                ???
//          $1140  slot 5  SD Card                      PMOD-SDCARD Extension Board ICESugar FPGA Expansion Modul
//          $1180  slot 6  16x2 character LCD (HD44780) ON BOARD
//          $11C0  slot 7  IR (InfraRed)                ON BOARD
//          $1200  slot 8  IP SWITCH/4 Buttons          ON BOARD
//      Why the split RAM: EhBASIC/the monitor want a contiguous user RAM of
//      $0300..$BFFF (~47 KB). That does not fit in the EP4CE6's ~30 KB of block
//      RAM (the 16 KB boot ROM already takes half), so only page 0/1/2 stay
//      on-chip for single-cycle zero-page/stack access; the bulk is served by the
//      on-board HY57V641620 SDRAM. The $1000..$11FF peripheral window overlays the
//      SDRAM range and wins the decode, matching the software memory map exactly.
//
//      Bus timing:
//        - CPU runs on w_cpu_clk = i_clk / 2 (25 MHz). The SDRAM controller,
//          APB bridge, peripherals and seven-segment driver share that clock.
//        - Low RAM and ROM read ports are clocked at i_clk (50 MHz, 2x) so a
//          registered block-RAM read presents as same-cycle data to the core,
//          which consumes i_dat combinationally. Low-RAM writes commit on
//          w_cpu_clk (one clean write per CPU cycle) via the RAM's second port.
//          Clocking the whole design at i_clk instead returns every ROM/RAM
//          read one CPU cycle late and the core never fetches its reset vector.
//        - SDRAM and peripheral (APB) accesses are multi-cycle: w_cpu_ready /
//          i_ready_n stalls the core until the SDRAM adapter (resp. the APB
//          bridge) reports completion. WAITSTATE_EN must be 1 for SDRAM RAM to
//          work - the SDRAM path has no single-cycle mode.
//
//      SDRAM datapath: sdram_ram_adapter turns each 6502 byte access into a single
//      16-bit-word command for sdram_hy57v641620_controller (word addr = byte addr
//      >> 1; addr bit 0 selects the lane; byte writes use LDQM/UDQM). The CPU is
//      stalled until the controller responds; an early access before SDRAM init
//      simply stalls until the RAM is ready.
//
//      History: replaces the earlier MIPS-skeleton scaffold. The dead instruction
//      port, the MIPS boot_rom_ahb, and the inline $FF80 boot-ROM case block have
//      all been removed. The SDRAM moved from an APB register slot to a flat,
//      wait-stated RAM window driven directly here.
//
//      Pinout: see syn/fpga_top.qsf (unchanged - port list is final).
//


//  Date:        2026-06-19
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module fpga_top
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer RAM_AW        = 10,        // Low block-RAM addr width (10 => 1 KB, covers $0000-$03FF)
    parameter integer ROM_AW        = 14,        // Boot ROM address width   (14 => 16 KB)
    parameter         ROM_INIT_FILE = "../sw/ehbasic/ehbasic_rom.hex",  // $readmemh BYTE image, index 0 == $C000 (ehbasic_sdram.hex is a 16-bit word image - wrong for this byte-wide block ROM)
    parameter bit     WAITSTATE_EN  = 1'b1       // 1: stall CPU on peripheral access via i_ready_n
)  (
    //---------------------------------//------------------------------------------------
    // Clocks and reset                // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire        i_clk,          // 50 MHz on-board oscillator           | PIN_23
    input  wire        i_rst_n,         // Active-low reset push-button         | PIN_25
    //---------------------------------//------------------------------------------------
    // User LEDs (active-low)          // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire [ 3:0] o_leds,         // 4x user LED (low = lit)              | PIN_87..84
    //---------------------------------//------------------------------------------------
    // Push-button keys (active-low)   // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire [ 3:0] i_ckey,         // 4x push-button (low = pressed)       | PIN_88..91
    //---------------------------------//------------------------------------------------
    // 4-digit 7-segment display       // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire [ 3:0] o_dig,          // Digit select (multiplex)             | PIN_133/135/136/137
    output wire [ 7:0] o_seg,          // Segment cathodes a..g + dp           | PIN_128/121/125/129/132/126/124/127
    //---------------------------------//------------------------------------------------
    // Buzzer                          // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire        o_beep,         // Piezo buzzer (toggle for tone)       | PIN_110
    //---------------------------------//------------------------------------------------
    // IR receiver                     // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire        i_ir,           // 38 kHz IR receiver active-low output | PIN_100
    //---------------------------------//------------------------------------------------
    // I2C bus 0 (main)                // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    inout  wire        t_i2c_scl,      // Open-drain serial clock              | PIN_99
    inout  wire        t_i2c_sda,      // Open-drain serial data               | PIN_98
    //---------------------------------//------------------------------------------------
    // I2C bus 1                       // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    inout  wire        t_scl,          // Open-drain serial clock              | PIN_112
    inout  wire        t_sda,          // Open-drain serial data               | PIN_113
    //---------------------------------//------------------------------------------------
    // UART (via MAX3232)              // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire        o_uart_txd,     // FPGA TX -> MAX3232 -> PC RX          | PIN_114
    input  wire        i_uart_rxd,     // PC TX -> MAX3232 -> FPGA RX          | PIN_115
    //---------------------------------//------------------------------------------------
    // PS/2 keyboard / mouse           // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire        i_ps_clock,     // PS/2 clock (open-drain, pulled up)   | PIN_119
    input  wire        i_ps_data,      // PS/2 data  (open-drain, pulled up)   | PIN_120
    //---------------------------------//------------------------------------------------
    // VGA (3-bit RGB, 8 colors)       // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire        o_vga_hsync,    // Horizontal sync (active-low default) | PIN_101
    output wire        o_vga_vsync,    // Vertical sync   (active-low default) | PIN_103
    output wire        o_vga_r,        // Red                                  | PIN_106
    output wire        o_vga_g,        // Green                                | PIN_105
    output wire        o_vga_b,        // Blue                                 | PIN_104
    //---------------------------------//------------------------------------------------
    // 16x2 character LCD (HD44780)    // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire        o_lcd_rw,       // Read(1) / Write(0)                   | PIN_138
    output wire        o_lcd_rs,       // Register select (1=data, 0=cmd)      | PIN_141
    output wire        o_lcd_en,       // Enable strobe                        | PIN_143
    output wire [ 7:0] o_lcd_d,        // 8-bit parallel data                  | PIN_142/1/144/3/2/10/7/11
    //---------------------------------//------------------------------------------------
    // SDRAM (HY57V641620, 64 Mbit)    // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire        o_sd_clk,       // SDRAM clock                          | PIN_43
    output wire        o_sd_cke,       // Clock enable                         | PIN_58
    output wire        o_sd_cs_n,      // Chip select (active-low)             | PIN_72
    output wire        o_sd_ras_n,     // Row address strobe (active-low)      | PIN_71
    output wire        o_sd_cas_n,     // Column address strobe (active-low)   | PIN_70
    output wire        o_sd_we_n,      // Write enable (active-low)            | PIN_69
    output wire        o_sd_ldqm,      // DQ0..7  mask                         | PIN_42
    output wire        o_sd_udqm,      // DQ8..15 mask                         | PIN_55
    output wire [ 1:0] o_sd_bs,        // Bank select                          | PIN_73/74
    output wire [11:0] o_sd_a,         // Row/column address                   | PIN_76/77/80/83/68/67/66/65/64/60/75/59
    inout  wire [15:0] t_sd_dq         // 16-bit data bus                      | PIN_28/30/31/...
);

    //-----------------------------------------------------------------------------------
    // Internal signals
    //-----------------------------------------------------------------------------------
    // Clock / reset generation         //-----------------------------------------------
    reg         r_cpu_clk_div = 1'b0;   // 50 MHz board clock divided to 25 MHz CPU clock
    reg  [1:0]  r_rst_n_sync  = 2'b00;  // Reset synchroniser in the CPU clock domain
    reg  [24:0] r_heartbeat   = 25'd0;  // 25 MHz / 2^25 -> ~0.75 Hz visible blink on LED0
    // CPU core interface               //-----------------------------------------------
    wire        w_cpu_clk;              // CPU clock (25 MHz, i_clk / 2)
    /* verilator lint_off SYNCASYNCNET */
    // Deliberate reset-synchroniser pattern: w_cpu_rst_n is the synchronised reset
    // used as an async reset by the always_ff blocks and also read synchronously.
    wire        w_cpu_rst_n;            // CPU reset (active-low, synchronised to w_cpu_clk)
    /* verilator lint_on SYNCASYNCNET */
    // 6502 core bus                    //-----------------------------------------------
    wire [ 7:0] w_cpu_dat_i;            // read data to core
    wire [ 7:0] w_cpu_dat_o;            // write data from core
    wire [15:0] w_cpu_adr;              // address bus
    wire        w_cpu_rd_wr_n;          // 1 = read, 0 = write
    wire        w_cpu_sync;             // opcode-fetch strobe
    wire        w_cpu_phi2_stopped;     // wait-state indicator (placeholder in core)
    wire        w_cpu_ready;            // 1 = bus access complete this cycle
    wire        w_cpu_ready_n;          // -> core i_ready_n (1 = insert wait)
    // Address decode (unified bus)     //-----------------------------------------------
    wire        w_ram_sel;              // $0000-$02FF (low block RAM)
    wire        w_periph_sel;           // $1000-$11FF (APB window)
    wire        w_rom_sel;              // $C000-$FFFF (boot ROM)
    wire        w_sdram_sel;            // $0300-$BFFF minus the APB window (SDRAM user RAM)
    wire [ 7:0] w_ram_rdata;            // Low RAM read data (registered, 2x clock)
    wire [ 7:0] w_rom_rdata;            // ROM read data (registered, 2x clock)
    // SDRAM flat-RAM datapath          //-----------------------------------------------
    wire [ 7:0] w_sdram_rdata;          // SDRAM read byte to the CPU (valid with w_sdram_ready)
    wire        w_sdram_ready;          // SDRAM access complete this cycle (release stall)
    wire        w_sd_cmd_valid;         // adapter -> controller: command valid
    wire        w_sd_cmd_write;         // adapter -> controller: 1 = write, 0 = read
    wire [23:0] w_sd_cmd_addr;          // adapter -> controller: 16-bit-word address
    wire [15:0] w_sd_cmd_wdata;         // adapter -> controller: write data (byte replicated)
    wire [ 1:0] w_sd_cmd_wstrb;         // adapter -> controller: per-lane write strobe
    wire        w_sd_cmd_ready;         // controller -> adapter: ready for a command (status)
    wire        w_sd_rsp_valid;         // controller -> adapter: completion pulse
    wire [15:0] w_sd_rsp_rdata;         // controller -> adapter: read data word
    wire        w_sd_init_done;         // controller: SDRAM init complete (status)
    wire        w_sd_busy;              // controller: transaction in flight (status)
    // AHB-lite shim -> APB bridge -> peripheral cluster
    wire        w_d_HWRITE;             // 1 = write, 0 = read
    wire [ 1:0] w_d_HTRANS;             // 2'b00 = IDLE, 2'b10 = NONSEQ
    wire [ 2:0] w_d_HSIZE;              // 3'b000 = byte, 3'b001 = halfword, 3'b010 = word
    wire [31:0] w_d_HADDR;              // AHB address bus (peripheral window only, low 9 bits matter)
    wire [31:0] w_d_HWDATA;             // AHB write data bus (replicated byte across lanes)
    wire [31:0] w_bridge_HRDATA;        // AHB read data bus (peripheral window only, low 8 bits matter)
    wire        w_bridge_HREADY;        // AHB ready signal (peripheral window only)
    reg         r_apb_busy;             // The bridge holds this CPU cycle's APB transfer
    // APB interface to the peripheral cluster
    wire        w_apb_psel;             // APB select signal
    wire        w_apb_penable;          // APB enable signal
    wire        w_apb_pwrite;           // APB write signal
    wire [31:0] w_apb_paddr;            // APB address bus
    wire [31:0] w_apb_pwdata;           // APB write data bus
    wire [31:0] w_apb_prdata;           // APB read data bus
    wire        w_apb_pready;           // APB ready signal
    wire        w_apb_pslverr;          // APB slave error response
    // Peripheral interrupts (active-high)  //-----------------------------------------------
    wire [ 2:0] w_periph_irq;           // {i2c1, i2c0, ps2}

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_cpu_clk   = r_cpu_clk_div;
    assign w_cpu_rst_n = r_rst_n_sync[1];

    // Region decode off the 6502 address bus. The peripheral window overlays the
    // SDRAM range and takes priority, so w_sdram_sel explicitly excludes it.
    assign w_ram_sel    = (w_cpu_adr < 16'h0300);        // $0000-$02FF  low block RAM
    assign w_periph_sel = (w_cpu_adr[15:9] == 7'h08);    // $1000-$11FF  APB window
    assign w_rom_sel    = (w_cpu_adr[15:14] == 2'b11);   // $C000-$FFFF  boot ROM
    assign w_sdram_sel  = (w_cpu_adr >= 16'h0300) &&     // $0300-$BFFF  SDRAM user RAM,
                          (w_cpu_adr <  16'hC000) &&      //              with the APB
                          (w_cpu_adr[15:9] != 7'h08);     //              window punched out

    // AHB-lite shim driving the bridge for the peripheral window only. The APB
    // slot decode uses paddr[8:6] and per-slave paddr[5:0], so only the low 9
    // address bits matter - the window base ($BE00) is implicit in w_periph_sel.
    assign w_d_HWRITE = ~w_cpu_rd_wr_n;
    // One NONSEQ per CPU access: in the access's first cycle only. The CPU is stalled
    // (and holds its address, R/W and write data) until the bridge finishes, so later
    // cycles of the same access must not start a second transfer.
    assign w_d_HTRANS = (w_periph_sel && !r_apb_busy) ? 2'b10 : 2'b00;
    assign w_d_HSIZE  = 3'b000;                          // byte
    assign w_d_HADDR  = {23'd0, w_cpu_adr[8:0]};
    assign w_d_HWDATA = {4{w_cpu_dat_o}};                // replicate byte across lanes

    // Read-data mux back to the core (byte lane 0 of the APB word for peripherals).
    assign w_cpu_dat_i = w_periph_sel ? w_bridge_HRDATA[7:0]
                       : w_rom_sel    ? w_rom_rdata
                       : w_ram_sel    ? w_ram_rdata
                       : w_sdram_sel  ? w_sdram_rdata
                       :                8'h00;

    // Wait-states: low RAM/ROM are same-cycle (2x clock); SDRAM stalls until the adapter
    // reports the access complete. A peripheral access stalls until its own APB transfer
    // has finished (BUG-016): the bridge's HREADY is a register that also reads 1 while
    // the bridge is idle, so on its own it released the CPU in the access's first cycle,
    // before the transfer had started, and a read returned the previous transfer's data.
    // r_apb_busy marks that the bridge took this access's address phase; HREADY high
    // after that is this transfer's completion, with HRDATA holding its read data.
    assign w_cpu_ready   = w_periph_sel ? (r_apb_busy && w_bridge_HREADY)
                         : w_sdram_sel  ? w_sdram_ready
                         :                1'b1;
    // NOTE: mos_6502 i_ready_n is effectively ACTIVE-HIGH "advance" despite the
    // _n suffix: the core stalls only when i_ready_n == 0 (internally
    // w_ready_stall = ~i_ready_n, and o_phi2_stopped = ~i_ready_n). So feed it
    // the bus-ready level directly - 1 = advance this cycle, 0 = insert a wait.
    // (Driving ~w_cpu_ready here froze the core permanently - it never ran.)
    assign w_cpu_ready_n = WAITSTATE_EN ? w_cpu_ready : 1'b1;

    // LEDs (active-low): heartbeat / opcode fetch / wait-state / peripheral activity.
    assign o_leds[0] = ~r_heartbeat[24];
    assign o_leds[1] = ~w_cpu_sync;
    assign o_leds[2] = ~w_cpu_phi2_stopped;
    assign o_leds[3] = ~w_periph_sel;

    // Tie-offs for peripherals still pending IP.
    assign o_beep    = 1'b0;
    assign o_lcd_rw  = 1'b1;
    assign o_lcd_rs  = 1'b0;
    assign o_lcd_en  = 1'b0;
    assign o_lcd_d   = 8'h00;
    // Unused inputs (kept for the fixed board pinout) and SDRAM status outputs.
    // Only byte lane 0 of the APB read word feeds the CPU; sink the upper lanes.
    wire w_unused = &{1'b0, i_ckey, i_ir, w_apb_pslverr, w_cpu_ready,
                      w_sd_cmd_ready, w_sd_init_done, w_sd_busy,
                      w_bridge_HRDATA[31:8]};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // 50 MHz board clock divided to 25 MHz CPU clock (syn/fpga_top.sdc: cpu_clk).
    always_ff @(posedge i_clk or negedge i_rst_n) begin : CPU_CLK_DIVIDER
        if (!i_rst_n) r_cpu_clk_div <= 1'b0;
        else          r_cpu_clk_div <= ~r_cpu_clk_div;
    end : CPU_CLK_DIVIDER

    // Reset synchroniser in the CPU clock domain.
    always_ff @(posedge w_cpu_clk or negedge i_rst_n) begin : RESET_SYNCHRONIZER
        if (!i_rst_n) r_rst_n_sync <= 2'b00;
        else          r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
    end : RESET_SYNCHRONIZER

    // 25 MHz / 2^25 -> ~0.75 Hz visible blink on LED0.
    always_ff @(posedge w_cpu_clk or negedge w_cpu_rst_n) begin : HEARTBEAT_COUNTER
        if (!w_cpu_rst_n) r_heartbeat <= 25'd0;
        else              r_heartbeat <= r_heartbeat + 25'd1;
    end : HEARTBEAT_COUNTER

    // APB access tracking (BUG-016). Set on the edge where the bridge takes the
    // address phase of a peripheral access; cleared on the edge that releases the CPU.
    // Writes stall too: the core runs with RW_DURING_STALL = 1, so o_rd_wr_n is valid
    // when the bridge samples HWRITE, and the stalled core still drives the write data
    // when the bridge samples HWDATA a cycle later.
    always_ff @(posedge w_cpu_clk or negedge w_cpu_rst_n) begin : APB_ACCESS
        if (!w_cpu_rst_n)
            r_apb_busy <= 1'b0;
        else if (!r_apb_busy)
            r_apb_busy <= w_periph_sel;
        else if (w_bridge_HREADY)
            r_apb_busy <= 1'b0;
    end : APB_ACCESS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    mos_6502
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A               ( 16                   ), // Address width (bits)
        .D               (  8                   ), // Data width (bits)
        .RW_DURING_STALL ( 1'b1                 )) // R/W valid while stalled (APB writes wait-state)
    u_cpu                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions  
        //-----------------------------------------//------------------------------------
        .i_clk           ( w_cpu_clk            ), // [ 1] Clock signal (25 MHz)
        .i_rst_n         ( w_cpu_rst_n          ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // CPU bus interface                       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_phi1          ( 1'b0                 ), // [ 1] Phase-1 clock (unused, phi2 only)
        .i_m2_ext        ( 1'b1                 ), // [ 1] M2 external (unused, phi2 only)
        .i_irq_n         ( ~(|w_periph_irq)     ), // [ 1] Interrupt request (active-low)
        .i_nmi_n         ( 1'b1                 ), // [ 1] Non-maskable interrupt (active-low)
        .i_ready_n       ( w_cpu_ready_n        ), // [ 1] Ready signal (active-low)
        .i_so_n          ( 1'b1                 ), // [ 1] Set overflow (unused, tied high)
        .i_dat           ( w_cpu_dat_i          ), // [ 8] Read data from memory / peripherals
        .o_dat           ( w_cpu_dat_o          ), // [ 8] Write data to memory / peripherals
        .o_adr           ( w_cpu_adr            ), // [16] Address bus
        .o_rd_wr_n       ( w_cpu_rd_wr_n        ), // [ 1] Read/write indicator (1=read, 0=write)
        .o_sync          ( w_cpu_sync           ), // [ 1] Opcode fetch strobe
        .o_phi2_stopped  ( w_cpu_phi2_stopped   ));// [ 1] Wait-state indicator (placeholder in core)

    // Boot ROM ($C000-$FFFF), read port at 2x clock.
    boot_rom
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AW              ( ROM_AW               ), // Address width (depth = 2^AW)
        .INIT_FILE       ( ROM_INIT_FILE        )) // $readmemh ROM image (index 0 == $C000)
    u_boot_rom                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk           ( i_clk                ), // [ 1] Clock signal (2x CPU clock)
        //-----------------------------------------//------------------------------------
        // Address / data bus                      // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_adr           ( w_cpu_adr[ROM_AW-1:0]), // [13] Address bus (CPU address)
        .o_dat           ( w_rom_rdata          ));// [ 8] Read data to the CPU

    // On-chip RAM ($0000-$02FF): port A = CPU read @ i_clk (2x), port B = CPU write @ w_cpu_clk.
    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D               ( 8                    ), // Data width (bits)
        .N               ( 1 << RAM_AW          )) // Number of words (depth = 2^AW, where AW is the address width)
    u_ram                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A - read                           // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_aclk          ( i_clk                ), // [ 1] Clock signal (2x CPU clock)
        .i_arst_n         ( 1'b1                 ), // [ 1] Active-low reset (unused)
        .i_aadr          ( w_cpu_adr[RAM_AW-1:0]), // [13] Address bus (CPU address)
        .i_aena          ( 1'b1                 ), // [ 1] Always enable on port A
        .i_awena         ( 1'b0                 ), // [ 1] Always write-disable on port A
        .i_awstrb        ( 1'b0                 ), // [ 1] Always write-disable on port A
        .i_awdat         ( 8'h00                ), // [ 8] Unused write data
        .o_ardat         ( w_ram_rdata          ), // [ 8] Read data to the CPU
        //-----------------------------------------//------------------------------------
        // Port B - write (CPU clock)              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_bclk          ( w_cpu_clk            ), // [ 1] Clock signal (same as CPU clock)
        .i_brst_n         ( 1'b1                 ), // [ 1] Active-low reset (unused)
        .i_badr          ( w_cpu_adr[RAM_AW-1:0]), // [13] Address bus (CPU address)
        .i_bena          ( w_ram_sel &             // [ 1] Enable on port B when CPU accesses RAM
                          ~w_cpu_rd_wr_n        ), // 
        .i_bwena         ( 1'b1                 ), // [ 1] Always write-enable on port B
        .i_bwstrb        ( 1'b1                 ), // [ 1] Byte write strobe 
        .i_bwdat         ( w_cpu_dat_o          ), // [ 8] Write data from the CPU
        /* verilator lint_off PINCONNECTEMPTY */
        .o_brdat         (                      ));// [ 8] Unused read port (write-only port B)
        /* verilator lint_on PINCONNECTEMPTY */

    // On-board SDRAM as the flat $0300-$BFFF user-RAM window. The adapter turns
    // each 6502 byte access into one 16-bit-word command and wait-states the CPU;
    // the controller owns the SDRAM pins (single physical device => single driver).
    sdram_ram_adapter u_sdram_adapter
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk           ( w_cpu_clk            ), // [ 1] CPU/controller clock (25 MHz)
        .i_rst_n         ( w_cpu_rst_n          ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // 6502 bus side                           // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_sel           ( w_sdram_sel          ), // [ 1] CPU access targets the SDRAM window
        .i_rd_wr_n       ( w_cpu_rd_wr_n        ), // [ 1] 1 = read, 0 = write
        .i_adr           ( w_cpu_adr            ), // [16] CPU byte address
        .i_wdata         ( w_cpu_dat_o          ), // [ 8] CPU write data
        .o_rdata         ( w_sdram_rdata        ), // [ 8] Read byte to the CPU
        .o_ready         ( w_sdram_ready        ), // [ 1] Access complete (release stall)
        //-----------------------------------------//------------------------------------
        // SDRAM controller command/response       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_cmd_valid     ( w_sd_cmd_valid       ), // [ 1] Command valid (held until rsp)
        .o_cmd_write     ( w_sd_cmd_write       ), // [ 1] 1 = write, 0 = read
        .o_cmd_addr      ( w_sd_cmd_addr        ), // [24] 16-bit-word address
        .o_cmd_wdata     ( w_sd_cmd_wdata       ), // [16] Write data (byte replicated)
        .o_cmd_wstrb     ( w_sd_cmd_wstrb       ), // [ 2] Per-lane write strobe
        .i_rsp_valid     ( w_sd_rsp_valid       ), // [ 1] Completion pulse
        .i_rsp_rdata     ( w_sd_rsp_rdata       ));// [16] Read data word

    sdram_hy57v641620_controller
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLK_HZ          ( 25_000_000           )) // Controller clock (matches w_cpu_clk)
    u_sdram_ctrl                                   //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk           ( w_cpu_clk            ), // [ 1] Controller clock (25 MHz)
        .i_rst_n         ( w_cpu_rst_n          ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // Command / response interface            // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_cmd_valid     ( w_sd_cmd_valid       ), // [ 1] Command valid
        .i_cmd_write     ( w_sd_cmd_write       ), // [ 1] 1 = write, 0 = read
        .i_cmd_addr      ( w_sd_cmd_addr        ), // [24] 16-bit-word address
        .i_cmd_wdata     ( w_sd_cmd_wdata       ), // [16] Write data
        .i_cmd_wstrb     ( w_sd_cmd_wstrb       ), // [ 2] Per-lane write strobe
        .o_cmd_ready     ( w_sd_cmd_ready       ), // [ 1] Ready for a command (status)
        .o_rsp_valid     ( w_sd_rsp_valid       ), // [ 1] Completion pulse
        .o_rsp_rdata     ( w_sd_rsp_rdata       ), // [16] Read data word
        .o_init_done     ( w_sd_init_done       ), // [ 1] SDRAM init complete (status)
        .o_busy          ( w_sd_busy            ), // [ 1] Transaction in flight (status)
        //-----------------------------------------//------------------------------------
        // SDRAM device pins                       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_sd_clk        ( o_sd_clk             ), // [ 1] SDRAM clock (forwarded to chip)
        .o_sd_cke        ( o_sd_cke             ), // [ 1] Clock enable (active-high)
        .o_sd_cs_n       ( o_sd_cs_n            ), // [ 1] Chip select (active-low)
        .o_sd_ras_n      ( o_sd_ras_n           ), // [ 1] Row address strobe (active-low)
        .o_sd_cas_n      ( o_sd_cas_n           ), // [ 1] Column address strobe (active-low)
        .o_sd_we_n       ( o_sd_we_n            ), // [ 1] Write enable (active-low)
        .o_sd_ldqm       ( o_sd_ldqm            ), // [ 1] Lower byte data mask
        .o_sd_udqm       ( o_sd_udqm            ), // [ 1] Upper byte data mask
        .o_sd_bs         ( o_sd_bs              ), // [ 2] Bank select
        .o_sd_a          ( o_sd_a               ), // [12] Row/column address
        .io_sd_dq        ( t_sd_dq              ));// [16] Bidirectional data bus

    // AHB-lite -> APB bridge (peripheral window).
    ahb_to_apb_bridge
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .ADDR_BITS       ( 32                   ), // Address bus width (core -> bridge)
        .DATA_BITS       ( 32                   )) // Data bus width (core -> bridge)
    u_d_bridge                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk            ( w_cpu_clk             ), // [ 1] Clock signal (same as CPU clock)
        .rst_n          ( w_cpu_rst_n           ), // [ 1] Active-low reset (same as CPU reset)
        //-----------------------------------------//------------------------------------
        // AHB interface                           // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .HSEL           ( w_periph_sel          ), // [ 1] AHB slave select
        .HWRITE         ( w_d_HWRITE            ), // [ 1] AHB write enable
        .HTRANS         ( w_d_HTRANS            ), // [ 2] AHB transfer type
        .HSIZE          ( w_d_HSIZE             ), // [ 3] AHB transfer size
        .HADDR          ( w_d_HADDR             ), // [32] AHB address bus 
        .HWDATA         ( w_d_HWDATA            ), // [32] AHB write data bus
        .HRDATA         ( w_bridge_HRDATA       ), // [32] AHB read data bus
        .HREADY         ( w_bridge_HREADY       ), // [ 1] AHB ready signal 
        //-----------------------------------------//------------------------------------
        // APB interface                           // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .PSEL           ( w_apb_psel            ), // [ 1] APB peripheral select
        .PENABLE        ( w_apb_penable         ), // [ 1] APB transfer stage indicator
        .PWRITE         ( w_apb_pwrite          ), // [ 1] APB write enable
        .PADDR          ( w_apb_paddr           ), // [32] APB address bus 
        .PWDATA         ( w_apb_pwdata          ), // [32] APB write data bus
        .PRDATA         ( w_apb_prdata          ), // [32] APB read data bus
        .PREADY         ( w_apb_pready          ), // [ 1] APB ready signal
        .PSLVERR        ( w_apb_pslverr         ));// [ 1] APB slave error response

    // APB peripheral cluster (VGA, PS/2, UART, dual I2C, SDRAM).
    apb_peripherals u_apb_peripherals
    (   //-----------------------------------------//------------------------------------
        //Global Signals                           // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk          ( w_cpu_clk             ), // [ 1] Clock signal (25 MHz)
        .i_rst_n        ( w_cpu_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // APB interface                           // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_apb_psel     ( w_apb_psel            ), // [ 1] Peripheral select (active-high)
        .i_apb_penable  ( w_apb_penable         ), // [ 1] Transfer stage indicator
        .i_apb_pwrite   ( w_apb_pwrite          ), // [ 1] Write enable
        .i_apb_paddr    ( w_apb_paddr           ), // [32] Address bus
        .i_apb_pwdata   ( w_apb_pwdata          ), // [32] Write data bus
        .o_apb_prdata   ( w_apb_prdata          ), // [32] Read data bus
        .o_apb_pready   ( w_apb_pready          ), // [ 1] Ready signal for peripheral accesses
        .o_apb_pslverr  ( w_apb_pslverr         ), // [ 1] Peripheral error response
        //-----------------------------------------//------------------------------------
        // PS2 controller (keyboard + mouse)       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_ps2_clock    ( i_ps_clock            ), // [ 1] PS/2 clock (open-drain, pulled up)
        .i_ps2_data     ( i_ps_data             ), // [ 1] PS/2 data  (open-drain, pulled up)
        //-----------------------------------------//------------------------------------
        // UART (EhBASIC console I/O)              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_uart_rxd     ( i_uart_rxd            ), // [ 1] UART receive data
        .o_uart_txd     ( o_uart_txd            ), // [ 1] UART transmit data
        //-----------------------------------------//------------------------------------
        // I2C buses                               // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .t_i2c0_scl     ( t_i2c_scl             ), // [ 1] I2C0 serial clock
        .t_i2c0_sda     ( t_i2c_sda             ), // [ 1] I2C0 serial data
        .t_i2c1_scl     ( t_scl                 ), // [ 1] I2C1 serial clock
        .t_i2c1_sda     ( t_sda                 ), // [ 1] I2C1 serial data
        //-----------------------------------------//------------------------------------
        // VGA outputs (3-bit RGB, 8 colors)       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_vga_hsync    ( o_vga_hsync           ), // [ 1] Horizontal sync (active-high)
        .o_vga_vsync    ( o_vga_vsync           ), // [ 1] Vertical sync (active-high)
        .o_vga_r        ( o_vga_r               ), // [ 3] Red color component
        .o_vga_g        ( o_vga_g               ), // [ 3] Green color component
        .o_vga_b        ( o_vga_b               ), // [ 3] Blue color component
        //-----------------------------------------//------------------------------------
        // Peripheral interrupts                   // Size & Descriptions
        //-----------------------------------------//------------------------------------
        // NOTE: SDRAM is no longer an APB peripheral - it backs the flat user-RAM
        // window and is driven by u_sdram_ctrl / u_sdram_adapter below.
        .o_irq          ( w_periph_irq          ));// [ 3] {i2c1, i2c0, ps2} (active-high)

    seven_segment                                // 7-segment display shows the live 6502 address bus.
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLK_HZ         ( 25_000_000            ), // Input clock frequency (for refresh timing)
        .REFRESH_HZ     ( 200                   )) // Refresh rate (too fast = flicker, too slow = visible)
    u_seven_segment                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        //Global Signals                           // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk            ( w_cpu_clk             ), // [ 1] Input clock (25 MHz)
        .rst_n          ( w_cpu_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // User I/O                                // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .value          ( w_cpu_adr             ), // [16] Value to display (hex)
        .dp             ( {4{r_heartbeat[24]}}  ), // [ 4] Decimal points (heartbeat blink)
        .dig            ( o_dig                 ), // [ 4] Digit select (multiplex)
        .seg            ( o_seg                 ));// [ 8] Segment cathodes a..g + dp

endmodule : fpga_top
`default_nettype wire
