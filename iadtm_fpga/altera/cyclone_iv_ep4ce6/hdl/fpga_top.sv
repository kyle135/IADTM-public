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
//      complex (CP0 + CP1/FPU + MMU/TLB). The intent here is compile-clean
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
//        - mips32_1 single-core instance - i_ port tied off (HRDATA=0,
//          HREADY=1); d_ port shared between (a) the peripheral subsystem
//          via ahb_to_apb_bridge for HADDR[31:16]==0x1000, and (b) a
//          tie-off stub for everything else (TODO: SDRAM controller).
//        - Bridge feeds a 4-way APB slot decode for the peripheral
//          window (0x1000_0000..0x1000_00FF).
//
//      Peripheral window map (64-byte slots, on d_ port):
//          0x1000_0000 .. 0x1000_003F   apb_vga            (slot 0)
//          0x1000_0040 .. 0x1000_007F   apb_ps2_controller (slot 1)
//          0x1000_0080 .. 0x1000_00BF   apb_uart           (slot 2)
//          0x1000_00C0 .. 0x1000_00FF   apb_i2c bus 0      (slot 3)
//          0x1000_0100 .. 0x1000_013F   apb_i2c bus 1      (slot 4)
//
//      Still TODO:
//        - PLL megafunction (cpu currently runs from raw 50 MHz pin).
//        - Boot ROM on i_ port; SDRAM controller for the non-peripheral
//          part of the d_ port address space.
//        - 5 new IP units (ps2, ir, buzzer, sdram, lcd1602).
//        - top_tb.sv rewrite.
//
//  Date:        2026-06-03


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
    // Local nets
    //-----------------------------------------------------------------------------------
    reg         r_cpu_clk_div = 1'b0;
    reg  [1:0]  r_rst_n_sync  = 2'b00;
    reg  [24:0] r_heartbeat   = 25'd0;

    wire        w_cpu_clk;
    wire        w_cpu_rstn;
    wire        w_periph_hsel;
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

    wire [ 5:0] w_cpu_irq;
    wire [ 2:0] w_periph_irq;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Clock/reset generation and peripheral window select.
    assign w_cpu_clk    = r_cpu_clk_div;
    assign w_cpu_rstn   = r_rst_n_sync[1];
    assign w_periph_hsel = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:16] == 16'h1000);

    // d_ port HRDATA / HREADY mux: peripheral window -> bridge; else stub.
    assign w_d_HRDATA = w_periph_hsel ? w_bridge_HRDATA : 32'd0;
    assign w_d_HREADY = w_periph_hsel ? w_bridge_HREADY : 1'b1;

    // CPU interrupt assembly: HW0=ps2, HW1=i2c0, HW2=i2c1, others=0.
    assign w_cpu_irq = {3'd0, w_periph_irq[2], w_periph_irq[1], w_periph_irq[0]};

    // LEDs are active-low and expose heartbeat/fetch/peripheral activity.
    assign leds[0] = ~r_heartbeat[24];
    assign leds[1] = ~w_cpu_i_HADDR[2];
    assign leds[2] = ~w_cpu_i_HADDR[3];
    assign leds[3] = ~w_periph_hsel;

    // Safe tie-offs for peripherals still pending IP (see TODO list at top).
    assign beep    = 1'b0;

    assign lcd_rw  = 1'b1;
    assign lcd_rs  = 1'b0;
    assign lcd_en  = 1'b0;
    assign lcd_d   = 8'h00;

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

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Divide the 50 MHz board clock to 25 MHz to keep timing margin on EP4CE6.
    always_ff @(posedge clk or negedge rst_n) begin : CPU_CLK_DIVIDER
        if (!rst_n) begin
            r_cpu_clk_div <= 1'b0;
        end
        else begin
            r_cpu_clk_div <= ~r_cpu_clk_div;
        end
    end : CPU_CLK_DIVIDER

    always_ff @(posedge w_cpu_clk or negedge rst_n) begin : RESET_SYNCHRONIZER
        if (!rst_n) begin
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

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // mips32_1 CPU (single core). i_ uses boot ROM; d_ uses APB bridge + stub.
    mips32_1 #(
        .A       ( 32 ),
        .D       ( 32 ),
        .CORE_ID ( 0  )
    ) u_cpu (
        .clk      ( w_cpu_clk      ),
        .rstn     ( w_cpu_rstn     ),
        .i_HSEL   ( w_cpu_i_HSEL   ),
        .i_HWRITE ( w_cpu_i_HWRITE ),
        .i_HTRANS ( w_cpu_i_HTRANS ),
        .i_HSIZE  ( w_cpu_i_HSIZE  ),
        .i_HPROT  ( w_cpu_i_HPROT  ),
        .i_HADDR  ( w_cpu_i_HADDR  ),
        .i_HWDATA ( w_cpu_i_HWDATA ),
        .i_HRDATA ( w_cpu_i_HRDATA ),
        .i_HREADY ( 1'b1           ),
        .d_HSEL   ( w_cpu_d_HSEL   ),
        .d_HWRITE ( w_cpu_d_HWRITE ),
        .d_HTRANS ( w_cpu_d_HTRANS ),
        .d_HSIZE  ( w_cpu_d_HSIZE  ),
        .d_HPROT  ( w_cpu_d_HPROT  ),
        .d_HADDR  ( w_cpu_d_HADDR  ),
        .d_HWDATA ( w_cpu_d_HWDATA ),
        .d_HRDATA ( w_d_HRDATA     ),
        .d_HREADY ( w_d_HREADY     ),
        .hw_irq   ( w_cpu_irq      )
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
        .PADDR    ( w_apb_paddr     ),
        .PWDATA   ( w_apb_pwdata    ),
        .PRDATA   ( w_apb_prdata    ),
        .PREADY   ( w_apb_pready    ),
        .PSLVERR  ( w_apb_pslverr   )
    );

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
        .i_ps2_clock   ( ps_clock       ),
        .i_ps2_data    ( ps_data        ),
        .i_uart_rxd    ( uart_rxd       ),
        .o_uart_txd    ( uart_txd       ),
        .t_i2c0_scl    ( i2c_scl        ),
        .t_i2c0_sda    ( i2c_sda        ),
        .t_i2c1_scl    ( scl            ),
        .t_i2c1_sda    ( sda            ),
        .o_vga_hsync   ( vga_hsync      ),
        .o_vga_vsync   ( vga_vsync      ),
        .o_vga_r       ( vga_r          ),
        .o_vga_g       ( vga_g          ),
        .o_vga_b       ( vga_b          ),
        .o_irq         ( w_periph_irq   )
    );

    // Show low fetch-address bits on the 7-segment display.
    seven_segment #(
        .CLK_HZ     ( 25_000_000          ),
        .REFRESH_HZ ( 200                 )
    ) u_seven_segment (
        .clk        ( w_cpu_clk           ),
        .rstn       ( w_cpu_rstn          ),
        .value      ( w_cpu_i_HADDR[17:2] ),
        .dp         ( 4'b0000             ),
        .dig        ( dig                 ),
        .seg        ( seg                 )
    );

endmodule : fpga_top
`default_nettype wire
