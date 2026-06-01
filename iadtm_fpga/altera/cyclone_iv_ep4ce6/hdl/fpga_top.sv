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
//      Current state:
//        - Port list and pin mapping FINAL.
//        - Reset synchronizer real; LED[0] heartbeat real.
//        - mips32_1 single-core instance — i_ port tied off (HRDATA=0,
//          HREADY=1); d_ port shared between (a) the peripheral subsystem
//          via ahb_to_axim bridge for HADDR[31:16]==0x1000, and (b) a
//          tie-off stub for everything else (TODO: SDRAM controller).
//        - Bridge feeds a 4-way AXI4-Lite demux for the peripheral
//          window (0x1000_0000..0x1000_00FF).
//
//      Peripheral window map (Arria 10 style, 64-byte slots, on d_ port):
//          0x1000_0000 .. 0x1000_003F   axim_gpio       (slave 0)
//          0x1000_0040 .. 0x1000_007F   axim_uart       (slave 1)
//          0x1000_0080 .. 0x1000_00BF   axim_i2c bus 0  (slave 2, main)
//          0x1000_00C0 .. 0x1000_00FF   axim_i2c bus 1  (slave 3)
//
//      Still TODO:
//        - PLL megafunction (cpu currently runs from raw 50 MHz pin).
//        - Boot ROM on i_ port; SDRAM controller for the non-peripheral
//          part of the d_ port address space.
//        - 5 new IP units (ps2, ir, buzzer, sdram, lcd1602).
//        - top_tb.sv rewrite.
//
// ┴┬
//        5.0V 3.3V 11   7    2    144  142
//         ●
//         │    │    │    │    │    │    │
//     ┌───┴────┴────┴────┴────┴────┴────┴────┴────┴────┴─┐
//     │   ■    ■     ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■
//  P1 │   ■    ■     ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ 
//     └────────────┘
//             ●
//       ├─●────────●  A3  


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

    //=================================================================================
    // Clock / reset
    //=================================================================================
    // Divide the 50 MHz board clock down to 25 MHz to give the retained CPU
    // design realistic timing margin on EP4CE6 without introducing a PLL.
    reg         r_cpu_clk_div = 1'b0;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) r_cpu_clk_div <= 1'b0;
        else        r_cpu_clk_div <= ~r_cpu_clk_div;
    wire        w_cpu_clk = r_cpu_clk_div;

    reg  [1:0]  r_rst_n_sync = 2'b00;
    always_ff @(posedge w_cpu_clk or negedge rst_n)
        if (!rst_n) r_rst_n_sync <= 2'b00;
        else        r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
    wire        w_cpu_rstn = r_rst_n_sync[1];

    //=================================================================================
    // Heartbeat — proves the board is alive without depending on CPU/IP
    //=================================================================================
    // 50 MHz / 2^25 ≈ 1.49 Hz on/off → ~0.75 Hz visible blink.
    reg  [24:0] r_heartbeat = 25'd0;
    always_ff @(posedge w_cpu_clk or negedge w_cpu_rstn)
        if (!w_cpu_rstn) r_heartbeat <= 25'd0;
        else             r_heartbeat <= r_heartbeat + 25'd1;

    //=================================================================================
    // mips32_1 CPU (single core) — i_ tied off; d_ shared between SDRAM tie-off
    //                              and the peripheral subsystem via address decode.
    //=================================================================================
    wire        w_cpu_i_HSEL,   w_cpu_d_HSEL;
    wire        w_cpu_i_HWRITE, w_cpu_d_HWRITE;
    wire [ 1:0] w_cpu_i_HTRANS, w_cpu_d_HTRANS;
    wire [ 2:0] w_cpu_i_HSIZE,  w_cpu_d_HSIZE;
    wire [ 3:0] w_cpu_i_HPROT,  w_cpu_d_HPROT;
    wire [31:0] w_cpu_i_HADDR,  w_cpu_d_HADDR;
    wire [31:0] w_cpu_i_HWDATA, w_cpu_d_HWDATA;
    wire [31:0] w_cpu_i_HRDATA;
    wire [31:0] w_d_HRDATA;     // driven by mux below
    wire        w_d_HREADY;     // driven by mux below

    wire [ 5:0] w_cpu_irq;      // assembled below from peripheral IRQs

    mips32_1 #(
        .A       ( 32 ),
        .D       ( 32 ),
        .CORE_ID ( 0  )
    ) u_cpu (
        .clk      ( w_cpu_clk      ),
        .rstn     ( w_cpu_rstn     ),
        // Instruction AHB-Lite
        .i_HSEL   ( w_cpu_i_HSEL   ),
        .i_HWRITE ( w_cpu_i_HWRITE ),
        .i_HTRANS ( w_cpu_i_HTRANS ),
        .i_HSIZE  ( w_cpu_i_HSIZE  ),
        .i_HPROT  ( w_cpu_i_HPROT  ),
        .i_HADDR  ( w_cpu_i_HADDR  ),
        .i_HWDATA ( w_cpu_i_HWDATA ),
        .i_HRDATA ( w_cpu_i_HRDATA ),
        .i_HREADY ( 1'b1           ),
        // Data AHB-Lite (peripherals + SDRAM stub via d_HRDATA/d_HREADY mux below)
        .d_HSEL   ( w_cpu_d_HSEL   ),
        .d_HWRITE ( w_cpu_d_HWRITE ),
        .d_HTRANS ( w_cpu_d_HTRANS ),
        .d_HSIZE  ( w_cpu_d_HSIZE  ),
        .d_HPROT  ( w_cpu_d_HPROT  ),
        .d_HADDR  ( w_cpu_d_HADDR  ),
        .d_HWDATA ( w_cpu_d_HWDATA ),
        .d_HRDATA ( w_d_HRDATA     ),
        .d_HREADY ( w_d_HREADY     ),
        // Interrupts
        .hw_irq   ( w_cpu_irq      )
    );

    boot_rom_ahb u_boot_rom (
        .i_addr  ( w_cpu_i_HADDR  ),
        .o_rdata ( w_cpu_i_HRDATA )
    );

    //=================================================================================
    // AHB-Lite -> AXI4-Lite bridge under CPU's d_ port (peripheral window only)
    //=================================================================================
    // Peripheral window decode: 0x1000_xxxx (64 KB window, Arria 10 style).
    // Out-of-window d_ accesses (e.g. data RAM / SDRAM) get a "drop on the floor"
    // response below (HRDATA=0, HREADY=1) — TODO replace with real SDRAM controller.
    wire w_periph_hsel = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:16] == 16'h1000);
    wire w_bridge_HREADY;
    wire [31:0] w_bridge_HRDATA;

    // d_ port HRDATA / HREADY mux: peripheral window -> bridge; else stub.
    assign w_d_HRDATA = w_periph_hsel ? w_bridge_HRDATA : 32'd0;
    assign w_d_HREADY = w_periph_hsel ? w_bridge_HREADY : 1'b1;

    // Bridge -> 4-way AXI demux
    wire        w_axi_awvalid, w_axi_awready;
    wire [31:0] w_axi_awaddr;
    wire        w_axi_wvalid,  w_axi_wready;
    wire [31:0] w_axi_wdata;
    wire [ 3:0] w_axi_wstrb;
    wire        w_axi_bvalid,  w_axi_bready;
    wire [ 1:0] w_axi_bresp;
    wire        w_axi_arvalid, w_axi_arready;
    wire [31:0] w_axi_araddr;
    wire        w_axi_rvalid,  w_axi_rready;
    wire [31:0] w_axi_rdata;
    wire [ 1:0] w_axi_rresp;

    ahb_to_axim #( .A(32), .D(32) ) u_d_bridge (
        .clk           ( w_cpu_clk      ),
        .rstn          ( w_cpu_rstn     ),
        .HSEL          ( w_periph_hsel  ),
        .HWRITE        ( w_cpu_d_HWRITE ),
        .HTRANS        ( w_cpu_d_HTRANS ),
        .HSIZE         ( w_cpu_d_HSIZE  ),
        .HADDR         ( w_cpu_d_HADDR  ),
        .HWDATA        ( w_cpu_d_HWDATA ),
        .HRDATA        ( w_bridge_HRDATA),
        .HREADY        ( w_bridge_HREADY),
        .m_axi_awvalid ( w_axi_awvalid  ),
        .m_axi_awready ( w_axi_awready  ),
        .m_axi_awaddr  ( w_axi_awaddr   ),
        .m_axi_wvalid  ( w_axi_wvalid   ),
        .m_axi_wready  ( w_axi_wready   ),
        .m_axi_wdata   ( w_axi_wdata    ),
        .m_axi_wstrb   ( w_axi_wstrb    ),
        .m_axi_bvalid  ( w_axi_bvalid   ),
        .m_axi_bready  ( w_axi_bready   ),
        .m_axi_bresp   ( w_axi_bresp    ),
        .m_axi_arvalid ( w_axi_arvalid  ),
        .m_axi_arready ( w_axi_arready  ),
        .m_axi_araddr  ( w_axi_araddr   ),
        .m_axi_rvalid  ( w_axi_rvalid   ),
        .m_axi_rready  ( w_axi_rready   ),
        .m_axi_rdata   ( w_axi_rdata    ),
        .m_axi_rresp   ( w_axi_rresp    )
    );

    //=================================================================================
    // 4-way AXI4-Lite demux at peripheral window
    //   slot 0 (0x00) = axim_gpio       (LEDs + ckey)
    //   slot 1 (0x40) = axim_uart       (uart_txd / uart_rxd via MAX3232)
    //   slot 2 (0x80) = axim_i2c bus 0  (main, i2c_scl/i2c_sda)
    //   slot 3 (0xC0) = axim_i2c bus 1  (scl/sda)
    // Slave select from HADDR[7:6] (bridge holds addr stable through the txn).
    //=================================================================================
    wire [1:0] w_slv_idx = w_axi_awaddr[7:6];
    wire [3:0] w_slv_sel = { w_slv_idx == 2'd3,
                              w_slv_idx == 2'd2,
                              w_slv_idx == 2'd1,
                              w_slv_idx == 2'd0 };

    // Per-slave AXI fanin/out wires
    wire [3:0] w_s_awvalid, w_s_wvalid, w_s_arvalid;
    wire [3:0] w_s_awready, w_s_wready, w_s_arready;
    wire [3:0] w_s_bvalid,  w_s_rvalid;
    wire [3:0] w_s_bready,  w_s_rready;
    wire [1:0] w_s_bresp [3:0];
    wire [1:0] w_s_rresp [3:0];
    wire [31:0] w_s_rdata [3:0];

    // Fanout: VALID + READY gated by slave select
    assign w_s_awvalid = {4{w_axi_awvalid}} & w_slv_sel;
    assign w_s_wvalid  = {4{w_axi_wvalid }} & w_slv_sel;
    assign w_s_arvalid = {4{w_axi_arvalid}} & w_slv_sel;
    assign w_s_bready  = {4{w_axi_bready }} & w_slv_sel;
    assign w_s_rready  = {4{w_axi_rready }} & w_slv_sel;

    // Mux back to bridge: only the selected slave's response matters (others zero)
    assign w_axi_awready = |(w_s_awready & w_slv_sel);
    assign w_axi_wready  = |(w_s_wready  & w_slv_sel);
    assign w_axi_arready = |(w_s_arready & w_slv_sel);
    assign w_axi_bvalid  = |(w_s_bvalid  & w_slv_sel);
    assign w_axi_rvalid  = |(w_s_rvalid  & w_slv_sel);
    assign w_axi_bresp   = w_s_bresp[w_slv_idx];
    assign w_axi_rdata   = w_s_rdata[w_slv_idx];
    assign w_axi_rresp   = w_s_rresp[w_slv_idx];

    //=================================================================================
    // SLAVE 0 — axim_gpio (LEDs[3:0] + ckey[3:0])
    //   GPIO pin layout:
    //     gpio_out[3:0] -> LEDs[3:0] (active-low at pad; XOR-inverted below)
    //     gpio_in [7:4] <- ckey[3:0] (active-low at pad; raw — software inverts)
    //   Software must program OUTPUT_ENABLE[3:0] = 1 to enable LED drive.
    //=================================================================================
    wire [7:0] w_gpio_out;
    wire [7:0] w_gpio_oe;
    wire [7:0] w_gpio_in = { ckey, 4'd0 };

    axim_gpio #(
        .N          ( 8 ),
        .A          ( 32 ),
        .D          ( 32 ),
        .SYNC_INPUT ( 1 )
    ) u_axim_gpio (
        .i_clk           ( w_cpu_clk        ),
        .i_rstn          ( w_cpu_rstn       ),
        .i_s_axi_awvalid ( w_s_awvalid[0]   ),
        .o_s_axi_awready ( w_s_awready[0]   ),
        .i_s_axi_awaddr  ( w_axi_awaddr     ),
        .i_s_axi_wvalid  ( w_s_wvalid[0]    ),
        .o_s_axi_wready  ( w_s_wready[0]    ),
        .i_s_axi_wdata   ( w_axi_wdata      ),
        .i_s_axi_wstrb   ( w_axi_wstrb      ),
        .o_s_axi_bvalid  ( w_s_bvalid[0]    ),
        .i_s_axi_bready  ( w_s_bready[0]    ),
        .o_s_axi_bresp   ( w_s_bresp[0]     ),
        .i_s_axi_arvalid ( w_s_arvalid[0]   ),
        .o_s_axi_arready ( w_s_arready[0]   ),
        .i_s_axi_araddr  ( w_axi_araddr     ),
        .o_s_axi_rvalid  ( w_s_rvalid[0]    ),
        .i_s_axi_rready  ( w_s_rready[0]    ),
        .o_s_axi_rdata   ( w_s_rdata[0]     ),
        .o_s_axi_rresp   ( w_s_rresp[0]     ),
        .i_gpio_in       ( w_gpio_in        ),
        .o_gpio_out      ( w_gpio_out       ),
        .o_gpio_oe       ( w_gpio_oe        )
    );

    //=================================================================================
    // SLAVE 1 — axim_uart (PIN_114 uart_txd / PIN_115 uart_rxd via MAX3232)
    //
    // axim_uart is a full-AXI4 slave (not AXI4-Lite), with burst signals
    // (awlen/awsize/awburst, wlast, arlen/arsize/arburst, rlast). The bridge
    // emits AXI4-Lite — equivalent to single-beat AXI4 with len=0. Drive the
    // burst signals as constants:
    //     awlen / arlen   = 0     (one beat)
    //     awsize / arsize = 3'd2  (32-bit access, log2(4))
    //     awburst/arburst = 2'b01 (INCR — value irrelevant for single beat)
    //     wlast           = 1     (the only beat is the last beat)
    //
    // AXD overridden 64 -> 32 to match the bridge data width. CLK_FREQ
    // overridden 100 MHz -> 50 MHz (current cpu_clk is the raw oscillator).
    //=================================================================================
    wire w_uart_rlast_unused;

    axim_uart #(
        .CLK_FREQ ( 25_000_000 ),
        .AXA      ( 32         ),
        .AXD      ( 32         )
    ) u_axim_uart (
        .s_axim_clk     ( w_cpu_clk         ),
        .s_axim_rstn    ( w_cpu_rstn        ),
        // Write address — drive burst sigs from constants (Lite => single beat)
        .s_axim_awaddr  ( w_axi_awaddr      ),
        .s_axim_awlen   ( 8'd0              ),
        .s_axim_awsize  ( 3'd2              ),
        .s_axim_awburst ( 2'b01             ),
        .s_axim_awvalid ( w_s_awvalid[1]    ),
        .s_axim_awready ( w_s_awready[1]    ),
        // Write data
        .s_axim_wdata   ( w_axi_wdata       ),
        .s_axim_wstrb   ( w_axi_wstrb       ),
        .s_axim_wlast   ( 1'b1              ),
        .s_axim_wvalid  ( w_s_wvalid[1]     ),
        .s_axim_wready  ( w_s_wready[1]     ),
        // Write response
        .s_axim_bresp   ( w_s_bresp[1]      ),
        .s_axim_bvalid  ( w_s_bvalid[1]     ),
        .s_axim_bready  ( w_s_bready[1]     ),
        // Read address
        .s_axim_araddr  ( w_axi_araddr      ),
        .s_axim_arlen   ( 8'd0              ),
        .s_axim_arsize  ( 3'd2              ),
        .s_axim_arburst ( 2'b01             ),
        .s_axim_arvalid ( w_s_arvalid[1]    ),
        .s_axim_arready ( w_s_arready[1]    ),
        // Read data
        .s_axim_rdata   ( w_s_rdata[1]      ),
        .s_axim_rresp   ( w_s_rresp[1]      ),
        .s_axim_rvalid  ( w_s_rvalid[1]     ),
        .s_axim_rlast   ( w_uart_rlast_unused ),
        .s_axim_rready  ( w_s_rready[1]     ),
        // UART pads
        .TxD            ( uart_txd          ),
        .RxD            ( uart_rxd          )
    );

    //=================================================================================
    // SLAVE 2 — axim_i2c bus 0 (main; i2c_scl @ PIN_99 / i2c_sda @ PIN_98)
    //=================================================================================
    wire w_i2c0_irq;

    axim_i2c #(
        .A            ( 32 ),
        .D            ( 32 ),
        .SCL_DIV      ( 125 ),  // 25 MHz / (2 * 125) = 100 kHz standard mode
        .STRETCH_TO   ( 1024 ),
        .FIFO_DEPTH   ( 16 )
    ) u_axim_i2c0 (
        .i_clk              ( w_cpu_clk        ),
        .i_rstn             ( w_cpu_rstn       ),
        .i_s_axi_awvalid    ( w_s_awvalid[2]   ),
        .o_s_axi_awready    ( w_s_awready[2]   ),
        .i_s_axi_awaddr     ( w_axi_awaddr     ),
        .i_s_axi_wvalid     ( w_s_wvalid[2]    ),
        .o_s_axi_wready     ( w_s_wready[2]    ),
        .i_s_axi_wdata      ( w_axi_wdata      ),
        .i_s_axi_wstrb      ( w_axi_wstrb      ),
        .o_s_axi_bvalid     ( w_s_bvalid[2]    ),
        .i_s_axi_bready     ( w_s_bready[2]    ),
        .o_s_axi_bresp      ( w_s_bresp[2]     ),
        .i_s_axi_arvalid    ( w_s_arvalid[2]   ),
        .o_s_axi_arready    ( w_s_arready[2]   ),
        .i_s_axi_araddr     ( w_axi_araddr     ),
        .o_s_axi_rvalid     ( w_s_rvalid[2]    ),
        .i_s_axi_rready     ( w_s_rready[2]    ),
        .o_s_axi_rdata      ( w_s_rdata[2]     ),
        .o_s_axi_rresp      ( w_s_rresp[2]     ),
        .io_scl             ( i2c_scl          ),
        .io_sda             ( i2c_sda          ),
        // AXI-Stream sideband — unused (tied off)
        .i_s_axis_tx_tvalid ( 1'b0             ),
        .o_s_axis_tx_tready ( /* unused */     ),
        .i_s_axis_tx_tdata  ( 8'd0             ),
        .o_m_axis_rx_tvalid ( /* unused */     ),
        .i_m_axis_rx_tready ( 1'b1             ),
        .o_m_axis_rx_tdata  ( /* unused */     ),
        .o_irq              ( w_i2c0_irq       )
    );

    //=================================================================================
    // SLAVE 3 — axim_i2c bus 1 (scl @ PIN_112 / sda @ PIN_113)
    //=================================================================================
    wire w_i2c1_irq;

    axim_i2c #(
        .A            ( 32 ),
        .D            ( 32 ),
        .SCL_DIV      ( 125 ),
        .STRETCH_TO   ( 1024 ),
        .FIFO_DEPTH   ( 16 )
    ) u_axim_i2c1 (
        .i_clk              ( w_cpu_clk        ),
        .i_rstn             ( w_cpu_rstn       ),
        .i_s_axi_awvalid    ( w_s_awvalid[3]   ),
        .o_s_axi_awready    ( w_s_awready[3]   ),
        .i_s_axi_awaddr     ( w_axi_awaddr     ),
        .i_s_axi_wvalid     ( w_s_wvalid[3]    ),
        .o_s_axi_wready     ( w_s_wready[3]    ),
        .i_s_axi_wdata      ( w_axi_wdata      ),
        .i_s_axi_wstrb      ( w_axi_wstrb      ),
        .o_s_axi_bvalid     ( w_s_bvalid[3]    ),
        .i_s_axi_bready     ( w_s_bready[3]    ),
        .o_s_axi_bresp      ( w_s_bresp[3]     ),
        .i_s_axi_arvalid    ( w_s_arvalid[3]   ),
        .o_s_axi_arready    ( w_s_arready[3]   ),
        .i_s_axi_araddr     ( w_axi_araddr     ),
        .o_s_axi_rvalid     ( w_s_rvalid[3]    ),
        .i_s_axi_rready     ( w_s_rready[3]    ),
        .o_s_axi_rdata      ( w_s_rdata[3]     ),
        .o_s_axi_rresp      ( w_s_rresp[3]     ),
        .io_scl             ( scl              ),
        .io_sda             ( sda              ),
        // AXI-Stream sideband — unused
        .i_s_axis_tx_tvalid ( 1'b0             ),
        .o_s_axis_tx_tready ( /* unused */     ),
        .i_s_axis_tx_tdata  ( 8'd0             ),
        .o_m_axis_rx_tvalid ( /* unused */     ),
        .i_m_axis_rx_tready ( 1'b1             ),
        .o_m_axis_rx_tdata  ( /* unused */     ),
        .o_irq              ( w_i2c1_irq       )
    );

    //=================================================================================
    // CPU interrupt assembly: HW0=i2c0, HW1=i2c1, others=0
    //=================================================================================
    assign w_cpu_irq = { 4'd0, w_i2c1_irq, w_i2c0_irq };

    //=================================================================================
    // LEDs — active-low. Heartbeat proves the clock is alive while the upper
    // LEDs expose CPU fetch/data bus activity.
    //=================================================================================
    assign leds[0]   = ~r_heartbeat[24];
    assign leds[1]   = ~w_cpu_i_HADDR[2];
    assign leds[2]   = ~w_cpu_i_HADDR[3];
    assign leds[3]   = ~w_periph_hsel;

    //=================================================================================
    // 7-segment display — show the low address bits of the CPU fetch address so
    // the instruction stream is directly observable on hardware.
    //=================================================================================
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

    //=================================================================================
    // Safe tie-offs for the peripherals still pending IP (see TODO list at top)
    //=================================================================================

    // Buzzer — silent
    assign beep = 1'b0;

    // VGA — blank screen
    assign vga_hsync = 1'b1;
    assign vga_vsync = 1'b1;
    assign vga_r     = 1'b0;
    assign vga_g     = 1'b0;
    assign vga_b     = 1'b0;

    // LCD — disabled
    assign lcd_rw = 1'b1;
    assign lcd_rs = 1'b0;
    assign lcd_en = 1'b0;
    assign lcd_d  = 8'h00;

    // SDRAM — held in disable/standby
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
