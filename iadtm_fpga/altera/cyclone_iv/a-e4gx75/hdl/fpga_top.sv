`timescale 1ns / 1ps
//---------------------------------------------------------------------------------------
// ALTERA CYCLONE IV GX DEVELOPMENT BOARD — EP4CGX75CF23I7N
// Integrated Top-Level: PCIe Gen1 x4 + DDR2 512MB + SFP Optical (GXB)
//
// Subsystems:
//   1. DDR2         — Avalon-MM interface, ALTMEMPHY-based controller
//   2. PCIe         — Cyclone IV GX Hard IP, Gen1 x4, GXB Quad
//   3. SFP          — Remaining GXB channels, 3.125 Gbps (disabled)
//
// Clock plan:
//   25 MHz diff  (M21/AA12) → DDR2 ALTMEMPHY PLL reference (pll_ref_clk)
//   27 MHz SE    (J10)      → GXB calibration block + reconfig clock
//   100 MHz diff (M11/N11)  → PCIe Hard IP refclk (GXB handles LVDS internally;
//                             single-ended port refclk used in Quartus pin assignment)
//
// Prerequisites — generate/configure these IPs in Quartus:
//   1. DDR2          — ALTMEMPHY DDR2 controller (MegaWizard / IP Catalog)
//   2. PCIe          — IP Compiler for PCI Express, Gen1 x4 (Hard IP)
//   3. altgx_exdes   — ALTGX for remaining GXB channels (SFP, optional)
//
// NOTE: The N-side of each GXB differential pair (refclk_n, pcie_rx[*]_n,
//       pcie_tx[*]_n) is handled by Quartus pin assignments and the GXB atom
//       directly.  Only the P-side appears as a top-level port.
//---------------------------------------------------------------------------------------

module fpga_top
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        I_CLK_25P00MHZ_P,    // M21  — DDR2 PLL reference (P-side)
    input  wire        I_CLK_27P00MHZ,      // J10  — 27 MHz SE → GXB cal / reconfig
    //--------------------------------------//-------------------------------------------
    // DDR2 Physical Interface              // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [13:0] O_DDR2_ADDR,         // DDR2 address (14-bit row/col)
    output wire [ 2:0] O_DDR2_BA,           // DDR2 bank address (3-bit)
    output wire        O_DDR2_CAS_N,        // DDR2 column address strobe
    output wire        O_DDR2_CKE,          // DDR2 clock enable
    inout  wire [ 1:0] O_DDR2_CLK,          // DDR2 differential clock positive (2 ranks)
    inout  wire [ 1:0] O_DDR2_CLK_N,        // DDR2 differential clock negative (2 ranks)
    output wire        O_DDR2_CS_N,         // DDR2 chip select
    output wire [ 7:0] O_DDR2_DM,           // DDR2 data mask
    inout  wire [63:0] O_DDR2_DQ,           // DDR2 data
    inout  wire [ 7:0] O_DDR2_DQS,          // DDR2 data strobes (1 per byte lane)
    output wire        O_DDR2_ODT,          // DDR2 on-die termination
    output wire        O_DDR2_RAS_N,        // DDR2 row address strobe
    output wire        O_DDR2_WE_N,         // DDR2 write enable
    //--------------------------------------//-------------------------------------------
    // PCIe Gen1 x4 — Cyclone IV GX Hard IP // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        I_REFCLK,            // M11  — 100 MHz PCIe REFCLK (P-side)
    input  wire        I_PCIE_RST,          // K10  — Active-low PERST# from edge connector
    input  wire [ 3:0] I_PCIE_RX,           // GXB HSSI RX lanes 0..3 (P-side)
    output wire [ 3:0] O_PCIE_TX,           // GXB HSSI TX lanes 0..3 (P-side)
    //--------------------------------------//-------------------------------------------
    // SFP Optical (GXB — remaining channels)
    //--------------------------------------//-------------------------------------------
    // input  wire        sfp_refclk,          // SFP reference clock diff+ (P-side)
    // input  wire        sfp_refclk_n,        // SFP reference clock diff-
    // input  wire [ 3:0] sfp_rx,              // GXB HSSI RX lanes 4..7 (P-side)
    // output wire [ 3:0] sfp_tx,              // GXB HSSI TX lanes 4..7 (P-side)
    //--------------------------------------//-------------------------------------------
    // User I/O                             // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        I_K2,                // Active-low button — DDR2 global_reset_n
    input  wire        I_K3,                // Active-low button — spare
    output wire        O_LED4,              // AB3  — DDR2 init done        (active high)
    output wire        O_LED5,              // W4   — PCIe link up          (active high)
    output wire        O_LED6,              // Y4   — DDR2 PHY ready        (active high)
    output wire        O_LED7,              // AA4  — Heartbeat (~0.75 Hz)  (active high)
    //--------------------------------------//-------------------------------------------
    // UART0 (from periph_top)              // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_UART0_TXD,         // UART0 serial transmit (assign pin in QSF)
    input  wire        I_UART0_RXD          // UART0 serial receive  (assign pin in QSF)
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // DDR2 ALTMEMPHY clock outputs          //-------------------------------------------
    wire        w_ddr2_phy_clock;             // 133 MHz full-rate clock from ALTMEMPHY (DDR2-266)
    wire        w_ddr2_aux_full_rate_clk;     // 133 MHz auxiliary clock from ALTMEMPHY
    wire        w_ddr2_aux_half_rate_clk;     //  66 MHz auxiliary clock from ALTMEMPHY
    // PCIe Hard IP clock                   //-------------------------------------------
    wire        w_core_clk;                   // 125 MHz core_clk_out from PCIe Hard IP
    // DDR2 Status / Reset                  //-------------------------------------------
    wire        w_ddr2_init_done;             // ALTMEMPHY local_init_done
    wire        w_ddr2_reset_phy_clk_n;       // ALTMEMPHY reset_phy_clk_n (PHY domain)
    wire        w_ddr2_reset_request_n;       // ALTMEMPHY reset_request_n

    //-----------------------------------------------------------------------------------
    // Internal Signals — DDR2 Avalon-MM Interface
    //-----------------------------------------------------------------------------------
    wire [23:0] w_avalon_mm_address;          // Byte address to DDR2 controller
    wire        w_avalon_mm_read;             // Read request strobe
    wire [63:0] w_avalon_mm_read_data;        // Read data from DDR2 controller
    wire        w_avalon_mm_read_data_valid;  // Read data valid qualifier
    wire        w_avalon_mm_ready;            // Controller ready (inverse of waitrequest)
    wire        w_avalon_mm_size;             // Burst size (encoded binary)
    wire [ 7:0] w_avalon_mm_byteenable;       // Byte enables for write masking
    wire [63:0] w_avalon_mm_write_data;       // Write data to DDR2 controller
    wire        w_avalon_mm_write;            // Write request strobe
    wire        w_avalon_mm_burst;            // Burst-begin strobe (first cycle of burst)

    // ddr2_controller exports a 128-bit local interface in the 133 MHz DDR domain
    // (DDR2-266; PCB DQS pin locations limit DQS to 134.01 MHz max at assigned locations).
    wire [25:0]  w_ddr_local_address;
    wire [15:0]  w_ddr_local_be;
    wire [ 2:0]  w_ddr_local_size;
    wire         w_ddr_local_burstbegin;
    wire         w_ddr_local_read_req;
    wire         w_ddr_local_write_req;
    wire [127:0] w_ddr_local_wdata;
    wire [127:0] w_ddr_local_rdata;
    wire         w_ddr_local_ready;
    wire         w_ddr_local_rdata_valid;

    //-----------------------------------------------------------------------------------
    // Internal Signals — PCIe Avalon-ST Interface
    //-----------------------------------------------------------------------------------
    // RX path (PCIe core → application)    //-------------------------------------------
    wire        w_pcie_avalon_stream_rx_ready;// Application asserts when ready to accept
    wire        w_pcie_avalon_stream_rx_valid;// Core asserts when rx_data is valid
    wire [63:0] w_pcie_avalon_stream_rx_data; // Receive TLP data bus (64-bit)
    wire        w_pcie_avalon_stream_rx_sop;  // Start-of-packet qualifier
    wire        w_pcie_avalon_stream_rx_eop;  // End-of-packet qualifier
    wire        w_pcie_avalon_stream_rx_err;  // Uncorrectable ECC error in RX buffer
    wire        w_pcie_avalon_stream_mask;    // Application mask — stop non-posted requests
    // TX path (application → PCIe core)    //-------------------------------------------
    wire        w_pcie_avalon_stream_tx_ready;// Core asserts when ready to accept TX TLP
    wire        w_pcie_avalon_stream_tx_valid;// Application asserts when tx_data is valid
    wire [63:0] w_pcie_avalon_stream_tx_data; // Transmit TLP data bus (64-bit)
    wire        w_pcie_avalon_stream_tx_sop;  // Start-of-packet qualifier
    wire        w_pcie_avalon_stream_tx_eop;  // End-of-packet qualifier
    wire        w_pcie_avalon_stream_tx_err;  // Error on transmitted TLP

    //-----------------------------------------------------------------------------------
    // Internal Signals — PCIe Status / Interrupts
    //-----------------------------------------------------------------------------------
    wire [ 4:0] w_pcie_ltssm;                 // LTSSM state encoding from PCIe Hard IP
    wire        w_pcie_link_up;               // Derived: LTSSM == 5'h0F (L0 state)
    wire        w_pcie_app_msi_req;           // Application MSI request
    wire [ 2:0] w_pcie_app_msi_tc;            // Application MSI traffic class
    wire [ 4:0] w_pcie_app_msi_num;           // Application MSI offset number
    wire [ 4:0] w_pcie_pex_msi_num;           // Power management MSI number
    wire        w_pcie_app_int_sts;           // Legacy interrupt control

    //-----------------------------------------------------------------------------------
    // Internal Signals — PCIe GXB Reconfiguration (Altera-specific)
    //-----------------------------------------------------------------------------------
    wire [ 4:0] w_pcie_reconfig_fromgxb;      // GXB reconfig status to reconfiguration block
    wire [ 3:0] w_pcie_reconfig_togxb;        // Reconfig block control to GXB

    //-----------------------------------------------------------------------------------
    // Internal Signals — PCIe BAR0 Loopback (Altera Avalon-ST forwarding wires)
    //-----------------------------------------------------------------------------------
    wire [63:0] bar0_fwd_data;            // Non-BAR0 TLP data forwarded to ddr_arb
    wire        bar0_fwd_valid;           // Non-BAR0 TLP valid
    wire        bar0_fwd_sop;             // Non-BAR0 TLP start-of-packet
    wire        bar0_fwd_eop;             // Non-BAR0 TLP end-of-packet
    wire        bar0_fwd_err;             // Non-BAR0 TLP error
    wire        bar0_fwd_ready;           // ddr_arb RX ready
    wire [63:0] bar0_ddr_tx_data;         // ddr_arb CplD data (to loopback TX mux)
    wire        bar0_ddr_tx_valid;        // ddr_arb CplD valid
    wire        bar0_ddr_tx_sop;          // ddr_arb CplD start-of-packet
    wire        bar0_ddr_tx_eop;          // ddr_arb CplD end-of-packet
    wire        bar0_ddr_tx_err;          // ddr_arb CplD error
    wire        bar0_ddr_tx_ready;        // Loopback TX backpressure to ddr_arb

    //-----------------------------------------------------------------------------------
    // Internal Signals — Heartbeat
    //-----------------------------------------------------------------------------------
    reg  [26:0] r_heartbeat_cnt = 27'd0;      // ~0.75 Hz heartbeat counter
    //-----------------------------------------------------------------------------------
    // Internal Signals — CPU PLL (ALTPLL: 27 MHz → 25 MHz)
    //-----------------------------------------------------------------------------------
    wire        w_cpu_pll_clkout;             // 25 MHz PLL output (c0)
    wire        w_cpu_pll_locked;             // PLL lock indicator
    //-----------------------------------------------------------------------------------
    // Internal Signals — CPU Complex (mips32_1x2, 2 cores)
    //-----------------------------------------------------------------------------------
    wire        w_cpu_clk;                    // CPU clock (25 MHz from ALTPLL, independent of ALTMEMPHY)
    wire        w_cpu_rst_n;                   // CPU reset, active low (deassert synchronized to CPU clock)
    reg  [ 1:0] r_cpu_rst_n_sync = 2'b00;     // Deassertion synchronizer for CPU/reset domain crossing
    // Instruction-bus AHB master           //-------------------------------------------
    wire        w_cpu_i_HSEL;
    wire        w_cpu_i_HWRITE;
    wire [ 1:0] w_cpu_i_HTRANS;
    wire [ 2:0] w_cpu_i_HSIZE;
    wire [ 3:0] w_cpu_i_HPROT;
    wire [31:0] w_cpu_i_HADDR;
    wire [31:0] w_cpu_i_HWDATA;
    wire [31:0] w_cpu_i_HRDATA;
    wire        w_cpu_i_HREADY;
    // Data DDR AHB master                  //-------------------------------------------
    wire        w_cpu_d_HSEL;
    wire        w_cpu_d_HWRITE;
    wire [ 1:0] w_cpu_d_HTRANS;
    wire [ 2:0] w_cpu_d_HSIZE;
    wire [31:0] w_cpu_d_HADDR;
    wire [31:0] w_cpu_d_HWDATA;
    wire [31:0] w_cpu_d_HRDATA;
    wire        w_cpu_d_HREADY;
    // Peripheral AHB master                //-------------------------------------------
    wire        w_cpu_p_HSEL;
    wire        w_cpu_p_HWRITE;
    wire [ 1:0] w_cpu_p_HTRANS;
    wire [ 2:0] w_cpu_p_HSIZE;
    wire [31:0] w_cpu_p_HADDR;
    wire [31:0] w_cpu_p_HWDATA;
    wire [31:0] w_cpu_p_HRDATA;
    wire        w_cpu_p_HREADY;
    // Peripheral external I/O
    wire [31:0] w_gpio_out;                       // GPIO output data (unused)
    wire [31:0] w_gpio_oe;                        // GPIO output enable (unused)
    wire [31:0] w_gpio_in;                        // GPIO input data
    wire        w_timer0_irq;                     // Timer0 interrupt → w_cpu_irq → CPU CP0
    wire        w_uart0_irq;                      // UART0 RX interrupt → w_cpu_irq → CPU CP0
    wire [  5:0] w_cpu_irq;                       // hw_irq bus from periph_top to mips32_1x2
    assign w_gpio_in = 32'd0;                     // No GPIO inputs connected
    // O_UART0_TXD and I_UART0_RXD are top-level ports — see port list above

    //-----------------------------------------------------------------------------------
    // Instruction-bus Boot ROM mux
    //   Accesses to 0x1FC0_0000..0x1FC0_FFFF → boot_rom_ahb (single-cycle, HREADY=1)
    //   All other instruction fetches        → ddr_arb Port 0 (DDR)
    //-----------------------------------------------------------------------------------
    wire [31:0] w_ddr_instr_HRDATA;               // DDR arbiter instruction read data
    wire        w_ddr_instr_HREADY;               // DDR arbiter instruction ready
    wire [31:0] w_boot_instr_HRDATA;              // Boot ROM instruction read data
    wire        w_i_boot_live;                    // Address phase: boot ROM selected
    reg         w_i_boot_dp = 1'b0;              // Data phase:   boot ROM was selected
    assign w_i_boot_live = w_cpu_i_HSEL && w_cpu_i_HTRANS[1] && (w_cpu_i_HADDR[31:16] == 16'h1FC0);
    always @(posedge w_cpu_clk or negedge w_cpu_rst_n) begin
        if (!w_cpu_rst_n)              w_i_boot_dp <= 1'b0;
        else if (w_cpu_i_HREADY)      w_i_boot_dp <= w_i_boot_live;
    end
    assign w_cpu_i_HRDATA = w_i_boot_dp ? w_boot_instr_HRDATA : w_ddr_instr_HRDATA;
    assign w_cpu_i_HREADY = w_i_boot_dp ? 1'b1                : w_ddr_instr_HREADY;

    //-----------------------------------------------------------------------------------
    // PCIe clock-domain reset synchronizer (2-FF, synchronised to w_core_clk)
    // CDC: I_PCIE_RST (async active-low PERST# from edge connector)
    //      → pcie_rst_n_sync → w_pcie_rst_n (synchronous deassert in w_core_clk domain)
    //-----------------------------------------------------------------------------------
    reg  [1:0] pcie_rst_n_sync = 2'b00;
    always @(posedge w_core_clk or negedge I_PCIE_RST) begin
        if (!I_PCIE_RST) pcie_rst_n_sync <= 2'b00;
        else             pcie_rst_n_sync <= {pcie_rst_n_sync[0], 1'b1};
    end
    wire w_pcie_rst_n = pcie_rst_n_sync[1];         // Synchronised active-low PCIe reset

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // PCIe link-up indicator — LTSSM L0 state (0x0F)
    assign w_pcie_link_up = (w_pcie_ltssm == 5'h0F);

    // DDR shared access — CPU + PCIe connected via ddr_arb (u_ddr_arb below) //----------
    assign w_pcie_avalon_stream_mask      = 1'b0;     // Do not mask non-posted requests
    assign w_pcie_app_msi_req             = 1'b0;     // No MSI requests
    assign w_pcie_app_msi_tc              = 3'd0;     // MSI traffic class zero
    assign w_pcie_app_msi_num             = 5'd0;     // MSI offset number zero
    assign w_pcie_pex_msi_num             = 5'd0;     // PM MSI number zero
    assign w_pcie_app_int_sts             = 1'b0;     // No legacy interrupts
    assign w_pcie_reconfig_togxb          = 4'd0;     // GXB reconfig bus idle
    // CPU clock / reset (CPU in slower refclk domain; DDR crossing via async bridge) //-
    assign w_cpu_clk  = w_cpu_pll_clkout;              // CPU/arbiter at 25 MHz (ALTPLL from 27 MHz ref)
    assign w_cpu_rst_n = r_cpu_rst_n_sync[1];            // Synchronized reset release in CPU domain
    // CPU instruction-bus — driven by ddr_arb Port 0 (u_ddr_arb below)
    // CPU peripheral-bus — driven by periph_top instance below

    // LED Status — active high (4 LEDs)            //-----------------------------------
    assign O_LED4 = w_ddr2_init_done;                 // AB3 DDR2 calibration complete
    assign O_LED5 = w_pcie_link_up;                   // W4  PCIe link up (LTSSM L0)
    assign O_LED6 = w_ddr2_reset_phy_clk_n;           // Y4  DDR2 PHY out of reset
    assign O_LED7 = r_heartbeat_cnt[26];              // AA4 Heartbeat (~0.75 Hz)

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge w_cpu_clk) begin
        r_heartbeat_cnt <= r_heartbeat_cnt + 27'd1;
    end

    // 2-FF reset deassertion synchronizer — assert asynchronously when ALTPLL loses lock,
    // deassert synchronously after PLL re-locks AND DDR initialisation is complete.
    always @(posedge w_cpu_clk or negedge w_cpu_pll_locked) begin
        if (!w_cpu_pll_locked)
            r_cpu_rst_n_sync <= 2'b00;
        else
            r_cpu_rst_n_sync <= {r_cpu_rst_n_sync[0], w_ddr2_init_done};
    end

    // DDR calibration watchdog — w_cpu_clk domain (25 MHz)
    // If w_ddr2_init_done does not assert within ~1.34 s (2^27 cycles),
    // ddr_calib_fail_r latches to indicate a silent DDR calibration failure.
    // O_LED4 blinks between DDR-OK and watchdog status (see LED assignment below).
    reg [26:0] ddr_calib_wdog = 27'd0;
    reg        ddr_calib_fail_r = 1'b0;
    always @(posedge w_cpu_clk or negedge w_cpu_pll_locked) begin
        if (!w_cpu_pll_locked) begin
            ddr_calib_wdog   <= 27'd0;
            ddr_calib_fail_r <= 1'b0;
        end else if (!w_ddr2_init_done) begin
            if (&ddr_calib_wdog)
                ddr_calib_fail_r <= 1'b1;   // timeout — DDR calibration stuck
            else
                ddr_calib_wdog <= ddr_calib_wdog + 27'd1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------

    // CPU PLL — 27 MHz board reference → 25 MHz CPU clock (independent of ALTMEMPHY)
    // Keep VCO in-range and derive a slower core clock for easier timing closure.
    altpll
    #(  .intended_device_family  ( "Cyclone IV GX" ),
        .operation_mode          ( "NORMAL"         ),
        .inclk0_input_frequency  ( 37037            ),  // 27.000 MHz → period = 37037 ps
        .clk0_multiply_by        ( 25               ),  // } effective ratio 25:27 → 25 MHz
        .clk0_divide_by          ( 27               ),  // } Quartus derives internal counters
        .clk0_phase_shift        ( "0"              ),  // No phase offset
        .clk0_duty_cycle         ( 50               ),  // 50 % duty cycle
        .lpm_type                ( "altpll"         ),
        .pll_type                ( "AUTO"           ),
        .compensate_clock        ( "CLK0"           ))
    u_cpu_pll
    (   .inclk                   ( {1'b0, I_CLK_27P00MHZ} ),  // [I][2] 27 MHz ref on inclk[0]
        .areset                  ( 1'b0                   ),  // [I][1] async reset (deasserted)
        .pllena                  ( 1'b1                   ),  // [I][1] PLL always enabled
        .clkena                  ( 6'h3f                  ),  // [I][6] all clock outputs enabled
        .extclkena               ( 4'hf                   ),  // [I][4] external clock enables
        .fbin                    ( 1'b1                   ),  // [I][1] feedback input
        .clkswitch               ( 1'b0                   ),  // [I][1] no clock switching
        .pfdena                  ( 1'b1                   ),  // [I][1] phase-frequency detector enabled
        .scanclk                 ( 1'b0                   ),  // [I][1] ]
        .scanclkena              ( 1'b1                   ),  // [I][1] ] scan chain (unused)
        .scanaclr                ( 1'b0                   ),  // [I][1] ]
        .scandata                ( 1'b0                   ),  // [I][1] ]
        .scanread                ( 1'b0                   ),  // [I][1] ]
        .scanwrite               ( 1'b0                   ),  // [I][1] ]
        .phasestep               ( 1'b0                   ),  // [I][1] ] dynamic phase shift
        .phaseupdown             ( 1'b0                   ),  // [I][1] ] (unused)
        .phasecounterselect      ( 4'h0                   ),  // [I][4] ]
        .clk                     ( {5'b0, w_cpu_pll_clkout}), // [O][6] clk[0] = c0 = 25 MHz
        .locked                  ( w_cpu_pll_locked       ),  // [O][1] PLL lock indicator
        .activeclock             (                        ),  // [O][1] unused
        .clkbad                  (                        ),  // [O][2] unused
        .enable0                 (                        ),  // [O][1] unused
        .enable1                 (                        ),  // [O][1] unused
        .extclk                  (                        ),  // [O][4] unused
        .fbmimicbidir            (                        ),  // [IO]   unused
        .fbout                   (                        ),  // [O][1] unused
        .fref                    (                        ),  // [O][1] unused
        .icdrclk                 (                        ),  // [O][1] unused
        .phasedone               (                        ),  // [O][1] unused
        .scandataout             (                        ),  // [O][1] unused
        .scandone                (                        ),  // [O][1] unused
        .sclkout0                (                        ),  // [O][1] unused
        .sclkout1                (                        ),  // [O][1] unused
        .vcooverrange            (                        ),  // [O][1] unused
        .vcounderrange           (                        )); // [O][1] unused

    // DDR2 SDRAM Controller (Altera ALTMEMPHY — generated via IP Catalog)
    // Link width: 64-bit data, 512 MB, DDR2-667
    DDR2 u_ddr2_controller
    (   //----------------------------------------------//-------------------------------
        // Globals                                      // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .pll_ref_clk            ( I_CLK_25P00MHZ_P      ), // [I][ 1] 25 MHz PLL reference clock (diff+)
        .global_reset_n         ( I_K2                  ), // [I][ 1] Async reset, active low (k2 button)
        .soft_reset_n           ( 1'b1                  ), // [I][ 1] Sync reset (permanently deasserted)
        .phy_clk                ( w_ddr2_phy_clock        ), // [O][ 1] PHY clock (133 MHz full-rate, DDR2-266)
        .reset_phy_clk_n        ( w_ddr2_reset_phy_clk_n  ), // [O][ 1] PHY clock domain reset, active low
        .aux_full_rate_clk      ( w_ddr2_aux_full_rate_clk), // [O][ 1] 133 MHz auxiliary clock
        .aux_half_rate_clk      ( w_ddr2_aux_half_rate_clk), // [O][ 1]  66 MHz auxiliary clock
        .reset_request_n        ( w_ddr2_reset_request_n  ), // [O][ 1] Reset request to system, active low
        //----------------------------------------------//-------------------------------
        // Avalon-MM Interface                          // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .local_ready            ( w_ddr_local_ready       ), // [O][ 1] Controller ready (waitrequest inverse)
        .local_address          ( w_ddr_local_address     ), // [I][26] Byte address
        .local_be               ( w_ddr_local_be          ), // [I][16] Byte enables for write masking
        .local_size             ( w_ddr_local_size        ), // [I][ 3] Burst size (encoded binary)
        .local_burstbegin       ( w_ddr_local_burstbegin  ), // [I][ 1] Burst-begin strobe
        .local_read_req         ( w_ddr_local_read_req    ), // [I][ 1] Read request strobe
        .local_rdata            ( w_ddr_local_rdata       ), // [O][128] Read data from controller
        .local_rdata_valid      ( w_ddr_local_rdata_valid ), // [O][ 1] Read data valid qualifier
        .local_write_req        ( w_ddr_local_write_req   ), // [I][ 1] Write request strobe
        .local_wdata            ( w_ddr_local_wdata       ), // [I][128] Write data to controller
        .local_init_done        ( w_ddr2_init_done        ), // [O][ 1] Memory initialisation complete
        .local_refresh_ack      (                       ), // [O][ 1] Refresh acknowledge (unused)
        //----------------------------------------------//-------------------------------
        // CSR Interface (unused — tied off)            // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .csr_waitrequest        (                       ), // [O][ 1] CSR wait request
        .csr_rdata              (                       ), // [O][32] CSR read data
        //----------------------------------------------//-------------------------------
        // DDR2 Physical                                // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .mem_odt                ( O_DDR2_ODT            ), // [O][ 1] On-die termination
        .mem_cs_n               ( O_DDR2_CS_N           ), // [O][ 1] Chip select, active low
        .mem_cke                ( O_DDR2_CKE            ), // [O][ 1] Clock enable
        .mem_addr               ( O_DDR2_ADDR           ), // [O][14] Row/column address
        .mem_ba                 ( O_DDR2_BA             ), // [O][ 3] Bank address
        .mem_ras_n              ( O_DDR2_RAS_N          ), // [O][ 1] Row address strobe, active low
        .mem_cas_n              ( O_DDR2_CAS_N          ), // [O][ 1] Column address strobe, active low
        .mem_we_n               ( O_DDR2_WE_N           ), // [O][ 1] Write enable, active low
        .mem_dm                 ( O_DDR2_DM             ), // [O][ 8] Data mask
        .mem_clk                ( O_DDR2_CLK            ), // [B][ 2] DDR2 clock positive (2 ranks)
        .mem_clk_n              ( O_DDR2_CLK_N          ), // [B][ 2] DDR2 clock negative (2 ranks)
        .mem_dq                 ( O_DDR2_DQ             ), // [B][64] DDR2 data bus
        .mem_dqs                ( O_DDR2_DQS            )  // [B][ 8] DDR2 data strobes (1 per byte lane)
    );

    // PCIe Gen1 x4 Endpoint — IP Compiler for PCI Express (Hard IP block)
    // Reference: Altera IP Compiler for PCI Express User Guide, Figure B-2
    //   (Avalon-ST descriptor data interface, 64-bit, 125 MHz w_core_clk)
    // .------------.---------------.------------------.-----------.--------------..
    // | Link Width | Max Link Rate | Avalon-ST Width  | w_core_clk  | core_clk_out |
    // :------------+---------------+------------------+-----------+--------------:
    // | x4         | Gen1          | 64-bit           | 125 MHz   | 125 MHz      |
    // '------------'---------------'------------------'-----------'--------------'
    PCI_Express u_pcie_x4
    (   //----------------------------------------------//-------------------------------
        // Physical Clock Signals                       // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .refclk                 ( I_REFCLK              ), // [I][ 1] 100 MHz PCIe reference clock (P-side)
        .pld_clk                ( w_core_clk              ), // [I][ 1] Application layer clock (drive from core_clk_out)
        .core_clk_out           ( w_core_clk              ), // [O][ 1] 125 MHz fixed-frequency core clock
        //----------------------------------------------//-------------------------------
        // Avalon-ST RX Port (64-bit)                   // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .rx_st_ready0           ( w_pcie_avalon_stream_rx_ready ), // [I][ 1] Application ready to accept TLPs
        .rx_st_valid0           ( w_pcie_avalon_stream_rx_valid ), // [O][ 1] Core presents valid RX TLP data
        .rx_st_data0            ( w_pcie_avalon_stream_rx_data  ), // [O][64] Receive TLP data bus
        .rx_st_sop0             ( w_pcie_avalon_stream_rx_sop   ), // [O][ 1] Start of TLP packet
        .rx_st_eop0             ( w_pcie_avalon_stream_rx_eop   ), // [O][ 1] End of TLP packet
        .rx_st_err0             ( w_pcie_avalon_stream_rx_err   ), // [O][ 1] Uncorrectable ECC error in RX buffer
        .rx_st_be0              (                             ), // [O][ 8] Byte enables for RX TLP (unused)
        .rx_st_mask0            ( w_pcie_avalon_stream_mask     ), // [I][ 1] Mask non-posted requests
        .rx_st_bardec0          (                             ), // [O][ 8] BAR decoded bits for TLP (unused)
        //----------------------------------------------//-------------------------------
        // Avalon-ST TX Port (64-bit)                   // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .tx_st_ready0           ( w_pcie_avalon_stream_tx_ready ), // [O][ 1] Core ready to accept TX TLPs
        .tx_st_valid0           ( w_pcie_avalon_stream_tx_valid ), // [I][ 1] Application presents valid TX TLP
        .tx_st_data0            ( w_pcie_avalon_stream_tx_data  ), // [I][64] Transmit TLP data bus
        .tx_st_sop0             ( w_pcie_avalon_stream_tx_sop   ), // [I][ 1] Start of TLP packet
        .tx_st_eop0             ( w_pcie_avalon_stream_tx_eop   ), // [I][ 1] End of TLP packet
        .tx_st_err0             ( w_pcie_avalon_stream_tx_err   ), // [I][ 1] Error flag on transmitted TLP
        .tx_fifo_full0          (                             ), // [O][ 1] TX adapter FIFO full (unused)
        .tx_fifo_empty0         (                             ), // [O][ 1] TX adapter FIFO empty (unused)
        .tx_fifo_rdptr0         (                             ), // [O][ 4] TX FIFO read pointer (unused)
        .tx_fifo_wrptr0         (                             ), // [O][ 4] TX FIFO write pointer (unused)
        .tx_cred0               (                             ), // [O][36] Available TX credits (unused)
        //----------------------------------------------//-------------------------------
        // Reset and Training Signals                   // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .npor                   ( I_PCIE_RST            ), // [I][ 1] Async active-low power-on reset (PERST#)
        .srst                   ( 1'b0                  ), // [I][ 1] Sync datapath reset (deasserted)
        .crst                   ( 1'b0                  ), // [I][ 1] Sync configuration reset (deasserted)
        .ltssm                  ( w_pcie_ltssm            ), // [O][ 5] LTSSM state encoding
        .suc_spd_neg            (                       ), // [O][ 1] Successful Gen2 speed negotiation (unused)
        .l2_exit                (                       ), // [O][ 1] L2 state exit indicator (unused)
        .hotrst_exit            (                       ), // [O][ 1] Hot reset exit pulse (unused)
        .dlup_exit              (                       ), // [O][ 1] DLUP state exit pulse (unused)
        .reset_status           (                       ), // [O][ 1] Core in reset indicator (unused)
        .rc_pll_locked          (                       ), // [O][ 1] RC PLL locked (unused)
        .rc_rx_digitalreset     (                       ), // [O][ 1] RC RX digital reset (unused)
        //----------------------------------------------//-------------------------------
        // ECC Error Signals                            // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .derr_cor_ext_rcv0      (                       ), // [O][ 2] Correctable error in RX buffer (unused)
        .derr_rpl               (                       ), // [O][ 1] Uncorrectable error in retry buffer (unused)
        .derr_cor_ext_rpl       (                       ), // [O][ 1] Correctable error in retry buffer (unused)
        .r2c_err0               (                       ), // [O][ 1] Uncorrectable ECC error on VC0 (unused)
        //----------------------------------------------//-------------------------------
        // Interrupt Signals                            // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .app_msi_req            ( w_pcie_app_msi_req      ), // [I][ 1] Application MSI request
        .app_msi_ack            (                       ), // [O][ 1] MSI acknowledge (unused)
        .app_msi_tc             ( w_pcie_app_msi_tc       ), // [I][ 3] MSI traffic class
        .app_msi_num            ( w_pcie_app_msi_num      ), // [I][ 5] MSI offset number
        .pex_msi_num            ( w_pcie_pex_msi_num      ), // [I][ 5] Power management MSI number
        .app_int_sts            ( w_pcie_app_int_sts      ), // [I][ 1] Legacy interrupt assert
        .app_int_ack            (                       ), // [O][ 1] Legacy interrupt acknowledge (unused)
        //----------------------------------------------//-------------------------------
        // Power Management                             // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .pme_to_cr              ( 1'b0                  ), // [I][ 1] PME turnoff acknowledge (unused)
        .pme_to_sr              (                       ), // [O][ 1] PME turnoff request (unused)
        .pm_event               ( 1'b0                  ), // [I][ 1] PM event (unused)
        .pm_data                ( 9'd0                  ), // [I][ 9] PM data (unused)
        .pm_auxpwr              ( 1'b0                  ), // [I][ 1] Auxiliary power present (unused)
        //----------------------------------------------//-------------------------------
        // Completion Signals                           // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .cpl_err                ( 7'd0                  ), // [I][ 7] Completion error report (unused)
        .cpl_pending            ( 1'b0                  ), // [I][ 1] Completion pending (unused)
        .ko_cpl_spc_vc0         (                       ), // [O][19] Available completion credits VC0 (unused)
        //----------------------------------------------//-------------------------------
        // GXB Transceiver Reconfiguration              // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .reconfig_fromgxb       ( w_pcie_reconfig_fromgxb ), // [O][ 5] GXB status to reconfig block
        .reconfig_togxb         ( w_pcie_reconfig_togxb   ), // [I][ 4] Reconfig block control to GXB
        .reconfig_clk           ( I_CLK_27P00MHZ        ), // [I][ 1] Reconfig controller clock (27 MHz)
        .cal_blk_clk            ( I_CLK_27P00MHZ        ), // [I][ 1] GXB calibration block clock (27 MHz)
        .fixedclk_serdes        ( w_core_clk              ), // [I][ 1] 125 MHz free-running serdes clock
        .busy_altgxb_reconfig   ( 1'b0                  ), // [I][ 1] Reconfig controller busy (deasserted)
        .pll_powerdown          ( 1'b0                  ), // [I][ 1] PLL power down (deasserted)
        .gxb_powerdown          ( 1'b0                  ), // [I][ 1] GXB power down (deasserted)
        //----------------------------------------------//-------------------------------
        // GXB Serial Interface                         // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .tx_out0                ( O_PCIE_TX[0]          ), // [O][ 1] PCIe TX lane 0 (P-side)
        .tx_out1                ( O_PCIE_TX[1]          ), // [O][ 1] PCIe TX lane 1 (P-side)
        .tx_out2                ( O_PCIE_TX[2]          ), // [O][ 1] PCIe TX lane 2 (P-side)
        .tx_out3                ( O_PCIE_TX[3]          ), // [O][ 1] PCIe TX lane 3 (P-side)
        .rx_in0                 ( I_PCIE_RX[0]          ), // [I][ 1] PCIe RX lane 0 (P-side)
        .rx_in1                 ( I_PCIE_RX[1]          ), // [I][ 1] PCIe RX lane 1 (P-side)
        .rx_in2                 ( I_PCIE_RX[2]          ), // [I][ 1] PCIe RX lane 2 (P-side)
        .rx_in3                 ( I_PCIE_RX[3]          )  // [I][ 1] PCIe RX lane 3 (P-side)
    );

    // SFP Optical — GXB Transceivers (3.125 Gbps)
    // The remaining 4 GXB channels after PCIe x4 are available for SFP.
    // Uncomment and configure an Altera ALTGX IP to enable.
    //
    // <altgx_exdes> u_sfp
    // (   //----------------------------------------------//-------------------------------
    //     // GXB Calibration / Reconfig                  // Direction, Size and Description
    //     //----------------------------------------------//-------------------------------
    //     .cal_blk_clk            ( clk_27p00MHz          ), // [I][ 1] GXB calibration clock (27 MHz)
    //     //----------------------------------------------//-------------------------------
    //     // TX/RX Data                                   // Direction, Size and Description
    //     //----------------------------------------------//-------------------------------
    //     .tx_datain              ( sfp_tx_data           ), // [I][...] TX parallel data
    //     .rx_dataout             ( sfp_rx_data           ), // [O][...] RX parallel data
    //     //----------------------------------------------//-------------------------------
    //     // GXB Serial Interface                         // Direction, Size and Description
    //     //----------------------------------------------//-------------------------------
    //     .tx_out                 ( sfp_tx                ), // [O][ 4] SFP TX lanes (P-side)
    //     .rx_in                  ( sfp_rx                )  // [I][ 4] SFP RX lanes (P-side)
    // );

    ddr_local_async_bridge u_ddr_local_async_bridge
    (
        .i_src_clk          ( w_cpu_clk                  ),
        .i_src_rst_n        ( w_cpu_rst_n                 ),
        .i_src_address      ( w_avalon_mm_address        ),
        .i_src_read         ( w_avalon_mm_read           ),
        .i_src_write        ( w_avalon_mm_write          ),
        .i_src_byteenable   ( w_avalon_mm_byteenable     ),
        .i_src_size         ( w_avalon_mm_size           ),
        .i_src_burstbegin   ( w_avalon_mm_burst          ),
        .i_src_writedata    ( w_avalon_mm_write_data     ),
        .o_src_ready        ( w_avalon_mm_ready          ),
        .o_src_readdata     ( w_avalon_mm_read_data      ),
        .o_src_readdatavalid( w_avalon_mm_read_data_valid),
        .i_dst_clk          ( w_ddr2_phy_clock           ),
        .i_dst_rst_n        ( w_ddr2_reset_phy_clk_n     ),
        .o_dst_address      ( w_ddr_local_address        ),
        .o_dst_be           ( w_ddr_local_be             ),
        .o_dst_size         ( w_ddr_local_size           ),
        .o_dst_burstbegin   ( w_ddr_local_burstbegin     ),
        .o_dst_read_req     ( w_ddr_local_read_req       ),
        .o_dst_write_req    ( w_ddr_local_write_req      ),
        .o_dst_wdata        ( w_ddr_local_wdata          ),
        .i_dst_ready        ( w_ddr_local_ready          ),
        .i_dst_rdata        ( w_ddr_local_rdata          ),
        .i_dst_rdata_valid  ( w_ddr_local_rdata_valid    )
    );

    // PCIe BAR0 loopback — intercepts BAR0-addressed TLPs; replays others to ddr_arb
    // BAR0 window: 0xFE00_0000..0xFE00_0FFF (4 KB, non-prefetchable, must match PCIe IP Wizard)
    // Scratchpad: 256 × 32-bit on-chip (1 KB); host write-then-read verifies PCIe path.
    pcie_bar0_loopback_avst
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .BAR0_BASE  ( 32'hFE00_0000    ),               // [P][32] BAR0 base address
        .BAR0_BITS  ( 12               )                // [P]     BAR0 window = 4 KB
    ) u_bar0_lb (
        //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .clk            ( w_core_clk                    ), // [I][ 1] PCIe core clock (125 MHz)
        .rst_n           ( w_pcie_rst_n                   ), // [I][ 1] PCIe domain reset (active-low)
        //----------------------------------------------//-------------------------------
        // PCIe IP RX (from pcie Hard IP)              // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .rx_data        ( w_pcie_avalon_stream_rx_data  ), // [I][64] TLP data from PCIe Hard IP
        .rx_valid       ( w_pcie_avalon_stream_rx_valid ), // [I][ 1] TLP valid
        .rx_sop         ( w_pcie_avalon_stream_rx_sop   ), // [I][ 1] Start-of-packet
        .rx_eop         ( w_pcie_avalon_stream_rx_eop   ), // [I][ 1] End-of-packet
        .rx_err         ( w_pcie_avalon_stream_rx_err   ), // [I][ 1] TLP error
        .rx_ready       ( w_pcie_avalon_stream_rx_ready ), // [O][ 1] Ready (back-pressure to PCIe IP)
        //----------------------------------------------//-------------------------------
        // PCIe IP TX (to pcie Hard IP)                // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .tx_data        ( w_pcie_avalon_stream_tx_data  ), // [O][64] Completion / pass-through TX data
        .tx_valid       ( w_pcie_avalon_stream_tx_valid ), // [O][ 1] TX valid
        .tx_sop         ( w_pcie_avalon_stream_tx_sop   ), // [O][ 1] Start of TX packet
        .tx_eop         ( w_pcie_avalon_stream_tx_eop   ), // [O][ 1] End of TX packet
        .tx_err         ( w_pcie_avalon_stream_tx_err   ), // [O][ 1] TX error
        .tx_ready       ( w_pcie_avalon_stream_tx_ready ), // [I][ 1] PCIe core ready to accept TX
        //----------------------------------------------//-------------------------------
        // Forward RX to ddr_arb Port 2               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .fwd_data       ( bar0_fwd_data                 ), // [O][64] Non-BAR0 TLP data
        .fwd_valid      ( bar0_fwd_valid                ), // [O][ 1] Valid
        .fwd_sop        ( bar0_fwd_sop                  ), // [O][ 1] Start-of-packet
        .fwd_eop        ( bar0_fwd_eop                  ), // [O][ 1] End-of-packet
        .fwd_err        ( bar0_fwd_err                  ), // [O][ 1] Error
        .fwd_ready      ( bar0_fwd_ready                ), // [I][ 1] ddr_arb ready
        //----------------------------------------------//-------------------------------
        // DDR TX from ddr_arb Port 2                 // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .ddr_tx_data    ( bar0_ddr_tx_data              ), // [I][64] ddr_arb CplD data
        .ddr_tx_valid   ( bar0_ddr_tx_valid             ), // [I][ 1] ddr_arb CplD valid
        .ddr_tx_sop     ( bar0_ddr_tx_sop               ), // [I][ 1] ddr_arb CplD start-of-packet
        .ddr_tx_eop     ( bar0_ddr_tx_eop               ), // [I][ 1] ddr_arb CplD end-of-packet
        .ddr_tx_err     ( bar0_ddr_tx_err               ), // [I][ 1] ddr_arb CplD error
        .ddr_tx_ready   ( bar0_ddr_tx_ready             )  // [O][ 1] TX ready (gated by loopback priority)
    );

    // Shared DDR2 Arbiter — CPU AHB data-bus + PCIe DMA → Avalon-MM
    ddr_arb u_ddr_arb
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .clk                ( w_cpu_clk                       ), // [I][ 1] CPU/arbiter clock
        .rst_n               ( w_ddr2_reset_phy_clk_n          ), // [I][ 1] Active-low reset
        //----------------------------------------------//-------------------------------
        // Port 0 — CPU AHB Instruction-Bus            // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .instr_HSEL         ( w_cpu_i_HSEL && (w_cpu_i_HADDR[31:16] != 16'h1FC0) ), // [I][ 1] Select (boot ROM range excluded)
        .instr_HWRITE       ( w_cpu_i_HWRITE                  ), // [I][ 1] Write enable (always 0)
        .instr_HTRANS       ( w_cpu_i_HTRANS                  ), // [I][ 2] Transfer type
        .instr_HSIZE        ( w_cpu_i_HSIZE                   ), // [I][ 3] Transfer size
        .instr_HPROT        ( w_cpu_i_HPROT                   ), // [I][ 4] Protection control
        .instr_HADDR        ( w_cpu_i_HADDR                   ), // [I][32] Fetch address
        .instr_HWDATA       ( w_cpu_i_HWDATA                  ), // [I][32] Write data (unused)
        .instr_HRDATA       ( w_ddr_instr_HRDATA              ), // [O][32] Instruction word
        .instr_HREADY       ( w_ddr_instr_HREADY              ), // [O][ 1] Fetch complete
        //----------------------------------------------//-------------------------------
        // Port 1 — CPU AHB Data-Bus                   // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .cpu_HSEL           ( w_cpu_d_HSEL                    ), // [I][ 1] Select
        .cpu_HWRITE         ( w_cpu_d_HWRITE                  ), // [I][ 1] Write enable
        .cpu_HTRANS         ( w_cpu_d_HTRANS                  ), // [I][ 2] Transfer type
        .cpu_HSIZE          ( w_cpu_d_HSIZE                   ), // [I][ 3] Transfer size
        .cpu_HADDR          ( w_cpu_d_HADDR                   ), // [I][32] Address
        .cpu_HWDATA         ( w_cpu_d_HWDATA                  ), // [I][32] Write data
        .cpu_HRDATA         ( w_cpu_d_HRDATA                  ), // [O][32] Read data
        .cpu_HREADY         ( w_cpu_d_HREADY                  ), // [O][ 1] Ready
        //----------------------------------------------//-------------------------------
        // Port 2 — PCIe Avalon-ST                     // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .pcie_rx_data       ( bar0_fwd_data              ), // [I][64] Non-BAR0 TLP data (from u_bar0_lb)
        .pcie_rx_valid      ( bar0_fwd_valid             ), // [I][ 1] TLP valid
        .pcie_rx_sop        ( bar0_fwd_sop               ), // [I][ 1] Start of TLP
        .pcie_rx_eop        ( bar0_fwd_eop               ), // [I][ 1] End of TLP
        .pcie_rx_err        ( bar0_fwd_err               ), // [I][ 1] TLP error
        .pcie_rx_ready      ( bar0_fwd_ready             ), // [O][ 1] Ready to accept
        .pcie_tx_data       ( bar0_ddr_tx_data           ), // [O][64] CplD data (to u_bar0_lb TX mux)
        .pcie_tx_valid      ( bar0_ddr_tx_valid          ), // [O][ 1] CplD valid
        .pcie_tx_sop        ( bar0_ddr_tx_sop            ), // [O][ 1] CplD start-of-packet
        .pcie_tx_eop        ( bar0_ddr_tx_eop            ), // [O][ 1] CplD end-of-packet
        .pcie_tx_err        ( bar0_ddr_tx_err            ), // [O][ 1] CplD error
        .pcie_tx_ready      ( bar0_ddr_tx_ready          ), // [I][ 1] PCIe core ready to accept
        //----------------------------------------------//-------------------------------
        // Avalon-MM Interface                          // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .avl_address        ( w_avalon_mm_address             ), // [O][24] Byte address
        .avl_read           ( w_avalon_mm_read                ), // [O][ 1] Read request
        .avl_write          ( w_avalon_mm_write               ), // [O][ 1] Write request
        .avl_byteenable     ( w_avalon_mm_byteenable          ), // [O][ 8] Byte enables
        .avl_size           ( w_avalon_mm_size                ), // [O][ 1] Burst size
        .avl_burstbegin     ( w_avalon_mm_burst               ), // [O][ 1] Burst begin
        .avl_writedata      ( w_avalon_mm_write_data          ), // [O][64] Write data
        .avl_ready          ( w_avalon_mm_ready               ), // [I][ 1] Controller ready
        .avl_readdata       ( w_avalon_mm_read_data           ), // [I][64] Read data
        .avl_readdatavalid  ( w_avalon_mm_read_data_valid     )  // [I][ 1] Read data valid
    );

    // Peripheral Subsystem (AHB slave on CPU p_* port)
    // Address window: 0x1000_0000..0x1000_FFFF (64 KB, decoded inside mips32_1x2)
    periph_top #(
        //-------------------------------//--------------------------------------------------
        // Parameters                    // Descriptions
        //-------------------------------//--------------------------------------------------
        .A  ( 32 ),                     // AHB address width
        .D  ( 32 )                      // AHB data width
    ) u_periph (
        //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .clk        ( w_cpu_clk           ), // [I][ 1] System clock (DDR half-rate clock)
        .rst_n       ( w_cpu_rst_n          ), // [I][ 1] Active-low reset
        //----------------------------------------------//-------------------------------
        // AHB Slave Port (from CPU p_*)                // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .HSEL       ( w_cpu_p_HSEL        ), // [I][ 1] Select
        .HWRITE     ( w_cpu_p_HWRITE      ), // [I][ 1] Write enable
        .HTRANS     ( w_cpu_p_HTRANS      ), // [I][ 2] Transfer type
        .HSIZE      ( w_cpu_p_HSIZE       ), // [I][ 3] Transfer size
        .HADDR      ( w_cpu_p_HADDR       ), // [I][32] Address
        .HWDATA     ( w_cpu_p_HWDATA      ), // [I][32] Write data
        .HRDATA     ( w_cpu_p_HRDATA      ), // [O][32] Read data
        .HREADY     ( w_cpu_p_HREADY      ), // [O][ 1] Ready
        //----------------------------------------------//-------------------------------
        // External Peripheral I/O                      // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .gpio_out     ( w_gpio_out          ), // [O][32] GPIO output data
        .gpio_oe      ( w_gpio_oe           ), // [O][32] GPIO output enable
        .gpio_in      ( w_gpio_in           ), // [I][32] GPIO input data
        .uart0_txd    ( O_UART0_TXD         ), // [O][ 1] UART0 TXD (top-level port)
        .uart0_rxd    ( I_UART0_RXD         ), // [I][ 1] UART0 RXD (top-level port)
        .uart0_irq    ( w_uart0_irq         ), // [O][ 1] UART0 RX interrupt
        .timer0_irq   ( w_timer0_irq        ), // [O][ 1] Timer0 interrupt
        .cpu_irq      ( w_cpu_irq           )  // [O][ 6] hw_irq bus to CPU
    );

    // Instruction-bus Boot ROM (serves 0x1FC0_0000..0x1FC0_FFFF for CPU instruction fetches)
    // The CPU's i_* bus mux (above) routes these fetches here instead of to ddr_arb.
    boot_rom_ahb #(
        .A        ( 32             ),
        .D        ( 32             ),
        .HEX_FILE ( "../../../../../iadtm_ip/units/cpu/mips32_1x2/hdl/boot_rom.hex" )
    ) u_boot_rom_instr (
        .clk    ( w_cpu_clk             ),
        .rst_n   ( w_cpu_rst_n            ),
        .HSEL   ( w_i_boot_live         ),   // Active only when boot ROM range is addressed
        .HWRITE ( w_cpu_i_HWRITE        ),
        .HTRANS ( w_cpu_i_HTRANS        ),
        .HSIZE  ( w_cpu_i_HSIZE         ),
        .HADDR  ( w_cpu_i_HADDR         ),
        .HWDATA ( w_cpu_i_HWDATA        ),
        .HRDATA ( w_boot_instr_HRDATA   ),
        .HREADY (                       )    // Always 1; w_cpu_i_HREADY mux handles this
    );

    // 4-core MIPS32 CPU Complex
    // Memory map (data bus decoder, inside mips32_1x2):
    //   0x1FC0_0000..0x1FC0_FFFF  Boot ROM    64 KB (boot_rom.hex — UART banner + DDR probe)
    //   0x1000_0000..0x1000_FFFF  Peripherals 64 KB (p_* port)
    //   0x8000_0000..0x8FFF_FFFF  DDR2       256 MB (d_* port → AHB-to-Avalon-MM bridge)
    mips32_1x2
    #(  //-------------------------------//--------------------------------------------------
        // Parameters                    // Descriptions
        //-------------------------------//--------------------------------------------------       
     .NUM_CORES  (  2 ),                     // 2 cores (EP4CGX75 capacity)
     .BOOT_ROM_HEX_FILE ( "../../../../../iadtm_ip/units/cpu/mips32_1x2/hdl/boot_rom.hex" ),
        .A          ( 32 ),                     // AHB address width
        .D          ( 32 ),                     // AHB data width
        .O          (  5 ))                      // GPR / coprocessor register address width
    u_cpu
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .cpu_clk      ( w_cpu_clk           ), // [I][ 1] CPU clock (DDR half-rate clock)
        .cpu_rst_n     ( w_cpu_rst_n          ), // [I][ 1] Active-low reset
        .core_enable  ( 2'b11               ), // [I][ 2] Start both cores
        //----------------------------------------------//-------------------------------
        // Instruction-Bus AHB Master (→ stub)          // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .i_HSEL     ( w_cpu_i_HSEL        ), // [O][ 1] Select
        .i_HWRITE   ( w_cpu_i_HWRITE      ), // [O][ 1] Write enable
        .i_HTRANS   ( w_cpu_i_HTRANS      ), // [O][ 2] Transfer type
        .i_HSIZE    ( w_cpu_i_HSIZE       ), // [O][ 3] Transfer size
        .i_HPROT    ( w_cpu_i_HPROT       ), // [O][ 4] Protection
        .i_HADDR    ( w_cpu_i_HADDR       ), // [O][32] Address
        .i_HWDATA   ( w_cpu_i_HWDATA      ), // [O][32] Write data
        .i_HRDATA   ( w_cpu_i_HRDATA      ), // [I][32] Read data
        .i_HREADY   ( w_cpu_i_HREADY      ), // [I][ 1] Ready
        //----------------------------------------------//-------------------------------
        // Data DDR AHB Master (→ AHB-to-Avalon-MM bridge stub) // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .d_HSEL     ( w_cpu_d_HSEL        ), // [O][ 1] Select
        .d_HWRITE   ( w_cpu_d_HWRITE      ), // [O][ 1] Write enable
        .d_HTRANS   ( w_cpu_d_HTRANS      ), // [O][ 2] Transfer type
        .d_HSIZE    ( w_cpu_d_HSIZE       ), // [O][ 3] Transfer size
        .d_HADDR    ( w_cpu_d_HADDR       ), // [O][32] Address
        .d_HWDATA   ( w_cpu_d_HWDATA      ), // [O][32] Write data
        .d_HRDATA   ( w_cpu_d_HRDATA      ), // [I][32] Read data
        .d_HREADY   ( w_cpu_d_HREADY      ), // [I][ 1] Ready
        //----------------------------------------------//-------------------------------
        // Peripheral AHB Master (→ stub)               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .p_HSEL     ( w_cpu_p_HSEL        ), // [O][ 1] Select
        .p_HWRITE   ( w_cpu_p_HWRITE      ), // [O][ 1] Write enable
        .p_HTRANS   ( w_cpu_p_HTRANS      ), // [O][ 2] Transfer type
        .p_HSIZE    ( w_cpu_p_HSIZE       ), // [O][ 3] Transfer size
        .p_HADDR    ( w_cpu_p_HADDR       ), // [O][32] Address
        .p_HWDATA   ( w_cpu_p_HWDATA      ), // [O][32] Write data
        .p_HRDATA   ( w_cpu_p_HRDATA      ), // [I][32] Read data
        .p_HREADY   ( w_cpu_p_HREADY      ), // [I][ 1] Ready
        .hw_irq     ( w_cpu_irq           )  // [I][ 6] Hardware interrupts (from periph_top)
    );

endmodule : fpga_top
