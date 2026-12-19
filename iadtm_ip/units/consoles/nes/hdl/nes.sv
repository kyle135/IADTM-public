//---------------------------------------------------------------------------------------
// File Name: nes.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   NES FPGA
// Description: NES Top-Level Wrapper
//
// Original NES Block Diagram
// ┌────────────────┐  ┌────────────┐
// │ Game Cartridge │  │   Lockout  │
// │ ┌────────────┐ │  └─────┬──────┘
// │ │  Lockout   ├─┼────────┘                         ┌───────────────┐
// │ └────────────┘ │                     ┌────────────┤ 2KB Video RAM │
// │                │                     │            └───────────────┘ 
// │ ┌────────────┐ │              ┌──────┴─────┐ 
// │ │ Character  ├─┼──────────────┤  Picture   ├─────────────────────────── TV
// │ │ ROM/RAM    │ │              │ Processing │
// │ │ ROM/RAM    │ │              │    Unit    │
// │ └────────────┘ │              └────────────┘ 
// │                │
// │ ┌────────────┐ │
// │ │    Mask    ├─┼──────┐       ┌────────────┐      ┌───────────────┐
// │ │    ROM     │ │      │       │ Rico 2A03  ├──────┤     Audio     ├──── Speaker
// │ └────────────┘ │      │───────┤    CPU     │      │  Processing   │
// │                │      │       │            │      │     Unit      │
// │ ┌────────────┐ │      │       │ (mos_6502) │      └───────────────┘
// │ │  Work RAM  ├─┼──────┘       └─────┬──────┘    
// │ │ (optional) │ │                    │             ┌───────────────┐
// │ └────────────┘ │                    └─────────────┤ 2KB Video RAM │
// └────────────────┘                                  └───────────────┘ 
//
// ┌────────────────┐
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
`include "nes_runtime_cart.svh"
`include "nes_cart_data.svh"
`include "nes_mmc5.svh"
`include "nes_mmc2.svh"
module nes
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire       i_clk,            // 50 MHz board clock
    input  wire       i_rst_n,          // Active-low reset
    //----------------------------------//-----------------------------------------------
    // Joypad-specific I/O              // Descriptions
    //----------------------------------//-----------------------------------------------
    // Player 1 NES Pad                 //-----------------------------------------------
    input wire        i_btn1_a_n,       // Gamepad A button (active low)
    input wire        i_btn1_b_n,       // Gamepad B button (active low)
    input wire        i_btn1_sel_n,     // Gamepad Select button (active low)
    input wire        i_btn1_start_n,   // Gamepad Start button (active low)
    input wire        i_btn1_up_n,      // Gamepad Up button (active low)
    input wire        i_btn1_down_n,    // Gamepad Down button (active low)
    input wire        i_btn1_left_n,    // Gamepad Left button (active low)
    input wire        i_btn1_right_n,   // Gamepad Right button (active low)
    // Player 2 NES Pad                 //-----------------------------------------------
    input wire        i_btn2_a_n,       // Gamepad A button (active low)
    input wire        i_btn2_b_n,       // Gamepad B button (active low)
    input wire        i_btn2_sel_n,     // Gamepad Select button (active low)
    input wire        i_btn2_start_n,   // Gamepad Start button (active low)
    input wire        i_btn2_up_n,      // Gamepad Up button (active low)
    input wire        i_btn2_down_n,    // Gamepad Down button (active low)
    input wire        i_btn2_left_n,    // Gamepad Left button (active low)
    input wire        i_btn2_right_n,   // Gamepad Right button (active low)
    
    //----------------------------------//-----------------------------------------------
    // Audio                            // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire       o_beep,           // Audio beep output (active high)
    output wire [7:0] o_audio_level,    // APU mix, 0-255 unsigned (CPU clock domain)
    //----------------------------------//-----------------------------------------------
    // VGA                              // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire       o_vga_hsync,      // VGA horizontal sync (active high)
    output wire       o_vga_vsync,      // VGA vertical sync (active high)
    output wire [7:0] o_vga_r,          // VGA red signal (8-bit)
    output wire [7:0] o_vga_g,          // VGA green signal (8-bit)
    output wire [7:0] o_vga_b           // VGA blue signal (8-bit)
    `NES_EXT_PRG_PORTS
    `NES_RT_PORTS
