//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (kyle.gilsdorf@e-space.com)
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
//      ⚠ SIZE NOTE: This target does NOT physically fit a full mips32_1
//      complex (CP0 + CP1/FPU + MMU/TLB). The intent here is compile-clean
//      through the Quartus front-end so the design is portable to a larger
//      Cyclone IV E (EP4CE15/EP4CE22) or back to EP4CGX75 without rework.
//      Quartus place-and-route will fail on EP4CE6 — that is expected.
//
//      Pinout: see syn/fpga_top.qsf — derived from the board owner's
//      Pin Planner CSV + Heffernan reference (VGA pins).
//
//      Current state (scaffold):
//        - Full board port list and pin mapping is FINAL.
//        - Reset synchronizer is real.
//        - LED[0] heartbeat is real (proves alive without CPU).
//        - mips32_1x2 single-core instance is real; its AHB-Lite ports
//          are TIED OFF (HRDATA=0, HREADY=1) — CPU runs but every load
//          returns zero, every store is dropped.
//        - All peripheral outputs tied to safe defaults (SDRAM disabled,
//          LCD idle, VGA blank, 7-seg blank, buzzer silent).
//
//      To do (next sessions):
//        - PLL: replace clk passthrough with an Altera megafunction PLL.
//        - AHB-Lite to AXI4-Lite bridge under the CPU's p_ port.
//        - Address decoder + axim_gpio / axim_uart / axim_i2c x2 / axim_spi.
//        - VGA: instantiate display/vga/vga_controller, take MSB of 10-bit
//          RGB for the 3-bit board outputs.
//        - New IP units (each in iadtm_ip/units/): ps2_controller,
//          ir_decoder, buzzer_pwm, sdram_controller (HY57V641620),
//          lcd1602_controller, seven_segment_display (general 4-digit).
//        - boot_rom_ahb on the CPU's i_ port; SDRAM behind the d_ port.
//        - top_tb.sv: rewrite (currently has PCIe content from a different
//          board target).
//---------------------------------------------------------------------------------------
`default_nettype none
module fpga_top (
    //---------------------------------//------------------------------------------------
    // Clocks and reset                // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire         clk,           // 50 MHz on-board oscillator           | PIN_23
    input  wire         rst_n,         // Active-low reset push-button         | PIN_25

    //---------------------------------//------------------------------------------------
    // User LEDs (active-low)          // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire [ 3:0]  leds,          // 4x user LED (low = lit)              | PIN_87..84

    //---------------------------------//------------------------------------------------
    // Push-button keys (active-low)   // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire [ 3:0]  ckey,          // 4x push-button (low = pressed)       | PIN_88..91

    //---------------------------------//------------------------------------------------
    // 4-digit 7-segment display       // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire [ 3:0]  dig,           // Digit select (multiplex)             | PIN_133/135/136/137
    output wire [ 7:0]  seg,           // Segment cathodes a..g + dp           | PIN_128/121/125/129/132/126/124/127

    //---------------------------------//------------------------------------------------
    // Buzzer                          // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         beep,          // Piezo buzzer (toggle for tone)       | PIN_110

    //---------------------------------//------------------------------------------------
    // IR receiver                     // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire         ir,            // 38 kHz IR receiver active-low output | PIN_100

    //---------------------------------//------------------------------------------------
    // I2C bus 0 (main)                // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    inout  wire         i2c_scl,       // Open-drain serial clock              | PIN_99
    inout  wire         i2c_sda,       // Open-drain serial data               | PIN_98

    //---------------------------------//------------------------------------------------
    // I2C bus 1                       // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    inout  wire         scl,           // Open-drain serial clock              | PIN_112
    inout  wire         sda,           // Open-drain serial data               | PIN_113

    //---------------------------------//------------------------------------------------
    // UART (via MAX3232)              // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         uart_txd,      // FPGA TX -> MAX3232 -> PC RX          | PIN_114
    input  wire         uart_rxd,      // PC TX -> MAX3232 -> FPGA RX          | PIN_115

    //---------------------------------//------------------------------------------------
    // PS/2 keyboard / mouse           // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    input  wire         ps_clock,      // PS/2 clock (open-drain, pulled up)   | PIN_119
    input  wire         ps_data,       // PS/2 data  (open-drain, pulled up)   | PIN_120

    //---------------------------------//------------------------------------------------
    // VGA (3-bit RGB, 8 colors)       // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         vga_hsync,     // Horizontal sync (active-low default) | PIN_101
    output wire         vga_vsync,     // Vertical sync   (active-low default) | PIN_103
    output wire         vga_r,         // Red                                  | PIN_106
    output wire         vga_g,         // Green                                | PIN_105
    output wire         vga_b,         // Blue                                 | PIN_104

    //---------------------------------//------------------------------------------------
    // 16x2 character LCD (HD44780)    // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         lcd_rw,        // Read(1) / Write(0)                   | PIN_138
    output wire         lcd_rs,        // Register select (1=data, 0=cmd)      | PIN_141
    output wire         lcd_en,        // Enable strobe                        | PIN_143
    output wire [ 7:0]  lcd_d,         // 8-bit parallel data                  | PIN_142/1/144/3/2/10/7/11

    //---------------------------------//------------------------------------------------
    // SDRAM (HY57V641620, 64 Mbit)    // Description(s)                       | Pin
    //---------------------------------//------------------------------------------------
    output wire         sd_clk,        // SDRAM clock                          | PIN_43
    output wire         sd_cke,        // Clock enable                         | PIN_58
    output wire         sd_cs_n,       // Chip select (active-low)             | PIN_72
    output wire         sd_ras_n,      // Row address strobe (active-low)      | PIN_71
    output wire         sd_cas_n,      // Column address strobe (active-low)   | PIN_70
    output wire         sd_we_n,       // Write enable (active-low)            | PIN_69
    output wire         sd_ldqm,       // DQ0..7  mask                         | PIN_42
    output wire         sd_udqm,       // DQ8..15 mask                         | PIN_55
    output wire [ 1:0]  sd_bs,         // Bank select                          | PIN_73/74
    output wire [11:0]  sd_a,          // Row/column address                   | PIN_76/77/80/83/68/67/66/65/64/60/75/59
    inout  wire [15:0]  sd_dq          // 16-bit data bus                      | PIN_28/30/31/32/33/34/38/39/54/53/52/51/50/49/46/44
);

    //-----------------------------------------------------------------------------------
    // Clock / reset
    //-----------------------------------------------------------------------------------
    // TODO: replace clk passthrough with an Altera PLL megafunction. The on-board
    // 50 MHz oscillator drives the CPU directly for now.
    wire        w_cpu_clk = clk;

    // 2-FF reset synchronizer (releases synchronously into the cpu_clk domain).
    reg  [1:0]  r_rst_n_sync = 2'b00;
    always_ff @(posedge w_cpu_clk or negedge rst_n)
        if (!rst_n) r_rst_n_sync <= 2'b00;
        else        r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};

    wire        w_cpu_rstn = r_rst_n_sync[1];

    //-----------------------------------------------------------------------------------
    // Heartbeat — proves the board is alive without depending on CPU/IP
    //-----------------------------------------------------------------------------------
    // 50 MHz / 2^25 ≈ 1.49 Hz on/off → ~0.75 Hz visible blink.
    reg  [24:0] r_heartbeat = 25'd0;
    always_ff @(posedge w_cpu_clk or negedge w_cpu_rstn)
        if (!w_cpu_rstn) r_heartbeat <= 25'd0;
        else             r_heartbeat <= r_heartbeat + 25'd1;

    //-----------------------------------------------------------------------------------
    // mips32_1x2 (NUM_CORES=1) — AHB-Lite I-bus, D-bus, P-bus all TIED OFF
    //-----------------------------------------------------------------------------------
    // The CPU is instantiated so synthesis sees the whole complex (the entire
    // point of "compile-clean for size" on this board). All three AHB ports
    // return HRDATA=0 and HREADY=1 — the core runs but every load returns
    // zero. Replace these tie-offs with a real I-bus boot ROM, D-bus SDRAM,
    // and P-bus peripheral subsystem in subsequent passes.
    /* verilator lint_off PINCONNECTEMPTY */
    wire        w_cpu_i_HSEL,   w_cpu_d_HSEL,   w_cpu_p_HSEL;
    wire        w_cpu_i_HWRITE, w_cpu_d_HWRITE, w_cpu_p_HWRITE;
    wire [ 1:0] w_cpu_i_HTRANS, w_cpu_d_HTRANS, w_cpu_p_HTRANS;
    wire [ 2:0] w_cpu_i_HSIZE,  w_cpu_d_HSIZE,  w_cpu_p_HSIZE;
    wire [ 3:0] w_cpu_i_HPROT;
    wire [31:0] w_cpu_i_HADDR,  w_cpu_d_HADDR,  w_cpu_p_HADDR;
    wire [31:0] w_cpu_i_HWDATA, w_cpu_d_HWDATA, w_cpu_p_HWDATA;

    mips32_1x2 #(
        .NUM_CORES ( 1  ),
        .A         ( 32 ),
        .D         ( 32 ),
        .O         ( 5  )
    ) u_cpu (
        .cpu_clk  ( w_cpu_clk      ),
        .cpu_rstn ( w_cpu_rstn     ),
        // Instruction AHB-Lite
        .i_HSEL   ( w_cpu_i_HSEL   ),
        .i_HWRITE ( w_cpu_i_HWRITE ),
        .i_HTRANS ( w_cpu_i_HTRANS ),
        .i_HSIZE  ( w_cpu_i_HSIZE  ),
        .i_HPROT  ( w_cpu_i_HPROT  ),
        .i_HADDR  ( w_cpu_i_HADDR  ),
        .i_HWDATA ( w_cpu_i_HWDATA ),
        .i_HRDATA ( 32'd0          ),  // TODO: boot_rom_ahb + SDRAM mux
        .i_HREADY ( 1'b1           ),
        // Data AHB-Lite
        .d_HSEL   ( w_cpu_d_HSEL   ),
        .d_HWRITE ( w_cpu_d_HWRITE ),
        .d_HTRANS ( w_cpu_d_HTRANS ),
        .d_HSIZE  ( w_cpu_d_HSIZE  ),
        .d_HADDR  ( w_cpu_d_HADDR  ),
        .d_HWDATA ( w_cpu_d_HWDATA ),
        .d_HRDATA ( 32'd0          ),  // TODO: SDRAM controller
        .d_HREADY ( 1'b1           ),
        // Peripheral AHB-Lite
        .p_HSEL   ( w_cpu_p_HSEL   ),
        .p_HWRITE ( w_cpu_p_HWRITE ),
        .p_HTRANS ( w_cpu_p_HTRANS ),
        .p_HSIZE  ( w_cpu_p_HSIZE  ),
        .p_HADDR  ( w_cpu_p_HADDR  ),
        .p_HWDATA ( w_cpu_p_HWDATA ),
        .p_HRDATA ( 32'd0          ),  // TODO: AHB-to-AXI4-Lite bridge + axim_*
        .p_HREADY ( 1'b1           ),
        // Interrupts
        .hw_irq   ( 6'd0           )   // TODO: uart_irq, timer_irq, etc.
    );
    /* verilator lint_on PINCONNECTEMPTY */

    //-----------------------------------------------------------------------------------
    // LEDs — active-low. LED[0] = heartbeat; LED[3:1] = TODO (driven by GPIO later)
    //-----------------------------------------------------------------------------------
    assign leds[0]   = ~r_heartbeat[24];  // ~0.75 Hz blink
    assign leds[3:1] = 3'b111;            // active-low: off until GPIO drives them

    //-----------------------------------------------------------------------------------
    // Safe tie-offs for all other peripherals (replace with real IP in later passes)
    //-----------------------------------------------------------------------------------
    // 7-segment — all digits off (active-low digit select), all segments off
    // TODO: instantiate seven_segment_display (new general 4-digit driver)
    assign dig = 4'b1111;
    assign seg = 8'h00;

    // Buzzer — silent
    // TODO: instantiate buzzer_pwm
    assign beep = 1'b0;

    // I2C buses — both released (open-drain high-Z lets pull-ups idle the lines)
    // TODO: instantiate axim_i2c x2 behind AHB-to-AXI bridge
    assign i2c_scl = 1'bz;
    assign i2c_sda = 1'bz;
    assign scl     = 1'bz;
    assign sda     = 1'bz;

    // UART — TX idles high (RS-232 mark); RX is an input
    // TODO: instantiate axim_uart behind AHB-to-AXI bridge
    assign uart_txd = 1'b1;

    // VGA — blank screen (active-low sync pulses idle high; RGB at 0)
    // TODO: instantiate display/vga/vga_controller and drive 1-bit RGB from MSBs
    assign vga_hsync = 1'b1;
    assign vga_vsync = 1'b1;
    assign vga_r     = 1'b0;
    assign vga_g     = 1'b0;
    assign vga_b     = 1'b0;

    // LCD — disabled (E low, RW=1 read-mode so we never drive D[7:0] toward the panel)
    // TODO: instantiate lcd1602_controller
    assign lcd_rw = 1'b1;
    assign lcd_rs = 1'b0;
    assign lcd_en = 1'b0;
    assign lcd_d  = 8'h00;

    // SDRAM — held in disable/standby (CKE low keeps device idle; all commands NOP)
    // TODO: instantiate sdram_controller (HY57V641620: 4M x 16 x 4 banks)
    assign sd_clk   = 1'b0;
    assign sd_cke   = 1'b0;
    assign sd_cs_n  = 1'b1;
    assign sd_ras_n = 1'b1;
    assign sd_cas_n = 1'b1;
    assign sd_we_n  = 1'b1;
    assign sd_ldqm  = 1'b1;
    assign sd_udqm  = 1'b1;
    assign sd_bs    = 2'd0;
    assign sd_a     = 12'd0;
    assign sd_dq    = 16'hzzzz;

endmodule
`default_nettype wire
