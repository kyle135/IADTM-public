//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        fpga_top.sv
//  Module:      fpga_top
//  Target:      rzrd Altera Cyclone IV E starter board V3.0 (EP4CE6E22C8, TQFP-144)
//  Source:      http://rzrd.net/product/?79_502.html
//
//  Description:
//      Top-level wrapper for the rzrd EP4CE6 starter board.
//
//      EP4CE6E22C8 resources (TQFP-144):
//        LEs ............ 6,272      M9K blocks ..... 30 (270 Kbit)
//        18x18 mults .... 15         PLLs ........... 2
//        Global clocks .. 10
//
//      SIZE NOTE: This target does NOT physically fit a full mips32_1
//      complex (CP0 + CP1/FPU + MMU/TLB). The current integration uses a
//      compact mos_6502 core for board bring-up. The intent remains compile-clean
//      through the Quartus front-end so the design is portable to a larger
//      Cyclone IV E (EP4CE15/EP4CE22) or back to EP4CGX75 without rework.
//      Quartus place-and-route will fail on EP4CE6 - that is expected.
//
//      Pinout: see syn/fpga_top.qsf - derived from the board owner's
//      Pin Planner CSV + Heffernan reference (VGA pins).
//
//      Current state:
//        - Port list and pin mapping FINAL.
//        - Reset synchronizer real; LED[0] heartbeat real.
//        - mos_6502 single-core instance via a lightweight shim to the
//          existing d_ memory path.
//        - d_ path routes peripheral window transactions to
//          ahb_to_apb_bridge for 6502 address range 0x1000..0x11FF.
//        - Bridge feeds an 8-way APB slot decode for the peripheral
//          window (translated to 0x1000_0000..0x1000_01FF on APB).
//
//      Peripheral window map (64-byte slots, on d_ port):
//          0x1000 .. 0x103F   apb_vga            (slot 0)
//          0x1040 .. 0x107F   apb_ps2_controller (slot 1)
//          0x1080 .. 0x10BF   apb_uart           (slot 2)
//          0x10C0 .. 0x10FF   apb_i2c bus 0      (slot 3)
//          0x1100 .. 0x113F   apb_i2c bus 1      (slot 4)
//          0x1140 .. 0x117F   apb_sdram          (slot 5)
//
//      6502 map summary:
//          0x1000 .. 0x11FF   APB peripheral window
//          0xF000 .. 0xFFFF   Local boot ROM (reset vector @ 0xFFFC/0xFFFD)
//          everything else    SDRAM-backed
//
//      Still TODO:
//        - PLL megafunction (cpu currently runs from raw 50 MHz pin).
//        - Boot ROM on i_ port; SDRAM controller for the non-peripheral
//          part of the d_ port address space.
//        - 4 new IP units (ps2, i_ir, buzzer, lcd1602).
//        - top_tb.sv rewrite.
//
//  Date:        2026-06-03