`ifdef NES_FRAME_BUFFER
    // Frame buffer pixels (NES_FRAME_BUFFER; see nes_vga_bg_test), on the system clock.
    ,output wire      o_fb_we,          // One NES pixel this clock
    output wire [7:0] o_fb_x,           // ... x (0-255)
    output wire [7:0] o_fb_y,           // ... y (0-239)
    output wire [5:0] o_fb_idx          // ... NES palette index
`endif
);

    //-----------------------------------------------------------------------------------
    // Internal signals
    //-----------------------------------------------------------------------------------
    reg         r_sys_clk_div = 1'b0;   // Board clock / 2: the 25 MHz system clock (PPU timing, VGA)
    reg  [ 1:0] r_rst_n_sync  = 2'b00;  // System-clock reset synchronizer (active low)
    reg  [ 1:0] r_ppu_dot_phase = 2'd0; // PPU dots since the last CPU clock edge (0-2)
    reg         r_cpu_clk_pre = 1'b0;   // CPU clock waveform on the system clock's rising edge
    reg         r_cpu_clk     = 1'b0;   // CPU clock: r_cpu_clk_pre on the falling edge (one rising edge per three PPU dots)
    reg  [ 1:0] r_cpu_rst_cnt = 2'd0;   // CPU clock edges seen since system reset released
    reg  [24:0] r_heartbeat   = 25'd0;  // Free-running counter to indicate system heartbeat (for LED blinking)
    // Global signals                   //-----------------------------------------------
    wire        w_sys_clk;              // 25 MHz system clock (PPU timing, VGA output)
    wire        w_sys_rst_n;            // Reset synchronized to the system clock (active low)
    wire        w_cpu_clk;              // CPU clock: 1/3 of the PPU dot rate (NTSC 1.79 MHz)
    wire        w_cpu_rst_n;            // CPU-side reset, held for three CPU clock edges (active low)
    // CPU register interface           //-----------------------------------------------
    wire [ 7:0] w_cpu_dat_i;            // CPU data bus input (to CPU)
    wire [ 7:0] w_cpu_dat_o;            // CPU data bus output (from CPU)
    wire [15:0] w_cpu_adr;              // CPU address bus output (from CPU)
    wire        w_cpu_rd_wr_n;          // CPU read/write signal (active low for write)
    wire        w_cpu_sync;             // CPU sync signal (indicates opcode fetch cycles)
    wire        w_cpu_phi2_stopped;     // Indicates when the CPU is stoppe
    wire        w_cpu_rdy_n;            // Active-low OAM DMA wait-state request
    wire        w_cpu_nmi_n;            // CPU NMI signal (active low)
    wire        w_cpu_irq_n;            // CPU IRQ signal from the APU (active low)
    // Joypad register interface        //----------------------------- ------------------
    wire [7:0]  w_joypad1_buttons;      // Joypad 1 button states (active high for pressed)
    wire        w_btn1_a;               // Joypad A button state (active high for pressed)
    wire        w_btn1_b;               // Joypad B button state (active high for pressed)
    wire        w_btn1_select;          // Joypad Select button state (active high for pressed)
    wire        w_btn1_start;           // Joypad Start button state (active high for pressed)
    wire        w_btn1_up;              // Joypad Up button state (active high for pressed)
    wire        w_btn1_down;            // Joypad Down button state (active high for pressed)
    wire        w_btn1_left;            // Joypad Left button state (active high for pressed)
    wire        w_btn1_right;           // Joypad Right button state (active high for pressed)
    wire [7:0]  w_joypad2_buttons;      // Joypad 2 button states (active high for pressed)
    wire        w_btn2_a;               // Joypad A button state (active high for pressed)
    wire        w_btn2_b;               // Joypad B button state (active high for pressed)
    wire        w_btn2_select;          // Joypad Select button state (active high for pressed)
    wire        w_btn2_start;           // Joypad Start button state (active high for pressed)
    wire        w_btn2_up;              // Joypad Up button state (active high for pressed)
    wire        w_btn2_down;            // Joypad Down button state (active high for pressed)
    wire        w_btn2_left;            // Joypad Left button state (active high for pressed)
    wire        w_btn2_right;           // Joypad Right button state (active high for pressed)
    // PPU register interface and MMC3 fetch clock //-----------------------------------
    wire        w_ppu_vblank;           // CPU-visible 2C02 vertical blank signal
    reg         r_ppu_vbl_first_dot = 1'b0; // vblank began on the first dot after a CPU edge
    reg         r_ppu_vblend_first_dot = 1'b0; // vblank ended on the first dot after a CPU edge
    wire        w_vga_vblank;           // Legacy VGA transport timing signal
