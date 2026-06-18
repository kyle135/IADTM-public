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
//      Top-level wrapper for the rzrd EP4CE6 starter board, integrating a MOS 6502
//      core with on-chip RAM, a boot ROM, and the APB peripheral cluster.
//
//      Memory map (unified 6502 bus, 64 KB):
//          $0000 .. $3FFF   On-chip RAM (16 KB, true-dual-port block RAM)
//          $4000 .. $BDFF   Unmapped (reads $00 - room to grow / SDRAM later)
//          $BE00 .. $BFFF   APB peripheral window (512 B, 8 x 64 B slots)
//          $C000 .. $FFFF   Boot ROM (EhBASIC + SoC monitor, or smoke image)
//
//      Peripheral window slots ($BE00 base, 64 B each, decoded on APB paddr[8:6]):
//          $BE00  slot 0  apb_vga
//          $BE40  slot 1  apb_ps2_controller
//          $BE80  slot 2  apb_uart            <- EhBASIC console I/O lives here
//          $BEC0  slot 3  apb_i2c bus 0
//          $BF00  slot 4  apb_i2c bus 1
//          $BF40  slot 5  apb_sdram           <- SDRAM as an APB peripheral
//
//      Bus timing:
//        - CPU runs on w_cpu_clk = i_clk / 2 (25 MHz).
//        - On-chip RAM and ROM read ports are clocked at i_clk (50 MHz, 2x) so a
//          registered block-RAM read presents as same-cycle data to the core,
//          which consumes i_dat combinationally. RAM writes commit on w_cpu_clk
//          (one clean write per CPU cycle) via the RAM's second port.
//        - Peripheral (APB) accesses are multi-cycle: w_cpu_ready / i_ready_n
//          stalls the core until the bridge asserts HREADY (set WAITSTATE_EN=0
//          to disable if the core's wait-state path is not yet trusted).
//
//      History: replaces the earlier MIPS-skeleton scaffold. The dead instruction
//      port, the MIPS boot_rom_ahb, the unconnected SDRAM command/response arbiter,
//      and the inline $FF80 boot-ROM case block have all been removed.
//
//      Pinout: see syn/fpga_top.qsf (unchanged - port list is final).
//
//  Date:        2026-06-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module fpga_top
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer RAM_AW        = 13,        // On-chip RAM address width (14 => 16 KB)
    parameter integer ROM_AW        = 14,        // Boot ROM address width   (14 => 16 KB)
    parameter         ROM_INIT_FILE = "../sw/ehbasic/ehbasic_sdram.hex", // $readmemh ROM image (index 0 == $C000)
    parameter bit     WAITSTATE_EN  = 1'b1       // 1: stall CPU on peripheral access via i_ready_n
)  (
    //---------------------------------//------------------------------------------------
    // Clocks and reset                // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire        i_clk,          // 50 MHz on-board oscillator           | PIN_23
    input  wire        i_rstn,         // Active-low reset push-button         | PIN_25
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
    // Clock / reset generation
    //-----------------------------------------------------------------------------------
    reg         r_cpu_clk_div = 1'b0;
    reg  [1:0]  r_rst_n_sync  = 2'b00;
    reg  [24:0] r_heartbeat   = 25'd0;

    wire        w_cpu_clk;
    wire        w_cpu_rstn;

    //-----------------------------------------------------------------------------------
    // 6502 core bus
    //-----------------------------------------------------------------------------------
    wire [ 7:0] w_cpu_dat_i;          // read data to core
    wire [ 7:0] w_cpu_dat_o;          // write data from core
    wire [15:0] w_cpu_adr;            // address bus
    wire        w_cpu_rd_wr_n;        // 1 = read, 0 = write
    wire        w_cpu_sync;           // opcode-fetch strobe
    wire        w_cpu_phi2_stopped;   // wait-state indicator (placeholder in core)
    wire        w_cpu_ready;          // 1 = bus access complete this cycle
    wire        w_cpu_ready_n;        // -> core i_ready_n (1 = insert wait)

    //-----------------------------------------------------------------------------------
    // Address decode (unified bus)
    //-----------------------------------------------------------------------------------
    wire        w_ram_sel;            // $0000-$3FFF
    wire        w_periph_sel;         // $BE00-$BFFF
    wire        w_rom_sel;            // $C000-$FFFF
    wire [ 7:0] w_ram_rdata;          // RAM read data (registered, 2x clock)
    wire [ 7:0] w_rom_rdata;          // ROM read data (registered, 2x clock)

    //-----------------------------------------------------------------------------------
    // AHB-lite shim -> APB bridge -> peripheral cluster
    //-----------------------------------------------------------------------------------
    wire        w_d_HWRITE;
    wire [ 1:0] w_d_HTRANS;
    wire [ 2:0] w_d_HSIZE;
    wire [31:0] w_d_HADDR;
    wire [31:0] w_d_HWDATA;
    wire [31:0] w_bridge_HRDATA;
    wire        w_bridge_HREADY;

    wire        w_apb_psel;
    wire        w_apb_penable;
    wire        w_apb_pwrite;
    wire [31:0] w_apb_paddr;
    wire [31:0] w_apb_pwdata;
    wire [31:0] w_apb_prdata;
    wire        w_apb_pready;
    wire        w_apb_pslverr;

    wire [ 2:0] w_periph_irq;         // {i2c1, i2c0, ps2}

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_cpu_clk  = r_cpu_clk_div;
    assign w_cpu_rstn = r_rst_n_sync[1];

    // Region decode off the 6502 address bus.
    assign w_ram_sel    = (w_cpu_adr[15:14] == 2'b00);   // $0000-$3FFF
    assign w_periph_sel = (w_cpu_adr[15: 9] == 7'h5F);   // $BE00-$BFFF
    assign w_rom_sel    = (w_cpu_adr[15:14] == 2'b11);   // $C000-$FFFF

    // AHB-lite shim driving the bridge for the peripheral window only. The APB
    // slot decode uses paddr[8:6] and per-slave paddr[5:0], so only the low 9
    // address bits matter - the window base ($BE00) is implicit in w_periph_sel.
    assign w_d_HWRITE = ~w_cpu_rd_wr_n;
    assign w_d_HTRANS = w_periph_sel ? 2'b10 : 2'b00;    // NONSEQ when accessing a slot
    assign w_d_HSIZE  = 3'b000;                          // byte
    assign w_d_HADDR  = {23'd0, w_cpu_adr[8:0]};
    assign w_d_HWDATA = {4{w_cpu_dat_o}};                // replicate byte across lanes

    // Read-data mux back to the core (byte lane 0 of the APB word for peripherals).
    assign w_cpu_dat_i = w_periph_sel ? w_bridge_HRDATA[7:0]
                       : w_rom_sel    ? w_rom_rdata
                       : w_ram_sel    ? w_ram_rdata
                       :                8'h00;

    // Wait-states: RAM/ROM are same-cycle (2x clock); peripherals stall until HREADY.
    assign w_cpu_ready   = w_periph_sel ? w_bridge_HREADY : 1'b1;
    assign w_cpu_ready_n = WAITSTATE_EN ? ~w_cpu_ready : 1'b0;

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

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // 50 MHz board clock divided to 25 MHz CPU clock.
    always_ff @(posedge i_clk or negedge i_rstn) begin : CPU_CLK_DIVIDER
        if (!i_rstn) r_cpu_clk_div <= 1'b0;
        else         r_cpu_clk_div <= ~r_cpu_clk_div;
    end : CPU_CLK_DIVIDER

    // Reset synchroniser in the CPU clock domain.
    always_ff @(posedge w_cpu_clk or negedge i_rstn) begin : RESET_SYNCHRONIZER
        if (!i_rstn) r_rst_n_sync <= 2'b00;
        else         r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
    end : RESET_SYNCHRONIZER

    // 25 MHz / 2^25 -> ~0.75 Hz visible blink on LED0.
    always_ff @(posedge w_cpu_clk or negedge w_cpu_rstn) begin : HEARTBEAT_COUNTER
        if (!w_cpu_rstn) r_heartbeat <= 25'd0;
        else             r_heartbeat <= r_heartbeat + 25'd1;
    end : HEARTBEAT_COUNTER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // MOS 6502 CPU core.
    mos_6502 #(
        .A ( 16 ),
        .D (  8 )
    ) u_cpu (
        .i_clk          ( w_cpu_clk          ),
        .i_rstn         ( w_cpu_rstn         ),
        .i_phi1         ( 1'b0               ),
        .i_m2_ext       ( 1'b1               ),
        .i_irq_n        ( ~(|w_periph_irq)   ),
        .i_nmi_n        ( 1'b1               ),
        .i_ready_n      ( w_cpu_ready_n      ),
        .i_so_n         ( 1'b1               ),
        .i_dat          ( w_cpu_dat_i        ),
        .o_dat          ( w_cpu_dat_o        ),
        .o_adr          ( w_cpu_adr          ),
        .o_rd_wr_n      ( w_cpu_rd_wr_n      ),
        .o_sync         ( w_cpu_sync         ),
        .o_phi2_stopped ( w_cpu_phi2_stopped )
    );

    // Boot ROM ($C000-$FFFF), read port at 2x clock.
    boot_rom #(
        .AW        ( ROM_AW        ),
        .INIT_FILE ( ROM_INIT_FILE )
    ) u_boot_rom (
        .i_clk  ( i_clk                 ),
        .i_adr  ( w_cpu_adr[ROM_AW-1:0] ),
        .o_dat  ( w_rom_rdata           )
    );

    // On-chip RAM ($0000-$3FFF): port A = CPU read @ i_clk (2x), port B = CPU write @ CPU clk.
    true_dual_port_memory #(
        .D ( 8           ),
        .N ( 1 << RAM_AW )
    ) u_ram (
        // Port A - read (2x clock, presents as same-cycle to the core)
        .i_aclk   ( i_clk                                ),
        .i_arstn  ( 1'b1                                 ),
        .i_aadr   ( w_cpu_adr[RAM_AW-1:0]                ),
        .i_aena   ( 1'b1                                 ),
        .i_awena  ( 1'b0                                 ),
        .i_awstrb ( 1'b0                                 ),
        .i_awdat  ( 8'h00                                ),
        .o_ardat  ( w_ram_rdata                          ),
        // Port B - write (CPU clock, one clean write per CPU cycle)
        .i_bclk   ( w_cpu_clk                            ),
        .i_brstn  ( 1'b1                                 ),
        .i_badr   ( w_cpu_adr[RAM_AW-1:0]                ),
        .i_bena   ( w_ram_sel & ~w_cpu_rd_wr_n           ),
        .i_bwena  ( 1'b1                                 ),
        .i_bwstrb ( 1'b1                                 ),
        .i_bwdat  ( w_cpu_dat_o                          ),
        .o_brdat  (                                      )
    );

    // AHB-lite -> APB bridge (peripheral window).
    ahb_to_apb_bridge #(
        .ADDR_BITS ( 32 ),
        .DATA_BITS ( 32 )
    ) u_d_bridge (
        .clk      ( w_cpu_clk       ),
        .rstn     ( w_cpu_rstn      ),
        .HSEL     ( w_periph_sel    ),
        .HWRITE   ( w_d_HWRITE      ),
        .HTRANS   ( w_d_HTRANS      ),
        .HSIZE    ( w_d_HSIZE       ),
        .HADDR    ( w_d_HADDR       ),
        .HWDATA   ( w_d_HWDATA      ),
        .HRDATA   ( w_bridge_HRDATA ),
        .HREADY   ( w_bridge_HREADY ),
        .PSEL     ( w_apb_psel      ),
        .PENABLE  ( w_apb_penable   ),
        .PWRITE   ( w_apb_pwrite    ),
        .PADDR    ( w_apb_paddr     ),
        .PWDATA   ( w_apb_pwdata    ),
        .PRDATA   ( w_apb_prdata    ),
        .PREADY   ( w_apb_pready    ),
        .PSLVERR  ( w_apb_pslverr   )
    );

    // APB peripheral cluster (VGA, PS/2, UART, dual I2C, SDRAM).
    apb_peripherals u_apb_peripherals (
        .i_clk         ( w_cpu_clk      ),
        .i_rstn        ( w_cpu_rstn     ),
        .i_apb_psel    ( w_apb_psel     ),
        .i_apb_penable ( w_apb_penable  ),
        .i_apb_pwrite  ( w_apb_pwrite   ),
        .i_apb_paddr   ( w_apb_paddr    ),
        .i_apb_pwdata  ( w_apb_pwdata   ),
        .o_apb_prdata  ( w_apb_prdata   ),
        .o_apb_pready  ( w_apb_pready   ),
        .o_apb_pslverr ( w_apb_pslverr  ),
        .i_ps2_clock   ( i_ps_clock     ),
        .i_ps2_data    ( i_ps_data      ),
        .i_uart_rxd    ( i_uart_rxd     ),
        .o_uart_txd    ( o_uart_txd     ),
        .t_i2c0_scl    ( t_i2c_scl      ),
        .t_i2c0_sda    ( t_i2c_sda      ),
        .t_i2c1_scl    ( t_scl          ),
        .t_i2c1_sda    ( t_sda          ),
        .o_vga_hsync   ( o_vga_hsync    ),
        .o_vga_vsync   ( o_vga_vsync    ),
        .o_vga_r       ( o_vga_r        ),
        .o_vga_g       ( o_vga_g        ),
        .o_vga_b       ( o_vga_b        ),
        .o_sd_clk      ( o_sd_clk       ),
        .o_sd_cke      ( o_sd_cke       ),
        .o_sd_cs_n     ( o_sd_cs_n      ),
        .o_sd_ras_n    ( o_sd_ras_n     ),
        .o_sd_cas_n    ( o_sd_cas_n     ),
        .o_sd_we_n     ( o_sd_we_n      ),
        .o_sd_ldqm     ( o_sd_ldqm      ),
        .o_sd_udqm     ( o_sd_udqm      ),
        .o_sd_bs       ( o_sd_bs        ),
        .o_sd_a        ( o_sd_a         ),
        .io_sd_dq      ( t_sd_dq        ),
        .o_irq         ( w_periph_irq   )
    );

    // 7-segment display shows the live 6502 address bus.
    seven_segment #(
        .CLK_HZ     ( 25_000_000          ),
        .REFRESH_HZ ( 200                 )
    ) u_seven_segment (
        .clk        ( w_cpu_clk           ),
        .rstn       ( w_cpu_rstn          ),
        .value      ( w_cpu_adr           ),
        .dp         ( {4{r_heartbeat[24]}}),
        .dig        ( o_dig               ),
        .seg        ( o_seg               )
    );

    //-----------------------------------------------------------------------------------
    // Unused inputs (kept for the fixed board pinout)
    //-----------------------------------------------------------------------------------
    wire w_unused = &{1'b0, i_ckey, i_ir, w_apb_pslverr, w_cpu_ready};

endmodule : fpga_top
`default_nettype wire