//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module fpga_top (
    //---------------------------------//------------------------------------------------
    // Clocks and reset                // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire         i_clk,           // 50 MHz on-board oscillator           | PIN_23
    input  wire         i_rstn,         // Active-low reset push-button         | PIN_25
    //---------------------------------//------------------------------------------------
    // User LEDs (active-low)          // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire [ 3:0]  o_leds,          // 4x user LED (low = lit)              | PIN_87..84
    //---------------------------------//------------------------------------------------
    // Push-button keys (active-low)   // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire [ 3:0]  i_ckey,          // 4x push-button (low = pressed)       | PIN_88..91
    //---------------------------------//------------------------------------------------
    // 4-digit 7-segment display       // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire [ 3:0]  o_dig,           // Digit select (multiplex)             | PIN_133/135/136/137
    output wire [ 7:0]  o_seg,           // Segment cathodes a..g + dp           | PIN_128/121/125/129/132/126/124/127
    //---------------------------------//------------------------------------------------
    // Buzzer                          // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         o_beep,          // Piezo buzzer (toggle for tone)       | PIN_110
    //---------------------------------//------------------------------------------------
    // IR receiver                     // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire         i_ir,            // 38 kHz IR receiver active-low output | PIN_100
    //---------------------------------//------------------------------------------------
    // I2C bus 0 (main)                // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    inout  wire         t_i2c_scl,       // Open-drain serial clock              | PIN_99
    inout  wire         t_i2c_sda,       // Open-drain serial data               | PIN_98
    //---------------------------------//------------------------------------------------
    // I2C bus 1                       // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    inout  wire         t_scl,           // Open-drain serial clock              | PIN_112
    inout  wire         t_sda,           // Open-drain serial data               | PIN_113
    //---------------------------------//------------------------------------------------
    // UART (via MAX3232)              // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         o_uart_txd,      // FPGA TX -> MAX3232 -> PC RX          | PIN_114
    input  wire         i_uart_rxd,      // PC TX -> MAX3232 -> FPGA RX          | PIN_115
    //---------------------------------//------------------------------------------------
    // PS/2 keyboard / mouse           // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire         i_ps_clock,      // PS/2 clock (open-drain, pulled up)   | PIN_119
    input  wire         i_ps_data,       // PS/2 data  (open-drain, pulled up)   | PIN_120
    //---------------------------------//------------------------------------------------
    // VGA (3-bit RGB, 8 colors)       // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         o_vga_hsync,     // Horizontal sync (active-low default) | PIN_101
    output wire         o_vga_vsync,     // Vertical sync   (active-low default) | PIN_103
    output wire         o_vga_r,         // Red                                  | PIN_106
    output wire         o_vga_g,         // Green                                | PIN_105
    output wire         o_vga_b,         // Blue                                 | PIN_104
    //---------------------------------//------------------------------------------------
    // 16x2 character LCD (HD44780)    // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         o_lcd_rw,        // Read(1) / Write(0)                   | PIN_138
    output wire         o_lcd_rs,        // Register select (1=data, 0=cmd)      | PIN_141
    output wire         o_lcd_en,        // Enable strobe                        | PIN_143
    output wire [ 7:0]  o_lcd_d,         // 8-bit parallel data                  | PIN_142/1/144/3/2/10/7/11
    //---------------------------------//------------------------------------------------
    // SDRAM (HY57V641620, 64 Mbit)    // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         o_sd_clk,        // SDRAM clock                          | PIN_43
    output wire         o_sd_cke,        // Clock enable                         | PIN_58
    output wire         o_sd_cs_n,       // Chip select (active-low)             | PIN_72
    output wire         o_sd_ras_n,      // Row address strobe (active-low)      | PIN_71
    output wire         o_sd_cas_n,      // Column address strobe (active-low)   | PIN_70
    output wire         o_sd_we_n,       // Write enable (active-low)            | PIN_69
    output wire         o_sd_ldqm,       // DQ0..7  mask                         | PIN_42
    output wire         o_sd_udqm,       // DQ8..15 mask                         | PIN_55
    output wire [ 1:0]  o_sd_bs,         // Bank select                          | PIN_73/74
    output wire [11:0]  o_sd_a,          // Row/column address                   | PIN_76/77/80/83/68/67/66/65/64/60/75/59
    inout  wire [15:0]  t_sd_dq          // 16-bit data bus                      | PIN_28/30/31/32/33/34/38/39/54/53/52/51/50/49/46/44
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg         r_cpu_clk_div = 1'b0;
    reg  [1:0]  r_rst_n_sync  = 2'b00;
    reg  [24:0] r_heartbeat   = 25'd0;

    wire        w_cpu_clk;
    wire        w_cpu_rstn;
    wire        w_periph_hsel;
    wire        w_i_bootrom_sel;
    wire        w_i_sdram_req;
    wire        w_d_sdram_req;
    wire        w_i_HREADY;
    wire        w_i_win;
    wire        w_d_win;
    wire [31:0] w_i_HRDATA_mux;
    wire [31:0] w_d_HRDATA_mux;
    wire        w_bridge_HREADY;
    wire [31:0] w_bridge_HRDATA;

    wire        w_apb_psel;
    wire        w_apb_penable;
    wire        w_apb_pwrite;
    wire [31:0] w_apb_paddr;
    wire [31:0] w_apb_pwdata;
    wire [31:0] w_apb_prdata;
    wire        w_apb_pready;
    wire        w_apb_pslverr;

    wire        w_cpu_i_HSEL;
    wire        w_cpu_d_HSEL;
    wire        w_cpu_i_HWRITE;
    wire        w_cpu_d_HWRITE;
    wire [ 1:0] w_cpu_i_HTRANS;
    wire [ 1:0] w_cpu_d_HTRANS;
    wire [ 2:0] w_cpu_i_HSIZE;
    wire [ 2:0] w_cpu_d_HSIZE;
    wire [ 3:0] w_cpu_i_HPROT;
    wire [ 3:0] w_cpu_d_HPROT;
    wire [31:0] w_cpu_i_HADDR;
    wire [31:0] w_cpu_d_HADDR;
    wire [31:0] w_cpu_i_HWDATA;
    wire [31:0] w_cpu_d_HWDATA;
    wire [31:0] w_cpu_i_HRDATA;
    wire [31:0] w_d_HRDATA;
    wire        w_d_HREADY;

    wire [ 7:0] w_cpu_6502_dat_i;
    wire [ 7:0] w_cpu_6502_dat_o;
    wire [15:0] w_cpu_6502_adr;
    wire        w_cpu_6502_rd_wr_n;
    wire        w_cpu_6502_sync;
    wire        w_cpu_6502_phi2_stopped;
    wire        w_cpu_6502_periph_hit;
    wire        w_cpu_6502_bootrom_sel;
    logic [ 7:0] w_cpu_6502_bootrom_data;
    wire [ 7:0] w_cpu_6502_dat_sdram;

    wire        w_sdram_cmd_ready;
    wire        w_sdram_rsp_valid;
    wire [15:0] w_sdram_rsp_rdata;
    wire        w_sdram_init_done;
    wire        w_sdram_busy;

    reg         r_sdram_cmd_valid = 1'b0;
    reg         r_sdram_cmd_write = 1'b0;
    reg  [23:0] r_sdram_cmd_addr  = 24'd0;
    reg  [15:0] r_sdram_cmd_wdata = 16'd0;
    reg  [1:0]  r_sdram_cmd_wstrb = 2'b11;

    reg         r_sdram_owner_is_i = 1'b0;
    reg         r_sdram_xact_write = 1'b0;
    reg  [ 2:0] r_sdram_xact_hsize = 3'b010;
    reg  [31:0] r_sdram_xact_addr  = 32'd0;
    reg  [31:0] r_sdram_xact_wdata = 32'd0;
    reg  [23:0] r_sdram_cmd0_addr  = 24'd0;
    reg  [23:0] r_sdram_cmd1_addr  = 24'd0;
    reg  [15:0] r_sdram_cmd0_wdata = 16'd0;
    reg  [15:0] r_sdram_cmd1_wdata = 16'd0;
    reg  [ 1:0] r_sdram_cmd0_wstrb = 2'b11;
    reg  [ 1:0] r_sdram_cmd1_wstrb = 2'b11;
    reg         r_sdram_cmd0_upper = 1'b0;
    reg         r_sdram_cmd1_upper = 1'b1;
    reg         r_sdram_need_cmd1  = 1'b1;
    reg  [31:0] r_sdram_read_accum = 32'd0;
    reg  [31:0] r_sdram_read_mask  = 32'hFFFF_FFFF;
    reg  [31:0] r_sdram_i_rdata    = 32'd0;
    reg  [31:0] r_sdram_d_rdata    = 32'd0;
    reg         r_sdram_done_i     = 1'b0;
    reg         r_sdram_done_d     = 1'b0;

    typedef enum logic [2:0] {
        ST_SDRAM_IDLE     = 3'd0,
        ST_SDRAM_ISSUE_LO = 3'd1,
        ST_SDRAM_WAIT_LO  = 3'd2,
        ST_SDRAM_ISSUE_HI = 3'd3,
        ST_SDRAM_WAIT_HI  = 3'd4
    } sdram_arb_state_t;

    sdram_arb_state_t r_sdram_state = ST_SDRAM_IDLE;

    wire [ 5:0] w_cpu_irq;
    wire [ 2:0] w_periph_irq;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Clock/reset generation and peripheral window select.
    assign w_cpu_clk     = r_cpu_clk_div;
    assign w_cpu_rstn    = r_rst_n_sync[1];

    // 6502 shim to legacy internal AHB-like buses.
    assign w_cpu_i_HSEL   = 1'b0;
    assign w_cpu_i_HWRITE = 1'b0;
    assign w_cpu_i_HTRANS = 2'b00;
    assign w_cpu_i_HSIZE  = 3'b000;
    assign w_cpu_i_HPROT  = 4'b0000;
    assign w_cpu_i_HADDR  = 32'd0;
    assign w_cpu_i_HWDATA = 32'd0;

    assign w_cpu_d_HSEL   = 1'b1;
    assign w_cpu_d_HWRITE = ~w_cpu_6502_rd_wr_n;
    assign w_cpu_d_HTRANS = 2'b10;
    assign w_cpu_d_HSIZE  = 3'b000;
    assign w_cpu_d_HPROT  = 4'b0011;
    assign w_cpu_6502_periph_hit = (w_cpu_6502_adr[15:9] == 7'h08);
    assign w_cpu_d_HADDR  = w_cpu_6502_periph_hit
                          ? {16'h1000, 7'd0, w_cpu_6502_adr[8:0]}
                          : {16'h0000, w_cpu_6502_adr};
    assign w_cpu_d_HWDATA = {4{w_cpu_6502_dat_o}};
    assign w_cpu_6502_dat_sdram = (w_cpu_6502_adr[1:0] == 2'b00) ? w_d_HRDATA[7:0]
                                 : (w_cpu_6502_adr[1:0] == 2'b01) ? w_d_HRDATA[15:8]
                                 : (w_cpu_6502_adr[1:0] == 2'b10) ? w_d_HRDATA[23:16]
                                 :                                   w_d_HRDATA[31:24];
    assign w_cpu_6502_dat_i = w_periph_hsel ? w_d_HRDATA[7:0] : w_cpu_6502_dat_sdram;

    assign w_cpu_6502_bootrom_sel = w_cpu_d_HSEL & (w_cpu_6502_adr[15:12] == 4'hF);
    assign w_periph_hsel = w_cpu_d_HSEL & w_cpu_6502_periph_hit;
    assign w_i_bootrom_sel = w_cpu_i_HSEL & (w_cpu_i_HADDR[31:12] == 20'h1FC00);
    assign w_i_sdram_req = w_cpu_i_HSEL & w_cpu_i_HTRANS[1] & ~w_i_bootrom_sel;
    assign w_d_sdram_req = w_cpu_d_HSEL & w_cpu_d_HTRANS[1] & ~w_periph_hsel & ~w_cpu_6502_bootrom_sel;

    always_comb begin : CPU_BOOT_ROM
        // EhBASIC IADTM boot ROM image ($F000-$FFFF)
        // Generated from sw/ehbasic/ehbasic_full.bin
        w_cpu_6502_bootrom_data = 8'hEA; // NOP fill (default)
        unique case (w_cpu_6502_adr)
            16'hFF80: w_cpu_6502_bootrom_data = 8'hD8;
            16'hFF81: w_cpu_6502_bootrom_data = 8'hA2;
            16'hFF82: w_cpu_6502_bootrom_data = 8'hFF;
            16'hFF83: w_cpu_6502_bootrom_data = 8'h9A;
            16'hFF84: w_cpu_6502_bootrom_data = 8'hA9;
            16'hFF85: w_cpu_6502_bootrom_data = 8'h01;
            16'hFF86: w_cpu_6502_bootrom_data = 8'h8D;
            16'hFF87: w_cpu_6502_bootrom_data = 8'h48;
            16'hFF88: w_cpu_6502_bootrom_data = 8'h10;
            16'hFF89: w_cpu_6502_bootrom_data = 8'hA0;
            16'hFF8A: w_cpu_6502_bootrom_data = 8'h1C;
            16'hFF8B: w_cpu_6502_bootrom_data = 8'hB9;
            16'hFF8C: w_cpu_6502_bootrom_data = 8'hD1;
            16'hFF8D: w_cpu_6502_bootrom_data = 8'hFF;
            16'hFF8E: w_cpu_6502_bootrom_data = 8'h99;
            16'hFF8F: w_cpu_6502_bootrom_data = 8'h04;
            16'hFF90: w_cpu_6502_bootrom_data = 8'h02;
            16'hFF91: w_cpu_6502_bootrom_data = 8'h88;
            16'hFF92: w_cpu_6502_bootrom_data = 8'hD0;
            16'hFF93: w_cpu_6502_bootrom_data = 8'hF7;
            16'hFF94: w_cpu_6502_bootrom_data = 8'hB9;
            16'hFF95: w_cpu_6502_bootrom_data = 8'hEE;
            16'hFF96: w_cpu_6502_bootrom_data = 8'hFF;
            16'hFF97: w_cpu_6502_bootrom_data = 8'hF0;
            16'hFF98: w_cpu_6502_bootrom_data = 8'h06;
            16'hFF99: w_cpu_6502_bootrom_data = 8'h20;
            16'hFF9A: w_cpu_6502_bootrom_data = 8'hED;
            16'hFF9B: w_cpu_6502_bootrom_data = 8'hE0;
            16'hFF9C: w_cpu_6502_bootrom_data = 8'hC8;
            16'hFF9D: w_cpu_6502_bootrom_data = 8'hD0;
            16'hFF9E: w_cpu_6502_bootrom_data = 8'hF5;
            16'hFF9F: w_cpu_6502_bootrom_data = 8'h20;
            16'hFFA1: w_cpu_6502_bootrom_data = 8'hE0;
            16'hFFA2: w_cpu_6502_bootrom_data = 8'h90;
            16'hFFA3: w_cpu_6502_bootrom_data = 8'hFB;
            16'hFFA4: w_cpu_6502_bootrom_data = 8'h29;
            16'hFFA5: w_cpu_6502_bootrom_data = 8'hDF;
            16'hFFA6: w_cpu_6502_bootrom_data = 8'hC9;
            16'hFFA7: w_cpu_6502_bootrom_data = 8'h57;
            16'hFFA8: w_cpu_6502_bootrom_data = 8'hF0;
            16'hFFA9: w_cpu_6502_bootrom_data = 8'h07;
            16'hFFAA: w_cpu_6502_bootrom_data = 8'hC9;
            16'hFFAB: w_cpu_6502_bootrom_data = 8'h43;
            16'hFFAC: w_cpu_6502_bootrom_data = 8'hD0;
            16'hFFAD: w_cpu_6502_bootrom_data = 8'hD2;
            16'hFFAE: w_cpu_6502_bootrom_data = 8'h4C;
            16'hFFAF: w_cpu_6502_bootrom_data = 8'h00;
            16'hFFB0: w_cpu_6502_bootrom_data = 8'hC0;
            16'hFFB1: w_cpu_6502_bootrom_data = 8'h4C;
            16'hFFB2: w_cpu_6502_bootrom_data = 8'h00;
            16'hFFB3: w_cpu_6502_bootrom_data = 8'h00;
            16'hFFB4: w_cpu_6502_bootrom_data = 8'h8D;
            16'hFFB5: w_cpu_6502_bootrom_data = 8'h80;
            16'hFFB6: w_cpu_6502_bootrom_data = 8'h10;
            16'hFFB7: w_cpu_6502_bootrom_data = 8'h60;
            16'hFFB8: w_cpu_6502_bootrom_data = 8'hAD;
            16'hFFB9: w_cpu_6502_bootrom_data = 8'h44;
            16'hFFBA: w_cpu_6502_bootrom_data = 8'h10;
            16'hFFBB: w_cpu_6502_bootrom_data = 8'h29;
            16'hFFBC: w_cpu_6502_bootrom_data = 8'h01;
            16'hFFBD: w_cpu_6502_bootrom_data = 8'hF0;
            16'hFFBE: w_cpu_6502_bootrom_data = 8'h05;
            16'hFFBF: w_cpu_6502_bootrom_data = 8'hAD;
            16'hFFC0: w_cpu_6502_bootrom_data = 8'h40;
            16'hFFC1: w_cpu_6502_bootrom_data = 8'h10;
            16'hFFC2: w_cpu_6502_bootrom_data = 8'h38;
            16'hFFC3: w_cpu_6502_bootrom_data = 8'h60;
            16'hFFC4: w_cpu_6502_bootrom_data = 8'hAD;
            16'hFFC5: w_cpu_6502_bootrom_data = 8'h8C;
            16'hFFC6: w_cpu_6502_bootrom_data = 8'h10;
            16'hFFC7: w_cpu_6502_bootrom_data = 8'h29;
            16'hFFC8: w_cpu_6502_bootrom_data = 8'h01;
            16'hFFC9: w_cpu_6502_bootrom_data = 8'hF0;
            16'hFFCA: w_cpu_6502_bootrom_data = 8'h05;
            16'hFFCB: w_cpu_6502_bootrom_data = 8'hAD;
            16'hFFCC: w_cpu_6502_bootrom_data = 8'h90;
            16'hFFCD: w_cpu_6502_bootrom_data = 8'h10;
            16'hFFCE: w_cpu_6502_bootrom_data = 8'h38;
            16'hFFCF: w_cpu_6502_bootrom_data = 8'h60;
            16'hFFD0: w_cpu_6502_bootrom_data = 8'h18;
            16'hFFD1: w_cpu_6502_bootrom_data = 8'h60;
            16'hFFD2: w_cpu_6502_bootrom_data = 8'hB8;
            16'hFFD3: w_cpu_6502_bootrom_data = 8'hFF;
            16'hFFD4: w_cpu_6502_bootrom_data = 8'hB4;
            16'hFFD5: w_cpu_6502_bootrom_data = 8'hFF;
            16'hFFD6: w_cpu_6502_bootrom_data = 8'hD0;
            16'hFFD7: w_cpu_6502_bootrom_data = 8'hFF;
            16'hFFD8: w_cpu_6502_bootrom_data = 8'hD0;
            16'hFFD9: w_cpu_6502_bootrom_data = 8'hFF;
            16'hFFDA: w_cpu_6502_bootrom_data = 8'h48;
            16'hFFDB: w_cpu_6502_bootrom_data = 8'hA5;
            16'hFFDC: w_cpu_6502_bootrom_data = 8'hDF;
            16'hFFDD: w_cpu_6502_bootrom_data = 8'h4A;
            16'hFFDE: w_cpu_6502_bootrom_data = 8'h05;
            16'hFFDF: w_cpu_6502_bootrom_data = 8'hDF;
            16'hFFE0: w_cpu_6502_bootrom_data = 8'h85;
            16'hFFE1: w_cpu_6502_bootrom_data = 8'hDF;
            16'hFFE2: w_cpu_6502_bootrom_data = 8'h68;
            16'hFFE3: w_cpu_6502_bootrom_data = 8'h40;
            16'hFFE4: w_cpu_6502_bootrom_data = 8'h48;
            16'hFFE5: w_cpu_6502_bootrom_data = 8'hA5;
            16'hFFE6: w_cpu_6502_bootrom_data = 8'hDC;
            16'hFFE7: w_cpu_6502_bootrom_data = 8'h4A;
            16'hFFE8: w_cpu_6502_bootrom_data = 8'h05;
            16'hFFE9: w_cpu_6502_bootrom_data = 8'hDC;
            16'hFFEA: w_cpu_6502_bootrom_data = 8'h85;
            16'hFFEB: w_cpu_6502_bootrom_data = 8'hDC;
            16'hFFEC: w_cpu_6502_bootrom_data = 8'h68;
            16'hFFED: w_cpu_6502_bootrom_data = 8'h40;
            16'hFFEE: w_cpu_6502_bootrom_data = 8'h0D;
            16'hFFEF: w_cpu_6502_bootrom_data = 8'h0A;
            16'hFFF0: w_cpu_6502_bootrom_data = 8'h49;
            16'hFFF1: w_cpu_6502_bootrom_data = 8'h41;
            16'hFFF2: w_cpu_6502_bootrom_data = 8'h44;
            16'hFFF3: w_cpu_6502_bootrom_data = 8'h54;
            16'hFFF4: w_cpu_6502_bootrom_data = 8'h4D;
            16'hFFF5: w_cpu_6502_bootrom_data = 8'h20;
            16'hFFF6: w_cpu_6502_bootrom_data = 8'h45;
            16'hFFF7: w_cpu_6502_bootrom_data = 8'h68;
            16'hFFF8: w_cpu_6502_bootrom_data = 8'h42;
            16'hFFF9: w_cpu_6502_bootrom_data = 8'h41;
            16'hFFFA: w_cpu_6502_bootrom_data = 8'h17;
            16'hFFFB: w_cpu_6502_bootrom_data = 8'h02;
            16'hFFFC: w_cpu_6502_bootrom_data = 8'h80;
            16'hFFFD: w_cpu_6502_bootrom_data = 8'hFF;
            16'hFFFE: w_cpu_6502_bootrom_data = 8'h0D;
            16'hFFFF: w_cpu_6502_bootrom_data = 8'h02;
            default: begin
            end
        endcase
    end : CPU_BOOT_ROM

    assign w_i_HRDATA_mux = w_i_bootrom_sel ? w_cpu_i_HRDATA : r_sdram_i_rdata;
    assign w_d_HRDATA_mux = w_periph_hsel ? w_bridge_HRDATA
                         : w_cpu_6502_bootrom_sel ? {4{w_cpu_6502_bootrom_data}}
                         : r_sdram_d_rdata;

    assign w_i_win = w_i_sdram_req & (r_sdram_state == ST_SDRAM_IDLE);
    assign w_d_win = w_d_sdram_req & (r_sdram_state == ST_SDRAM_IDLE) & ~w_i_sdram_req;

    // d_ port HRDATA / HREADY mux: peripheral window -> bridge; else stub.
    assign w_d_HRDATA = w_d_HRDATA_mux;
    assign w_d_HREADY = w_periph_hsel ? w_bridge_HREADY
                                      : (~w_d_sdram_req ? 1'b1 : r_sdram_done_d);
    assign w_i_HREADY = w_i_bootrom_sel ? 1'b1
                                        : (~w_i_sdram_req ? 1'b1 : r_sdram_done_i);

    // CPU interrupt assembly: HW0=ps2, HW1=i2c0, HW2=i2c1, others=0.
    assign w_cpu_irq = {3'd0, w_periph_irq[2], w_periph_irq[1], w_periph_irq[0]};

    // LEDs are active-low and expose heartbeat/fetch/peripheral activity.
    assign o_leds[0] = ~r_heartbeat[24];
    assign o_leds[1] = ~w_cpu_6502_sync;
    assign o_leds[2] = ~w_cpu_6502_phi2_stopped;
    assign o_leds[3] = ~w_periph_hsel;

    // Safe tie-offs for peripherals still pending IP (see TODO list at top).
    assign o_beep    = 1'b0;

    assign o_lcd_rw  = 1'b1;
    assign o_lcd_rs  = 1'b0;
    assign o_lcd_en  = 1'b0;
    assign o_lcd_d   = 8'h00;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Divide the 50 MHz board clock to 25 MHz to keep timing margin on EP4CE6.
    always_ff @(posedge i_clk or negedge i_rstn) begin : CPU_CLK_DIVIDER
        if (!i_rstn) begin
            r_cpu_clk_div <= 1'b0;
        end
        else begin
            r_cpu_clk_div <= ~r_cpu_clk_div;
        end
    end : CPU_CLK_DIVIDER

    always_ff @(posedge w_cpu_clk or negedge i_rstn) begin : RESET_SYNCHRONIZER
        if (!i_rstn) begin
            r_rst_n_sync <= 2'b00;
        end
        else begin
            r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
        end
    end : RESET_SYNCHRONIZER

    // 50 MHz / 2^25 ~= 1.49 Hz on/off -> ~0.75 Hz visible blink.
    always_ff @(posedge w_cpu_clk or negedge w_cpu_rstn) begin : HEARTBEAT_COUNTER
        if (!w_cpu_rstn) begin
            r_heartbeat <= 25'd0;
        end
        else begin
            r_heartbeat <= r_heartbeat + 25'd1;
        end
    end : HEARTBEAT_COUNTER

    // Shared i_/d_ to SDRAM sequencer: HSIZE-aware byte/halfword/word transfers.
    always_ff @(posedge w_cpu_clk or negedge w_cpu_rstn) begin : SDRAM_ARB
        if (!w_cpu_rstn) begin
            r_sdram_state      <= ST_SDRAM_IDLE;
            r_sdram_cmd_valid  <= 1'b0;
            r_sdram_cmd_write  <= 1'b0;
            r_sdram_cmd_addr   <= 24'd0;
            r_sdram_cmd_wdata  <= 16'd0;
            r_sdram_cmd_wstrb  <= 2'b11;
            r_sdram_owner_is_i <= 1'b0;
            r_sdram_xact_write <= 1'b0;
            r_sdram_xact_hsize <= 3'b010;
            r_sdram_xact_addr  <= 32'd0;
            r_sdram_xact_wdata <= 32'd0;
            r_sdram_cmd0_addr  <= 24'd0;
            r_sdram_cmd1_addr  <= 24'd0;
            r_sdram_cmd0_wdata <= 16'd0;
            r_sdram_cmd1_wdata <= 16'd0;
            r_sdram_cmd0_wstrb <= 2'b11;
            r_sdram_cmd1_wstrb <= 2'b11;
            r_sdram_cmd0_upper <= 1'b0;
            r_sdram_cmd1_upper <= 1'b1;
            r_sdram_need_cmd1  <= 1'b1;
            r_sdram_read_accum <= 32'd0;
            r_sdram_read_mask  <= 32'hFFFF_FFFF;
            r_sdram_i_rdata    <= 32'd0;
            r_sdram_d_rdata    <= 32'd0;
            r_sdram_done_i     <= 1'b0;
            r_sdram_done_d     <= 1'b0;
        end
        else begin
            r_sdram_cmd_valid <= 1'b0;
            r_sdram_done_i    <= 1'b0;
            r_sdram_done_d    <= 1'b0;

            unique case (r_sdram_state)
                ST_SDRAM_IDLE: begin
                    if (w_i_win || w_d_win) begin
                        logic [31:0] v_addr;
                        logic [31:0] v_wdata;
                        logic [2:0]  v_hsize;
                        logic [23:0] v_word_base_half;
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
                        v_word_base_half = {v_addr[24:2], 1'b0};
                        v_byte_lane      = v_addr[1:0];
                        v_byte_data      = v_wdata[(8*v_byte_lane) +: 8];

                        // Defaults for 32-bit word transfer (2x16-bit SDRAM commands).
                        r_sdram_cmd0_addr  <= v_word_base_half;
                        r_sdram_cmd0_wdata <= v_wdata[15:0];
                        r_sdram_cmd0_wstrb <= 2'b11;
                        r_sdram_cmd0_upper <= 1'b0;
                        r_sdram_cmd1_addr  <= v_word_base_half + 24'd1;
                        r_sdram_cmd1_wdata <= v_wdata[31:16];
                        r_sdram_cmd1_wstrb <= 2'b11;
                        r_sdram_cmd1_upper <= 1'b1;
                        r_sdram_need_cmd1  <= 1'b1;

                        unique case (v_hsize)
                            3'b000: begin
                                // Byte access -> one SDRAM halfword command with lane strobes.
                                r_sdram_cmd0_addr  <= v_addr[24:1];
                                r_sdram_cmd0_wstrb <= v_addr[0] ? 2'b10 : 2'b01;
                                r_sdram_cmd0_wdata <= v_addr[0] ? {v_byte_data, 8'h00}
                                                               : {8'h00, v_byte_data};
                                r_sdram_cmd0_upper <= v_addr[1];
                                r_sdram_need_cmd1  <= 1'b0;
                                r_sdram_read_mask  <= (32'h0000_00FF << (8*v_byte_lane));
                            end

                            3'b001: begin
                                // Halfword access -> one SDRAM halfword command.
                                r_sdram_cmd0_addr  <= v_addr[24:1];
                                r_sdram_cmd0_wdata <= v_addr[1] ? v_wdata[31:16] : v_wdata[15:0];
                                r_sdram_cmd0_wstrb <= 2'b11;
                                r_sdram_cmd0_upper <= v_addr[1];
                                r_sdram_need_cmd1  <= 1'b0;
                                r_sdram_read_mask  <= v_addr[1] ? 32'hFFFF_0000 : 32'h0000_FFFF;
                            end

                            default: begin
                                // Word access (or larger encodings) -> two halfword commands.
                                r_sdram_read_mask  <= 32'hFFFF_FFFF;
                            end
                        endcase

                        r_sdram_state      <= ST_SDRAM_ISSUE_LO;
                    end
                end

                ST_SDRAM_ISSUE_LO: begin
                    if (w_sdram_cmd_ready) begin
                        r_sdram_cmd_valid <= 1'b1;
                        r_sdram_cmd_write <= r_sdram_xact_write;
                        r_sdram_cmd_addr  <= r_sdram_cmd0_addr;
                        r_sdram_cmd_wdata <= r_sdram_cmd0_wdata;
                        r_sdram_cmd_wstrb <= r_sdram_cmd0_wstrb;
                        r_sdram_state     <= ST_SDRAM_WAIT_LO;
                    end
                end

                ST_SDRAM_WAIT_LO: begin
                    if (w_sdram_rsp_valid) begin
                        if (!r_sdram_xact_write) begin
                            if (r_sdram_cmd0_upper)
                                r_sdram_read_accum[31:16] <= w_sdram_rsp_rdata;
                            else
                                r_sdram_read_accum[15:0] <= w_sdram_rsp_rdata;
                        end

                        if (r_sdram_need_cmd1) begin
                            r_sdram_state <= ST_SDRAM_ISSUE_HI;
                        end
                        else begin
                            logic [31:0] v_read_data;

                            v_read_data = 32'd0;
                            if (!r_sdram_xact_write) begin
                                if (r_sdram_cmd0_upper)
                                    v_read_data[31:16] = w_sdram_rsp_rdata;
                                else
                                    v_read_data[15:0]  = w_sdram_rsp_rdata;
                            end

                            if (!r_sdram_xact_write) begin
                                if (r_sdram_owner_is_i)
                                    r_sdram_i_rdata <= (v_read_data & r_sdram_read_mask);
                                else
                                    r_sdram_d_rdata <= (v_read_data & r_sdram_read_mask);
                            end

                            if (r_sdram_owner_is_i)
                                r_sdram_done_i <= 1'b1;
                            else
                                r_sdram_done_d <= 1'b1;

                            r_sdram_state <= ST_SDRAM_IDLE;
                        end
                    end
                end

                ST_SDRAM_ISSUE_HI: begin
                    if (w_sdram_cmd_ready) begin
                        r_sdram_cmd_valid <= 1'b1;
                        r_sdram_cmd_write <= r_sdram_xact_write;
                        r_sdram_cmd_addr  <= r_sdram_cmd1_addr;
                        r_sdram_cmd_wdata <= r_sdram_cmd1_wdata;
                        r_sdram_cmd_wstrb <= r_sdram_cmd1_wstrb;
                        r_sdram_state     <= ST_SDRAM_WAIT_HI;
                    end
                end

                ST_SDRAM_WAIT_HI: begin
                    if (w_sdram_rsp_valid) begin
                        if (!r_sdram_xact_write) begin
                            logic [31:0] v_read_data;

                            v_read_data = r_sdram_read_accum;
                            if (r_sdram_cmd1_upper)
                                v_read_data[31:16] = w_sdram_rsp_rdata;
                            else
                                v_read_data[15:0]  = w_sdram_rsp_rdata;

                            if (r_sdram_owner_is_i)
                                r_sdram_i_rdata <= (v_read_data & r_sdram_read_mask);
                            else
                                r_sdram_d_rdata <= (v_read_data & r_sdram_read_mask);
                        end

                        if (r_sdram_owner_is_i)
                            r_sdram_done_i <= 1'b1;
                        else
                            r_sdram_done_d <= 1'b1;

                        r_sdram_state <= ST_SDRAM_IDLE;
                    end
                end

                default: begin
                    r_sdram_state <= ST_SDRAM_IDLE;
                end
            endcase
        end
    end : SDRAM_ARB

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // MOS 6502 CPU. The existing fabric path is adapted through a lightweight shim.
    mos_6502 #(
        .A ( 16 ),
        .D (  8 )
    ) u_cpu (
        .i_clk    ( w_cpu_clk          ),
        .i_rstn   ( w_cpu_rstn         ),
        .i_phi1   ( 1'b0               ),
        .i_m2_ext ( 1'b1               ),
        .i_irq_n  ( ~(|w_periph_irq)   ),
        .i_nmi_n  ( 1'b1               ),
        .i_ready_n( 1'b0               ),
        .i_so_n   ( 1'b1               ),
        .i_dat    ( w_cpu_6502_dat_i   ),
        .o_dat    ( w_cpu_6502_dat_o   ),
        .o_adr    ( w_cpu_6502_adr     ),
        .o_rd_wr_n( w_cpu_6502_rd_wr_n ),
        .o_sync   ( w_cpu_6502_sync    ),
        .o_phi2_stopped( w_cpu_6502_phi2_stopped )
    );

    boot_rom_ahb u_boot_rom (
        .i_addr  ( w_cpu_i_HADDR  ),
        .o_rdata ( w_cpu_i_HRDATA )
    );

    ahb_to_apb_bridge #(
        .ADDR_BITS (32),
        .DATA_BITS (32)
    ) u_d_bridge (
        .clk      ( w_cpu_clk       ),
        .rstn     ( w_cpu_rstn      ),
        .HSEL     ( w_periph_hsel   ),
        .HWRITE   ( w_cpu_d_HWRITE  ),
        .HTRANS   ( w_cpu_d_HTRANS  ),
        .HSIZE    ( w_cpu_d_HSIZE   ),
        .HADDR    ( w_cpu_d_HADDR   ),
        .HWDATA   ( w_cpu_d_HWDATA  ),
        .HRDATA   ( w_bridge_HRDATA ),
        .HREADY   ( w_bridge_HREADY ),
        .PSEL     ( w_apb_psel      ),
        .PENABLE  ( w_apb_penable   ),
        .PWRITE   ( w_apb_pwrite    ),
        .PADDR         ( w_apb_paddr     ),
        .PWDATA        ( w_apb_pwdata    ),
        .PRDATA        ( w_apb_prdata    ),
        .PREADY        ( w_apb_pready    ),
        .PSLVERR       ( w_apb_pslverr   ));

    apb_peripherals u_apb_peripherals
    (	//---------------------------------//--------------------------------------------
        // Global Signals                  // Size & Descriptions
	//---------------------------------//--------------------------------------------
        .i_clk         ( w_cpu_clk      ), // [ 1]
        .i_rstn        ( w_cpu_rstn     ), //
	//---------------------------------//--------------------------------------------
	// APB Slave Interface             //
	//---------------------------------//--------------------------------------------
        .i_apb_psel    ( w_apb_psel     ),
        .i_apb_penable ( w_apb_penable  ),
        .i_apb_pwrite  ( w_apb_pwrite   ),
        .i_apb_paddr   ( w_apb_paddr    ),
        .i_apb_pwdata  ( w_apb_pwdata   ),
        .o_apb_prdata  ( w_apb_prdata   ),
        .o_apb_pready  ( w_apb_pready   ),
        .o_apb_pslverr ( w_apb_pslverr  ),
        .i_ps2_clock   ( i_ps_clock       ),
        .i_ps2_data    ( i_ps_data        ),
        .i_uart_rxd    ( i_uart_rxd       ),
        .o_uart_txd    ( o_uart_txd       ),
        .t_i2c0_scl    ( t_i2c_scl        ),
        .t_i2c0_sda    ( t_i2c_sda        ),
        .t_i2c1_scl    ( t_scl            ),
        .t_i2c1_sda    ( t_sda            ),
        .o_vga_hsync   ( o_vga_hsync      ), 
        .o_vga_vsync   ( o_vga_vsync           ),
        .o_vga_r       ( o_vga_r               ),
        .o_vga_g       ( o_vga_g               ),
        .o_vga_b       ( o_vga_b               ),
        .o_sd_clk      ( o_sd_clk              ),
        .o_sd_cke      ( o_sd_cke              ),
        .o_sd_cs_n     ( o_sd_cs_n             ),
        .o_sd_ras_n    ( o_sd_ras_n            ),
        .o_sd_cas_n    ( o_sd_cas_n            ),
        .o_sd_we_n     ( o_sd_we_n             ),
        .o_sd_ldqm     ( o_sd_ldqm             ),
        .o_sd_udqm     ( o_sd_udqm             ),
        .o_sd_bs       ( o_sd_bs               ),
        .o_sd_a        ( o_sd_a                ),
        .io_sd_dq      ( t_sd_dq               ),
        .o_irq         ( w_periph_irq        ));

    seven_segment 
    #(	//--------------------------------------//---------------------------------------
        // Parameters                           // Descriptions
	//--------------------------------------//---------------------------------------
        .CLK_HZ        ( 25_000_000          ), //
        .REFRESH_HZ    ( 200                 )) //
    u_seven_segment                             //
    (   //--------------------------------------//---------------------------------------
        // Global Signals                       // Size & Descriptions
	//--------------------------------------//---------------------------------------
        .clk           ( w_cpu_clk           ), // [ 1]
        .rstn          ( w_cpu_rstn          ), // [ 1]
        .value         ( w_cpu_6502_adr      ), // [16]
        .dp            ( {4{r_heartbeat[24]}}), // [ 4]
        .dig           ( o_dig                 ), // 
        .seg           ( o_seg                 ));//

endmodule : fpga_top
`default_nettype wire