`ifdef NES_FRAME_BUFFER
    wire        w_frame_start;          // 2C02 frame start (scanline 0, dot 0)
`endif
    wire [8:0]  w_ppu_dot;
    wire [8:0]  w_ppu_scanline;
    wire        w_ppu_odd_frame;
    wire        w_ppu_visible;
    wire        w_ppu_vblank_start;
    wire        w_ppu_vblank_end;
    wire        w_ppu_tick;
    wire        w_ppu_prerender;
    wire        w_ppu_rendering;
    wire        w_ppu_background_fetch;
    wire        w_ppu_a12;              // Generated MMC3 pattern-fetch A12
    reg         r_ppu_a12_smp_tick = 1'b0; // The last system clock was a CPU cycle's second dot tick
    reg         r_ppu_a12_cyc = 1'b0;   // A12 as of a CPU cycle's second dot, for the mapper
    wire        w_ppu_bus_a12;          // v[12] from PPUADDR/PPUDATA, the bus A12 when not rendering
    wire [14:0] w_ppu_v;                // v, the 2C02's scroll counter and PPUDATA address
    wire [7:0]  w_ppu_pixel_x;
    wire [7:0]  w_ppu_pixel_y;
    wire [7:0]  w_ppu_ctrl;             // PPU control register (latched on writes to $2000)
    wire [7:0]  w_ppu_mask;             // PPU mask register (latched on writes to $2001)
    wire [7:0]  w_ppu_scroll_x;         // PPU scroll X register (latched on writes to $2005, first write)
    wire [7:0]  w_ppu_scroll_y;         // PPU scroll Y register (latched on writes to $2005, second write)
    wire [7:0]  w_ppu_adr_hi;           // PPU address high byte (latched on writes to $2006, first write)
    wire [7:0]  w_ppu_adr_lo;           // PPU address low byte (latched on writes to $2006, second write)
    wire [7:0]  w_ppu_dat_out;          // PPU data bus output (from CPU writes to $2007)
    wire        w_ppu_dat_wr;           // PPU data write strobe (active high on CPU writes to $2007)
    wire        w_ppu_oam_wr;           // OAM data write strobe (active high on CPU writes to $2004)
    wire [7:0]  w_ppu_oam_adr;          // OAM address register (latched on writes to $2003)
    wire [7:0]  w_ppu_oam_dat;          // OAM data register (latched on writes to $2004)
    wire [7:0]  w_ppu_dat_in;           // PPU data read bus (to CPU reads from $2007)
    wire [7:0]  w_ppu_dat_underlay;     // PPU underlay read bus (palette-read buffer source)
    wire [4:0]  w_cart_chr_bank0;
    wire [4:0]  w_cart_chr_bank1;
    wire [1:0]  w_cart_mirror_mode;
    wire        w_cart_mapper1_active;
    wire        w_cart_chr_4k_mode;
    wire [4:0]  w_cart_mapper3_chr_bank;
    wire        w_cart_mapper3_active;
    wire [7:0]  w_cart_mapper4_chr_bank0_2k;
    wire [7:0]  w_cart_mapper4_chr_bank1_2k;
    wire [7:0]  w_cart_mapper4_chr_bank2_1k;
    wire [7:0]  w_cart_mapper4_chr_bank3_1k;
    wire [7:0]  w_cart_mapper4_chr_bank4_1k;
    wire [7:0]  w_cart_mapper4_chr_bank5_1k;
    wire        w_cart_mapper4_chr_2k_mode;
    wire        w_cart_mapper4_active;
    wire        w_cart_exram_wr;        // MMC5 ExRAM write strobe (CPU clock)
    wire [ 9:0] w_cart_exram_adr;       // MMC5 ExRAM address
    wire [ 7:0] w_cart_exram_wdat;      // MMC5 ExRAM write data
    wire [ 7:0] w_cart_exram_rdat;      // MMC5 ExRAM read data (from the renderer)
    wire [`NES_MMC5_W-1:0] w_cart_mmc5; // MMC5 state bus (nes_mmc5.svh)
    wire [`NES_MMC2_W-1:0] w_cart_mmc2;     // MMC2 CHR banks (nes_mmc2.svh)
    // Audio output signals (from APU)  //-----------------------------------------------
    wire        w_apu_beep;             // APU beep output signal (active high)
    wire [7:0]  w_apu_level;            // APU output level (8-bit)
    wire        w_sprite0_hit;          // Sprite 0 hit flag (active high)
    wire        w_sprite_overflow;      // Sprite overflow flag (active high)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Audio output signal (from APU test module)        //-------------------------------
    assign o_beep      = w_apu_beep;                    // Audio beep output (active high)
    assign o_audio_level = w_apu_level;                 // APU mix level
    // CPU clock and reset signals                      //-------------------------------
    assign w_sys_clk   = r_sys_clk_div;                 // 25 MHz system clock (board clock / 2)
    assign w_sys_rst_n = r_rst_n_sync[1];               // Reset synchronized to the system clock
    assign w_cpu_clk   = r_cpu_clk;                     // CPU clock (1/3 of the PPU dot rate)
    assign w_cpu_rst_n = (r_cpu_rst_cnt == 2'd3);       // CPU side leaves reset after three CPU edges

    // PPU dot tick: a phase accumulator on the 25 MHz system clock asserts
    // w_ppu_tick at the NTSC dot rate, 5,369,318 per second (about 0.215 per
    // system clock), and nes_2c02_timing advances one dot per tick.
    localparam integer SYS_CLOCK_HZ = 25000000;
    localparam integer NTSC_PPU_HZ  = 5369318;
    reg [24:0] r_ppu_phase;
    assign w_ppu_tick = (r_ppu_phase + NTSC_PPU_HZ >= SYS_CLOCK_HZ);
    always_ff @(posedge w_sys_clk) begin
        if (!w_sys_rst_n)
            r_ppu_phase <= 25'd0;
        else if (w_ppu_tick)
            r_ppu_phase <= r_ppu_phase + NTSC_PPU_HZ - SYS_CLOCK_HZ;
        else
            r_ppu_phase <= r_ppu_phase + NTSC_PPU_HZ;
    end

    // CPU clock: the 2A03 runs one cycle per three 2C02 dots (BUG-063: the
    // CPU used to run one cycle per system clock, about 14 times too fast).
    // r_cpu_clk rises on every third dot tick and falls on the next one, so a
    // CPU cycle is three dots (about 14 system clocks), high for one dot and
    // low for two. Everything on the CPU side (mos_6502, nes_cpu_map with the
    // APU, DMA, mappers and work RAM) runs on it; the PPU timing and the VGA
    // renderer stay on w_sys_clk. The CPU side reads the PPU's levels (vblank,
    // A12, sprite flags) and the renderer sees each CPU write strobe for a
    // whole CPU cycle, writing the same address and data on each system clock.
    //
    // r_cpu_clk_pre is that waveform on the system clock's rising edge, the edge
    // on which the PPU timing (vblank, dot, A12) also changes; r_cpu_clk copies it
    // on the falling edge, half a system clock later. A CPU edge therefore never
    // coincides with a PPU-side change: the CPU side samples PPU signals settled
    // since the rising edge, and its own outputs change mid-cycle and are taken by
    // the PPU side on the next rising edge, as before. With the CPU clock on the
    // rising edge, CPU-side flops sampled PPU signals as they changed: Verilator
    // took the new value and Questa the old (vblank at scanline 241 dot 1, so
    // apu_reset/4017_written synced a frame apart), and on an FPGA it is a hold
    // race between two clock-to-out paths.
    always_ff @(posedge w_sys_clk) begin
        if (!w_sys_rst_n) begin
            r_ppu_dot_phase <= 2'd0;
            r_cpu_clk_pre   <= 1'b0;
            r_cpu_rst_cnt   <= 2'd0;
        end else if (w_ppu_tick) begin
            r_ppu_dot_phase <= (r_ppu_dot_phase == 2'd2) ? 2'd0 : r_ppu_dot_phase + 2'd1;
            r_cpu_clk_pre   <= (r_ppu_dot_phase == 2'd2);
            if ((r_ppu_dot_phase == 2'd2) && (r_cpu_rst_cnt != 2'd3))
                r_cpu_rst_cnt <= r_cpu_rst_cnt + 2'd1;
        end
    end

    always_ff @(negedge w_sys_clk)
        r_cpu_clk <= r_cpu_clk_pre;

    // Rendering enable as the 2C02 sees it. A $2001 write reaches the PPU during
    // phi2, before the CPU edge that loads w_ppu_mask: the PPU acts on the new
    // value from the last dot tick of the write cycle (r_ppu_dot_phase == 2), one
    // dot before the register changes. ppu_vbl_nmi/10-even_odd_timing pins this
    // to the dot through the odd-frame skip.
    wire w_ppu_mask_wr = !w_cpu_rd_wr_n && (w_cpu_adr[15:13] == 3'b001) && (w_cpu_adr[2:0] == 3'd1);
    wire w_ppu_rendering_en = (w_ppu_mask_wr && (r_ppu_dot_phase == 2'd2)) ?
                              (w_cpu_dat_o[3] | w_cpu_dat_o[4]) : (w_ppu_mask[3] | w_ppu_mask[4]);

    // Where in its CPU cycle vblank began. The CPU edge follows the dot tick with
    // r_ppu_dot_phase == 2, so a tick with phase 0 starts the first dot after it.
    // nes_ppu_regs uses this to tell a $2002 read one PPU clock before the flag
    // set (which suppresses it) from one two or three clocks before (which does
    // not). Updated on the tick that starts scanline 241 dot 1, held until the
    // next frame.
    // r_ppu_vblend_first_dot is the same for the end of vblank (pre-render line
    // dot 1), which nes_ppu_regs needs for a $2000 write enabling NMI there.
    always_ff @(posedge w_sys_clk) begin
        if (!w_sys_rst_n) begin
            r_ppu_vbl_first_dot    <= 1'b0;
            r_ppu_vblend_first_dot <= 1'b0;
        end else if (w_ppu_tick && (w_ppu_dot == 9'd0)) begin
            if (w_ppu_scanline == 9'd241)
                r_ppu_vbl_first_dot    <= (r_ppu_dot_phase == 2'd0);
            if (w_ppu_scanline == 9'd261)
                r_ppu_vblend_first_dot <= (r_ppu_dot_phase == 2'd0);
        end
    end

    // What the 2C02's dots do to its scroll counter v, gathered over the three dots of a CPU
    // cycle for nes_ppu_regs, which holds v (the PPUDATA address too) and applies them at the
    // CPU edge that ends the cycle. While rendering: coarse X steps every eight dots of the
    // background fetches, Y at dot 256, the horizontal bits come from t at dot 257 and the
    // vertical ones at dots 280-304 of the pre-render line.
    wire [4:0] w_ppu_scroll_dot = {w_ppu_rendering,
                                   w_ppu_rendering && w_ppu_prerender &&
                                       (w_ppu_dot >= 9'd280) && (w_ppu_dot <= 9'd304),
                                   w_ppu_rendering && (w_ppu_dot == 9'd257),
                                   w_ppu_rendering && (w_ppu_dot == 9'd256),
                                   w_ppu_background_fetch && (w_ppu_dot[2:0] == 3'd0)};
    reg  [4:0] r_ppu_scroll_ev;
    always_ff @(posedge w_sys_clk) begin
        if (!w_sys_rst_n)
            r_ppu_scroll_ev <= 5'd0;
        else if (w_ppu_tick)
            r_ppu_scroll_ev <= {w_ppu_scroll_dot[4], w_ppu_scroll_dot[3:0] |
                                ((r_ppu_dot_phase == 2'd0) ? 4'd0 : r_ppu_scroll_ev[3:0])};
    end

    // A12 as the cartridge sees it within a CPU cycle. The MMC3 drives /IRQ from the
    // A12 rise and the CPU samples /IRQ in phi2, so a rise on a cycle's first or
    // second dot is seen in that cycle and one on the third dot only in the next.
    // That is calibrated, not derived: mmc3_test_2/4-scanline_timing pins it to the
    // PPU clock in both $2000 modes (live A12 was a dot early, sampling after the
    // first dot a dot late). NMI's point is a dot earlier (r_ppu_vbl_first_dot);
    // the MMC3's own /IRQ delay is the likely difference. A12 is sampled on the
    // system clock after the second dot's tick, once the timing block's registered
    // A12 has updated (ticks are never on consecutive clocks), and held.
    always_ff @(posedge w_sys_clk) begin
        if (!w_sys_rst_n) begin
            r_ppu_a12_smp_tick <= 1'b0;
            r_ppu_a12_cyc     <= 1'b0;
        end else begin
            r_ppu_a12_smp_tick <= w_ppu_tick && (r_ppu_dot_phase == 2'd1);
            if (r_ppu_a12_smp_tick)
                r_ppu_a12_cyc <= w_ppu_a12;
        end
    end

`ifdef NES_FRAME_BUFFER
    // The frame buffer drives the monitor, so the renderer's raster is locked to the
    // 2C02 (nes_vga_bg_test LINE_LOCK): it starts each scanline at dot LOCK_DOT of the
    // one before, and sprite 0 hit is reported on its dot. Sprite overflow comes from
    // nes_2c02_sprite_eval, which scans OAM on the 2C02's dots (its own 256-byte copy),
    // the hardware's diagonal scan after the eighth sprite included.
    localparam logic [8:0] LOCK_DOT = 9'd290;
    logic r_line_go;
    logic r_frame_go;
    wire  w_eval_sprite_overflow;
    always_ff @(posedge w_sys_clk) begin
        if (!w_sys_rst_n) begin
            r_line_go  <= 1'b0;
            r_frame_go <= 1'b0;
        end else begin
            r_line_go  <= w_ppu_tick && (w_ppu_dot == LOCK_DOT) && (w_ppu_scanline <= 9'd238);
            r_frame_go <= w_ppu_tick && (w_ppu_dot == LOCK_DOT) && (w_ppu_scanline == 9'd261);
        end
    end
    nes_2c02_sprite_eval u_nes_2c02_sprite_eval (
        .i_clk(w_sys_clk), .i_rst_n(w_sys_rst_n), .i_ppu_tick(w_ppu_tick),
        .i_dot(w_ppu_dot), .i_scanline(w_ppu_scanline),
        .i_rendering_enabled(w_ppu_mask[3] || w_ppu_mask[4]),
        .i_sprite_16(w_ppu_ctrl[5]), .i_oam_wr(w_ppu_oam_wr),
        .i_oam_adr(w_ppu_oam_adr), .i_oam_dat(w_ppu_oam_dat),
        .i_cpu_oam_adr(w_ppu_oam_adr), .i_secondary_adr(5'd0),
        .o_cpu_oam_dat(), .o_secondary_dat(),
        .o_sprite_overflow(w_eval_sprite_overflow),
        .o_eval_n(), .o_eval_m()
    );
    wire w_status_sprite_overflow = w_eval_sprite_overflow;
`else
    wire w_status_sprite_overflow = w_sprite_overflow;
`endif

    nes_2c02_timing u_nes_2c02_timing
    (
        .i_clk               ( w_sys_clk              ),
        .i_rst_n             ( w_sys_rst_n            ),
        .i_ppu_tick          ( w_ppu_tick             ),
        .i_rendering_enabled ( w_ppu_rendering_en     ),
        .i_pattern_table_high( w_ppu_ctrl[4]              ),
        .i_sprite_table_high ( w_ppu_ctrl[3]              ),
        .i_sprite_16         ( w_ppu_ctrl[5]              ),
        .i_bus_a12           ( w_ppu_bus_a12              ),
        .o_dot               ( w_ppu_dot              ),
        .o_scanline          ( w_ppu_scanline         ),
        .o_odd_frame         ( w_ppu_odd_frame         ),
        .o_visible           ( w_ppu_visible           ),
        .o_vblank            ( w_ppu_vblank            ),
        .o_vblank_start      ( w_ppu_vblank_start      ),
        .o_vblank_end        ( w_ppu_vblank_end        ),
        .o_prerender         ( w_ppu_prerender         ),
        .o_rendering         ( w_ppu_rendering         ),
        .o_background_fetch  ( w_ppu_background_fetch  ),
        .o_mapper_a12        ( w_ppu_a12               ),
        .o_pixel_x           ( w_ppu_pixel_x           ),
        .o_pixel_y           ( w_ppu_pixel_y           ),
`ifdef NES_FRAME_BUFFER
        .o_frame_start       ( w_frame_start          ),
`else
        .o_frame_start       ( ),
`endif
        .o_scanline_start    ( )
    );
    // Map board-visible inputs into the full 8-button NES controller shape.
    // Buttons are active-high in the joypad block.
    // Platyer 1 NES Pad                                //-------------------------------
    assign w_btn1_a      = ~i_btn1_a_n;                 // Button A 
    assign w_btn1_b      = ~i_btn1_b_n;                 // Button B
    assign w_btn1_select = ~i_btn1_sel_n;               // Select button
    assign w_btn1_start  = ~i_btn1_start_n;             // Start button
    assign w_btn1_up     = ~i_btn1_up_n;                // Up button
    assign w_btn1_down   = ~i_btn1_down_n;              // Down button
    assign w_btn1_left   = ~i_btn1_left_n;              // Left button
    assign w_btn1_right  = ~i_btn1_right_n;             // Right button
    assign w_joypad1_buttons = {                        // Joypad 1 button states (active high for pressed)
        w_btn1_right,
        w_btn1_left,
        w_btn1_down,
        w_btn1_up,
        w_btn1_start,
        w_btn1_select,
        w_btn1_b,
        w_btn1_a};    
    // Player 2 NES Pad                                 //-------------------------------
    assign w_btn2_a      = ~i_btn2_a_n;                 // Button A
    assign w_btn2_b      = ~i_btn2_b_n;                 // Button B
    assign w_btn2_select = ~i_btn2_sel_n;            // Select button
    assign w_btn2_start  = ~i_btn2_start_n;             // Start button
    assign w_btn2_up     = ~i_btn2_up_n;                // Up button
    assign w_btn2_down   = ~i_btn2_down_n;              // Down button
    assign w_btn2_left   = ~i_btn2_left_n;              // Left button
    assign w_btn2_right  = ~i_btn2_right_n;             // Right button
    assign w_joypad2_buttons = {                        // Joypad 2 button states (active high for pressed)
        w_btn2_right,
        w_btn2_left,
        w_btn2_down,
        w_btn2_up,
        w_btn2_start,
        w_btn2_select,
        w_btn2_b,
        w_btn2_a};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
`ifdef NES_RUNTIME_CART
        if (!i_rt_clk_rst_n) begin                      // Runs through the console's reset
`else
        if (!i_rst_n) begin
`endif
            r_sys_clk_div <= 1'b0;
        end else begin
            r_sys_clk_div <= ~r_sys_clk_div;
        end
    end

    // Reset synchronizer: asserts as soon as i_rst_n falls (the system clock
    // divider stops while i_rst_n is low, so a synchronous clear would never
    // see it and a second reset would not reach the CPU) and releases after
    // two system clocks.
    always_ff @(posedge w_sys_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_rst_n_sync <= 2'b00;
        end else begin
            r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
        end
    end

    always_ff @(posedge w_cpu_clk) begin
        if (!w_cpu_rst_n) begin
            r_heartbeat <= 25'd0;
        end else begin
            r_heartbeat <= r_heartbeat + 25'd1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Module instantiations
    //-----------------------------------------------------------------------------------
    // - Ricoh 2A03 CPU (MOS 6502 variant)
    // - 8-bit data/16-bit address busses
    // - 3 General Purpose Registers (X, Y, and A)
    // - 8-bit Arithmetic Logic Unit (ALU)
    // - 8-bit stack pointer (SP) <-- (16-bit in the mos_6502)
    // - 13 addressing modes
    mos_6502
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                  ( 16                ), // Address bus width (bits)
        .D                  ( 8                 ), // Data bus width (bits)
        .DECIMAL_ENABLE     ( 1'b0              ), // NES Ricoh 2A03 keeps D flag but disables BCD arithmetic
        .RW_DURING_STALL    ( 1'b1              )) // R/W shows the cycle's direction while RDY holds it:
                                                   // DMC DMA decides its halt from it in the same cycle
    u_cpu                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( w_cpu_clk         ), // [ 1] CPU clock signal
        .i_rst_n            ( w_cpu_rst_n       ), // [ 1] CPU reset signal (active low)
        .i_phi1             ( 1'b0              ), // [ 1] CPU phase 1 clock
        .i_m2_ext           ( 1'b1              ), // [ 1] CPU M2 external signal
        .i_irq_n            ( w_cpu_irq_n       ), // [ 1] CPU IRQ signal
        .i_nmi_n            ( w_cpu_nmi_n       ), // [ 1] CPU NMI signal 
        .i_ready_n          ( w_cpu_rdy_n       ), // [ 1] CPU ready_n deasserted: run core (low stalls for DMA)
        .i_so_n             ( 1'b1              ), // [ 1] CPU Set Overflow signal
        .i_dat              ( w_cpu_dat_i       ), // [ 8] CPU data bus input
        .o_dat              ( w_cpu_dat_o       ), // [ 8] CPU data bus output
        .o_adr              ( w_cpu_adr         ), // [16] CPU address bus output
        .o_rd_wr_n          ( w_cpu_rd_wr_n     ), // [ 1] CPU read/write signal
        .o_sync             ( w_cpu_sync        ), // [ 1] CPU sync signal
        .o_phi2_stopped     ( w_cpu_phi2_stopped));// [ 1] Indicates when the CPU is stopped

    //
    // CPU Memory Map
    // - Maps CPU addresses to the appropriate memory or peripheral locations
    // - Handles read and write operations for the CPU
    // - Interfaces with joypad and PPU registers
    // - Connects to the NES cartridge for PRG ROM/RAM access
    //
    nes_cpu_map u_nes_cpu_map
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( w_cpu_clk         ), // [ 1] CPU clock (derived from board clock)
        .i_rst_n            ( w_cpu_rst_n       ), // [ 1] CPU reset (active low)
        //-----------------------------------------//------------------------------------
        // CPU register interface                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_cpu_adr          ( w_cpu_adr         ), // [16] CPU address bus
        .i_cpu_rd_wr_n      ( w_cpu_rd_wr_n     ), // [ 1] CPU read/write signal (active low for write)
        .i_cpu_wdat         ( w_cpu_dat_o       ), // [ 8] CPU write data
        .o_cpu_rdat         ( w_cpu_dat_i       ), // [ 8] CPU read data
        .o_cpu_rdy_n        ( w_cpu_rdy_n       ), // [ 1] CPU wait-state request from OAM DMA
        .o_cpu_nmi_n        ( w_cpu_nmi_n       ), // [ 1] CPU NMI signal        
        .o_cpu_irq_n        ( w_cpu_irq_n       ), // [ 1] Combined APU/MMC3 IRQ signal
        //-----------------------------------------//------------------------------------
        // Joypad register interface               // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_joypad1_buttons  ( w_joypad1_buttons ), // [ 8] Joypad 1 button states
        .i_joypad2_buttons  ( w_joypad2_buttons ), // [ 8] Joypad 2 button states
        //-----------------------------------------//------------------------------------
        // PPU register interface                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_ppu_vblank       ( w_ppu_vblank      ), // [ 1] PPU vertical blank signal
        .i_ppu_vbl_first_dot( r_ppu_vbl_first_dot), // [ 1] vblank began in a CPU cycle's first dot
        .i_ppu_vblend_first_dot( r_ppu_vblend_first_dot), // [ 1] vblank ended in a CPU cycle's first dot
        .i_ppu_a12          ( r_ppu_a12_cyc     ), // [ 1] MMC3 pattern-fetch A12 (per CPU cycle)
        .i_ppu_sprite0_hit  ( w_sprite0_hit     ), // [ 1] PPU sprite 0 hit status
        .i_ppu_sprite_overflow( w_status_sprite_overflow ), // [ 1] PPU sprite overflow status
        .i_ppu_dat_in       ( w_ppu_dat_in      ), // [ 8] PPUDATA read input from video memory model
        .i_ppu_dat_underlay ( w_ppu_dat_underlay), // [ 8] Palette-underlay byte for PPUDATA read buffering
        .o_ppu_ctrl         ( w_ppu_ctrl        ), // [ 8] PPU control register
        .o_ppu_mask         ( w_ppu_mask        ), // [ 8] PPU mask register
        .o_ppu_scroll_x     ( w_ppu_scroll_x    ), // [ 8] PPU scroll X register
        .o_ppu_scroll_y     ( w_ppu_scroll_y    ), // [ 8] PPU scroll Y register
        .o_ppu_adr_hi       ( w_ppu_adr_hi      ), // [ 8] PPU address high byte
        .o_ppu_adr_lo       ( w_ppu_adr_lo      ), // [ 8] PPU address low byte
        .o_ppu_dat_out      ( w_ppu_dat_out     ), // [ 8] PPU data bus output      
        .o_ppu_dat_wr       ( w_ppu_dat_wr      ), // [ 1] PPU data write strobe
        .o_ppu_bus_a12      ( w_ppu_bus_a12     ), // [ 1] v[12], PPU bus A12 when not rendering
        .i_ppu_scroll_ev    ( r_ppu_scroll_ev   ), // [ 5] The 2C02's steps of v in this CPU cycle
        .o_ppu_v            ( w_ppu_v           ), // [15] v
        .o_ppu_oam_wr       ( w_ppu_oam_wr      ), // [ 1] OAM data write strobe
        .o_ppu_oam_adr      ( w_ppu_oam_adr     ), // [ 8] OAM address register
        .o_ppu_oam_dat      ( w_ppu_oam_dat     ), // [ 8] OAM data register
        .o_cart_chr_bank0   ( w_cart_chr_bank0  ),
        .o_cart_chr_bank1   ( w_cart_chr_bank1  ),
        .o_cart_mirror_mode ( w_cart_mirror_mode),
        .o_cart_mapper1_active(w_cart_mapper1_active),
        .o_cart_chr_4k_mode ( w_cart_chr_4k_mode),
        .o_cart_mapper3_chr_bank(w_cart_mapper3_chr_bank),
        .o_cart_mapper3_active(w_cart_mapper3_active),
        .o_cart_mapper4_chr_bank0_2k(w_cart_mapper4_chr_bank0_2k),
        .o_cart_mapper4_chr_bank1_2k(w_cart_mapper4_chr_bank1_2k),
        .o_cart_mapper4_chr_bank2_1k(w_cart_mapper4_chr_bank2_1k),
        .o_cart_mapper4_chr_bank3_1k(w_cart_mapper4_chr_bank3_1k),
        .o_cart_mapper4_chr_bank4_1k(w_cart_mapper4_chr_bank4_1k),
        .o_cart_mapper4_chr_bank5_1k(w_cart_mapper4_chr_bank5_1k),
        .o_cart_mapper4_chr_2k_mode(w_cart_mapper4_chr_2k_mode),
        .o_cart_mapper4_active(w_cart_mapper4_active),
        .i_ppu_scanline     ( w_ppu_scanline    ), // [ 9] MMC5 scanline IRQ
        .i_cart_exram_rdat  ( w_cart_exram_rdat ), // [ 8] MMC5 ExRAM
        .o_cart_exram_wr    ( w_cart_exram_wr   ),
        .o_cart_exram_adr   ( w_cart_exram_adr  ),
        .o_cart_exram_wdat  ( w_cart_exram_wdat ),
        .o_cart_mmc5        ( w_cart_mmc5       ), // [146] MMC5 state bus
        .o_cart_mmc2        ( w_cart_mmc2       ), // [21] MMC2 CHR banks
        .o_apu_beep         ( w_apu_beep        ), // [ 1] Audio beep output
        .o_apu_level        ( w_apu_level       ) `NES_EXT_PRG_CONN `NES_RT_CONN);// [ 8] Audio level debug output

    // VGA Background Test Module
    // - Provides a test pattern for the VGA background using PPU register inputs
    // - Useful for debugging and verifying PPU behavior without a full VGA implementation
    // - Does not generate actual VGA signals, only a test pattern for background verification
`ifdef NES_RUNTIME_CART
    // Any mapper may be loaded: MMC5's features built in, CHR sized by the run-time cart
    nes_vga_bg_test #(.CHR_STORAGE_BANKS(16), .MMC5(1'b1), .MMC2(1'b1)) u_nes_vga_bg_test
`else
    nes_vga_bg_test #(.CHR_STORAGE_BANKS((`NES_CART_MAPPER_NUM == 4 || `NES_CART_MAPPER_NUM == 5) ? 32 :
                                         (`NES_CART_MAPPER_NUM == 9) ? 16 : 1),
                      .MMC5(`NES_CART_MAPPER_NUM == 5), .MMC2(`NES_CART_MAPPER_NUM == 9)) u_nes_vga_bg_test
`endif
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_pix_clk          ( w_sys_clk         ), // 25 MHz system clock: the VGA pixel clock
        .i_rst_n            ( w_sys_rst_n       ), // System reset (active low)
        //-----------------------------------------//------------------------------------
        // PPU register interface                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_ppu_ctrl         ( w_ppu_ctrl        ), // [ 8] PPU control register (latched on writes to $2000)
        .i_ppu_mask         ( w_ppu_mask        ), // [ 8] PPU mask register (latched on writes to $2001)
        .i_cart_chr_bank0   ( w_cart_chr_bank0  ),
        .i_cart_chr_bank1   ( w_cart_chr_bank1  ),
        .i_cart_mirror_mode ( w_cart_mirror_mode),
        .i_cart_mapper1_active(w_cart_mapper1_active),
        .i_cart_chr_4k_mode ( w_cart_chr_4k_mode),
        .i_cart_mapper3_chr_bank(w_cart_mapper3_chr_bank),
        .i_cart_mapper3_active(w_cart_mapper3_active),
        .i_cart_mapper4_active(w_cart_mapper4_active),
        .i_cart_mmc5        ( w_cart_mmc5       ), // [146] MMC5 state bus
        .i_cart_mmc2        ( w_cart_mmc2       ), // [21] MMC2 CHR banks
        .i_exram_wr         ( w_cart_exram_wr   ), // [ 1] MMC5 ExRAM write (CPU clock strobe)
        .i_exram_adr        ( w_cart_exram_adr  ), // [10]
        .i_exram_wdat       ( w_cart_exram_wdat ), // [ 8]
        .o_exram_rdat       ( w_cart_exram_rdat ), // [ 8]
        .i_cart_mapper4_chr_2k_mode(w_cart_mapper4_chr_2k_mode),
        .i_cart_mapper4_chr_bank0_2k(w_cart_mapper4_chr_bank0_2k),
        .i_cart_mapper4_chr_bank1_2k(w_cart_mapper4_chr_bank1_2k),
        .i_cart_mapper4_chr_bank2_1k(w_cart_mapper4_chr_bank2_1k),
        .i_cart_mapper4_chr_bank3_1k(w_cart_mapper4_chr_bank3_1k),
        .i_cart_mapper4_chr_bank4_1k(w_cart_mapper4_chr_bank4_1k),
        .i_cart_mapper4_chr_bank5_1k(w_cart_mapper4_chr_bank5_1k),
        .i_ppu_scroll_x     ( w_ppu_scroll_x    ), // [ 8] PPU scroll X register (latched on writes to $2005, first write)
        .i_ppu_scroll_y     ( w_ppu_scroll_y    ), // [ 8] PPU scroll Y register (latched on writes to $2005, second write)
        .i_ppu_adr_hi       ( w_ppu_adr_hi      ), // [ 8] PPU address high byte (latched on writes to $2006, first write)
        .i_ppu_adr_lo       ( w_ppu_adr_lo      ), // [ 8] PPU address low byte (latched on writes to $2006, second write)
        .i_ppu_dat_out      ( w_ppu_dat_out     ), // [ 8] PPU data bus output (from CPU writes to $2007)
        .i_ppu_dat_wr       ( w_ppu_dat_wr      ), // [ 1] PPU data write strobe (active high on CPU writes to $2007)
        .i_oam_adr          ( w_ppu_oam_adr     ), // [ 8] OAM address register
        .i_oam_dat          ( w_ppu_oam_dat     ), // [ 8] OAM data register
        .i_oam_wr           ( w_ppu_oam_wr      ), // [ 1] OAM data write strobe
        .o_ppu_dat_in       ( w_ppu_dat_in      ), // [ 8] PPU data read bus for $2007 accesses
        .o_ppu_dat_underlay ( w_ppu_dat_underlay), // [ 8] Underlay read bus for palette-read buffering
        //-----------------------------------------//------------------------------------
        // VGA output signals                      // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_hsync            ( o_vga_hsync       ), // [ 1] VGA horizontal sync (active high)
        .o_vsync            ( o_vga_vsync       ), // [ 1] VGA vertical sync (active high)
        .o_r                ( o_vga_r           ), // [ 1] VGA red signal (active high)
        .o_g                ( o_vga_g           ), // [ 1] VGA green signal (active high)
        .o_b                ( o_vga_b           ), // [ 1] VGA blue signal (active high)
        .o_ppu_vblank       ( w_vga_vblank      ), // [ 1] Legacy VGA transport vblank signal
        .o_sprite0_hit      ( w_sprite0_hit     ), // [ 1] Sprite 0 hit indicator
        .o_sprite_overflow  ( w_sprite_overflow  )  // [ 1] Sprite overflow indicator
`ifdef NES_FRAME_BUFFER
        ,.i_line_go         ( r_line_go          ), // [ 1] Draw the next scanline
        .i_frame_go         ( r_frame_go         ), // [ 1] Draw the frame
        .i_ppu_dot          ( w_ppu_dot          ), // [ 9] 2C02 dot
        .i_ppu_scanline     ( w_ppu_scanline     ), // [ 9] 2C02 scanline
        .i_ppu_v            ( w_ppu_v            ), // [15] 2C02 v
        .o_fb_we            ( o_fb_we            ), // [ 1] Frame buffer pixel
        .o_fb_x             ( o_fb_x             ), // [ 8]
        .o_fb_y             ( o_fb_y             ), // [ 8]
        .o_fb_idx           ( o_fb_idx           )  // [ 6]
`endif
        `NES_RT_CONN);

endmodule : nes
`default_nettype wire
