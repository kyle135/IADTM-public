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
    input  wire        clk_25p00MHz_p,      // M21  — 25 MHz diff+ → DDR2 PLL reference
    input  wire        clk_25p00MHz_n,      // AA12 — 25 MHz diff-
    input  wire        clk_27p00MHz,        // J10  — 27 MHz SE → GXB cal / reconfig
    //--------------------------------------//-------------------------------------------
    // DDR2 Physical Interface              // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [12:0] ddr2_addr,           // DDR2 address
    output wire [ 1:0] ddr2_ba,             // DDR2 bank address
    output wire        ddr2_cas_n,          // DDR2 column address strobe
    output wire        ddr2_cke,            // DDR2 clock enable
    inout  wire        ddr2_clk,            // DDR2 differential clock positive (bidir atom)
    inout  wire        ddr2_clk_n,          // DDR2 differential clock negative (bidir atom)
    output wire        ddr2_cs_n,           // DDR2 chip select
    output wire [ 7:0] ddr2_dm,             // DDR2 data mask
    inout  wire [63:0] ddr2_dq,             // DDR2 data
    inout  wire        ddr2_dqs,            // DDR2 data strobe
    output wire        ddr2_odt,            // DDR2 on-die termination
    output wire        ddr2_ras_n,          // DDR2 row address strobe
    output wire        ddr2_we_n,           // DDR2 write enable
    //--------------------------------------//-------------------------------------------
    // PCIe Gen1 x4 — Cyclone IV GX Hard IP // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        refclk,              // M11  — 100 MHz diff+ PCIe REFCLK
    input  wire        refclk_n,            // N11  — 100 MHz diff- (Quartus assigns N-side)
    input  wire        pcie_rst,            // K10  — Active-low PERST# from edge connector
    input  wire [ 3:0] pcie_rx,             // GXB HSSI RX lanes 0..3 (P-side)
    output wire [ 3:0] pcie_tx,             // GXB HSSI TX lanes 0..3 (P-side)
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
    input  wire        k2,                  // Active-low button — DDR2 global_reset_n
    input  wire        k3,                  // Active-low button — spare
    output wire        led4,                // AB3  — DDR2 init done        (active high)
    output wire        led5,                // W4   — PCIe link up          (active high)
    output wire        led6,                // Y4   — DDR2 PHY ready        (active high)
    output wire        led7                 // AA4  — Heartbeat (~0.75 Hz)  (active high)
);

    //-----------------------------------------------------------------------------------
    // Internal Signals — Clocks
    //-----------------------------------------------------------------------------------
    // DDR2 ALTMEMPHY clock outputs          //-------------------------------------------
    wire        ddr2_phy_clock;             // ~100 MHz PHY clock from ALTMEMPHY
    wire        ddr2_aux_full_rate_clk;     // 200 MHz auxiliary clock from ALTMEMPHY
    wire        ddr2_aux_half_rate_clk;     // 100 MHz auxiliary clock from ALTMEMPHY
    // PCIe Hard IP clock                   //-------------------------------------------
    wire        core_clk;                   // 125 MHz core_clk_out from PCIe Hard IP

    //-----------------------------------------------------------------------------------
    // Internal Signals — DDR2 Status / Reset
    //-----------------------------------------------------------------------------------
    wire        ddr2_init_done;             // ALTMEMPHY local_init_done
    wire        ddr2_reset_phy_clk_n;       // ALTMEMPHY reset_phy_clk_n (PHY domain)
    wire        ddr2_reset_request_n;       // ALTMEMPHY reset_request_n

    //-----------------------------------------------------------------------------------
    // Internal Signals — DDR2 Avalon-MM Interface
    //-----------------------------------------------------------------------------------
    wire [23:0] avalon_mm_address;          // Byte address to DDR2 controller
    wire        avalon_mm_read;             // Read request strobe
    wire [63:0] avalon_mm_read_data;        // Read data from DDR2 controller
    wire        avalon_mm_read_data_valid;  // Read data valid qualifier
    wire        avalon_mm_ready;            // Controller ready (inverse of waitrequest)
    wire        avalon_mm_size;             // Burst size (encoded binary)
    wire [ 7:0] avalon_mm_byteenable;       // Byte enables for write masking
    wire [63:0] avalon_mm_write_data;       // Write data to DDR2 controller
    wire        avalon_mm_write;            // Write request strobe
    wire        avalon_mm_burst;            // Burst-begin strobe (first cycle of burst)

    //-----------------------------------------------------------------------------------
    // Internal Signals — PCIe Avalon-ST Interface
    //-----------------------------------------------------------------------------------
    // RX path (PCIe core → application)    //-------------------------------------------
    wire        pcie_avalon_stream_rx_ready;// Application asserts when ready to accept
    wire        pcie_avalon_stream_rx_valid;// Core asserts when rx_data is valid
    wire [63:0] pcie_avalon_stream_rx_data; // Receive TLP data bus (64-bit)
    wire        pcie_avalon_stream_rx_sop;  // Start-of-packet qualifier
    wire        pcie_avalon_stream_rx_eop;  // End-of-packet qualifier
    wire        pcie_avalon_stream_rx_err;  // Uncorrectable ECC error in RX buffer
    wire        pcie_avalon_stream_mask;    // Application mask — stop non-posted requests
    // TX path (application → PCIe core)    //-------------------------------------------
    wire        pcie_avalon_stream_tx_ready;// Core asserts when ready to accept TX TLP
    wire        pcie_avalon_stream_tx_valid;// Application asserts when tx_data is valid
    wire [63:0] pcie_avalon_stream_tx_data; // Transmit TLP data bus (64-bit)
    wire        pcie_avalon_stream_tx_sop;  // Start-of-packet qualifier
    wire        pcie_avalon_stream_tx_eop;  // End-of-packet qualifier
    wire        pcie_avalon_stream_tx_err;  // Error on transmitted TLP

    //-----------------------------------------------------------------------------------
    // Internal Signals — PCIe Status / Interrupts
    //-----------------------------------------------------------------------------------
    wire [ 4:0] pcie_ltssm;                 // LTSSM state encoding from PCIe Hard IP
    wire        pcie_link_up;               // Derived: LTSSM == 5'h0F (L0 state)
    wire        pcie_app_msi_req;           // Application MSI request
    wire [ 2:0] pcie_app_msi_tc;            // Application MSI traffic class
    wire [ 4:0] pcie_app_msi_num;           // Application MSI offset number
    wire [ 4:0] pcie_pex_msi_num;           // Power management MSI number
    wire        pcie_app_int_sts;           // Legacy interrupt control

    //-----------------------------------------------------------------------------------
    // Internal Signals — PCIe GXB Reconfiguration (Altera-specific)
    //-----------------------------------------------------------------------------------
    wire [ 4:0] pcie_reconfig_fromgxb;      // GXB reconfig status to reconfiguration block
    wire [ 3:0] pcie_reconfig_togxb;        // Reconfig block control to GXB

    //-----------------------------------------------------------------------------------
    // Internal Signals — Heartbeat
    //-----------------------------------------------------------------------------------
    reg  [26:0] heartbeat_cnt = 27'd0;      // ~0.75 Hz heartbeat counter
    //-----------------------------------------------------------------------------------
    // Internal Signals — CPU Complex (mips32_1x4)
    //-----------------------------------------------------------------------------------
    wire        cpu_clk;                    // CPU clock (= ddr2_phy_clock)
    wire        cpu_rstn;                   // CPU reset, active low (= ddr2_reset_phy_clk_n)
    // Instruction-bus AHB master           //-------------------------------------------
    wire        cpu_i_HSEL;
    wire        cpu_i_HWRITE;
    wire [ 1:0] cpu_i_HTRANS;
    wire [ 2:0] cpu_i_HSIZE;
    wire [ 3:0] cpu_i_HPROT;
    wire [31:0] cpu_i_HADDR;
    wire [31:0] cpu_i_HWDATA;
    wire [31:0] cpu_i_HRDATA;
    wire        cpu_i_HREADY;
    // Data DDR AHB master                  //-------------------------------------------
    wire        cpu_d_HSEL;
    wire        cpu_d_HWRITE;
    wire [ 1:0] cpu_d_HTRANS;
    wire [ 2:0] cpu_d_HSIZE;
    wire [31:0] cpu_d_HADDR;
    wire [31:0] cpu_d_HWDATA;
    wire [31:0] cpu_d_HRDATA;
    wire        cpu_d_HREADY;
    // Peripheral AHB master                //-------------------------------------------
    wire        cpu_p_HSEL;
    wire        cpu_p_HWRITE;
    wire [ 1:0] cpu_p_HTRANS;
    wire [ 2:0] cpu_p_HSIZE;
    wire [31:0] cpu_p_HADDR;
    wire [31:0] cpu_p_HWDATA;
    wire [31:0] cpu_p_HRDATA;
    wire        cpu_p_HREADY;
    // Peripheral external I/O (no top-level ports yet; tied off internally)
    wire [31:0] gpio_out;                       // GPIO output data (unused)
    wire [31:0] gpio_oe;                        // GPIO output enable (unused)
    wire [31:0] gpio_in;                        // GPIO input data
    wire        uart0_txd;                      // UART0 TXD (unused)
    wire        uart0_rxd;                      // UART0 RXD
    wire        timer0_irq;                     // Timer0 interrupt (unused)
    assign gpio_in   = 32'd0;                   // No GPIO inputs connected
    assign uart0_rxd = 1'b1;                    // UART idle line

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // PCIe link-up indicator — LTSSM L0 state (0x0F)
    assign pcie_link_up = (pcie_ltssm == 5'h0F);

    // DDR shared access — CPU + PCIe connected via ddr_arb (u_ddr_arb below) //----------
    assign pcie_avalon_stream_mask      = 1'b0;     // Do not mask non-posted requests
    assign pcie_app_msi_req             = 1'b0;     // No MSI requests
    assign pcie_app_msi_tc              = 3'd0;     // MSI traffic class zero
    assign pcie_app_msi_num             = 5'd0;     // MSI offset number zero
    assign pcie_pex_msi_num             = 5'd0;     // PM MSI number zero
    assign pcie_app_int_sts             = 1'b0;     // No legacy interrupts
    assign pcie_reconfig_togxb          = 4'd0;     // GXB reconfig bus idle
    // CPU clock / reset (synchronous to DDR PHY clock domain)    //--------------------
    assign cpu_clk  = ddr2_phy_clock;              // CPU runs in DDR PHY clock domain
    assign cpu_rstn = ddr2_reset_phy_clk_n;        // Deassert when DDR PHY is ready
    // CPU instruction-bus — driven by ddr_arb Port 0 (u_ddr_arb below)
    // CPU peripheral-bus — driven by periph_top instance below

    // LED Status — active high (4 LEDs)            //-----------------------------------
    assign led4 = ddr2_init_done;                   // AB3 DDR2 calibration complete
    assign led5 = pcie_link_up;                     // W4  PCIe link up (LTSSM L0)
    assign led6 = ddr2_reset_phy_clk_n;             // Y4  DDR2 PHY out of reset
    assign led7 = heartbeat_cnt[26];                // AA4 Heartbeat (~0.75 Hz)

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge ddr2_phy_clock) begin
        heartbeat_cnt <= heartbeat_cnt + 27'd1;
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------

    // DDR2 SDRAM Controller (Altera ALTMEMPHY — generated via IP Catalog)
    // Link width: 64-bit data, 512 MB, DDR2-667
    DDR2 u_ddr2_controller
    (   //----------------------------------------------//-------------------------------
        // Globals                                      // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .pll_ref_clk            ( clk_25p00MHz_p        ), // [I][ 1] 25 MHz PLL reference clock (diff+)
        .global_reset_n         ( k2                    ), // [I][ 1] Async reset, active low (k2 button)
        .soft_reset_n           ( 1'b1                  ), // [I][ 1] Sync reset (permanently deasserted)
        .phy_clk                ( ddr2_phy_clock        ), // [O][ 1] PHY clock (~100 MHz)
        .reset_phy_clk_n        ( ddr2_reset_phy_clk_n  ), // [O][ 1] PHY clock domain reset, active low
        .aux_full_rate_clk      ( ddr2_aux_full_rate_clk), // [O][ 1] 200 MHz auxiliary clock
        .aux_half_rate_clk      ( ddr2_aux_half_rate_clk), // [O][ 1] 100 MHz auxiliary clock
        .reset_request_n        ( ddr2_reset_request_n  ), // [O][ 1] Reset request to system, active low
        //----------------------------------------------//-------------------------------
        // Avalon-MM Interface                          // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .local_ready            ( avalon_mm_ready       ), // [O][ 1] Controller ready (waitrequest inverse)
        .local_address          ( avalon_mm_address     ), // [I][24] Byte address
        .local_be               ( avalon_mm_byteenable  ), // [I][ 8] Byte enables for write masking
        .local_size             ( avalon_mm_size        ), // [I][ 1] Burst size (encoded binary)
        .local_burstbegin       ( avalon_mm_burst       ), // [I][ 1] Burst-begin strobe
        .local_read_req         ( avalon_mm_read        ), // [I][ 1] Read request strobe
        .local_rdata            ( avalon_mm_read_data   ), // [O][64] Read data from controller
        .local_rdata_valid      ( avalon_mm_read_data_valid ), // [O][ 1] Read data valid qualifier
        .local_write_req        ( avalon_mm_write       ), // [I][ 1] Write request strobe
        .local_wdata            ( avalon_mm_write_data  ), // [I][64] Write data to controller
        .local_init_done        ( ddr2_init_done        ), // [O][ 1] Memory initialisation complete
        .local_refresh_ack      (                       ), // [O][ 1] Refresh acknowledge (unused)
        //----------------------------------------------//-------------------------------
        // CSR Interface (unused — tied off)            // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .csr_write_req          ( 1'b0                  ), // [I][ 1] CSR write request
        .csr_read_req           ( 1'b0                  ), // [I][ 1] CSR read request
        .csr_addr               ( 16'd0                 ), // [I][16] CSR address
        .csr_be                 (  4'd0                 ), // [I][ 4] CSR byte enables
        .csr_wdata              ( 32'd0                 ), // [I][32] CSR write data
        .csr_burst_count        (  1'b0                 ), // [I][ 1] CSR burst count
        .csr_beginbursttransfer (  1'b0                 ), // [I][ 1] CSR burst begin
        .csr_waitrequest        (                       ), // [O][ 1] CSR wait request
        .csr_rdata              (                       ), // [O][32] CSR read data
        //----------------------------------------------//-------------------------------
        // DDR2 Physical                                // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .mem_odt                ( ddr2_odt              ), // [O][ 1] On-die termination
        .mem_cs_n               ( ddr2_cs_n             ), // [O][ 1] Chip select, active low
        .mem_cke                ( ddr2_cke              ), // [O][ 1] Clock enable
        .mem_addr               ( ddr2_addr             ), // [O][13] Row/column address
        .mem_ba                 ( ddr2_ba               ), // [O][ 2] Bank address
        .mem_ras_n              ( ddr2_ras_n            ), // [O][ 1] Row address strobe, active low
        .mem_cas_n              ( ddr2_cas_n            ), // [O][ 1] Column address strobe, active low
        .mem_we_n               ( ddr2_we_n             ), // [O][ 1] Write enable, active low
        .mem_dm                 ( ddr2_dm               ), // [O][ 8] Data mask
        .mem_clk                ( ddr2_clk              ), // [B][ 1] DDR2 clock positive (bidir atom)
        .mem_clk_n              ( ddr2_clk_n            ), // [B][ 1] DDR2 clock negative (bidir atom)
        .mem_dq                 ( ddr2_dq               ), // [B][64] DDR2 data bus
        .mem_dqs                ( ddr2_dqs              )  // [B][ 1] DDR2 data strobe
    );

    // PCIe Gen1 x4 Endpoint — IP Compiler for PCI Express (Hard IP block)
    // Reference: Altera IP Compiler for PCI Express User Guide, Figure B-2
    //   (Avalon-ST descriptor data interface, 64-bit, 125 MHz core_clk)
    // .------------.---------------.------------------.-----------.--------------..
    // | Link Width | Max Link Rate | Avalon-ST Width  | core_clk  | core_clk_out |
    // :------------+---------------+------------------+-----------+--------------:
    // | x4         | Gen1          | 64-bit           | 125 MHz   | 125 MHz      |
    // '------------'---------------'------------------'-----------'--------------'
    PCIe u_pcie_x4
    (   //----------------------------------------------//-------------------------------
        // Physical Clock Signals                       // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .refclk                 ( refclk                ), // [I][ 1] 100 MHz PCIe reference clock (P-side)
        .pld_clk                ( core_clk              ), // [I][ 1] Application layer clock (drive from core_clk_out)
        .core_clk_out           ( core_clk              ), // [O][ 1] 125 MHz fixed-frequency core clock
        //----------------------------------------------//-------------------------------
        // Avalon-ST RX Port (64-bit)                   // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .rx_st_ready0           ( pcie_avalon_stream_rx_ready ), // [I][ 1] Application ready to accept TLPs
        .rx_st_valid0           ( pcie_avalon_stream_rx_valid ), // [O][ 1] Core presents valid RX TLP data
        .rx_st_data0            ( pcie_avalon_stream_rx_data  ), // [O][64] Receive TLP data bus
        .rx_st_sop0             ( pcie_avalon_stream_rx_sop   ), // [O][ 1] Start of TLP packet
        .rx_st_eop0             ( pcie_avalon_stream_rx_eop   ), // [O][ 1] End of TLP packet
        .rx_st_err0             ( pcie_avalon_stream_rx_err   ), // [O][ 1] Uncorrectable ECC error in RX buffer
        .rx_st_be0              (                             ), // [O][ 8] Byte enables for RX TLP (unused)
        .rx_st_mask0            ( pcie_avalon_stream_mask     ), // [I][ 1] Mask non-posted requests
        .rx_st_bardec0          (                             ), // [O][ 8] BAR decoded bits for TLP (unused)
        //----------------------------------------------//-------------------------------
        // Avalon-ST TX Port (64-bit)                   // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .tx_st_ready0           ( pcie_avalon_stream_tx_ready ), // [O][ 1] Core ready to accept TX TLPs
        .tx_st_valid0           ( pcie_avalon_stream_tx_valid ), // [I][ 1] Application presents valid TX TLP
        .tx_st_data0            ( pcie_avalon_stream_tx_data  ), // [I][64] Transmit TLP data bus
        .tx_st_sop0             ( pcie_avalon_stream_tx_sop   ), // [I][ 1] Start of TLP packet
        .tx_st_eop0             ( pcie_avalon_stream_tx_eop   ), // [I][ 1] End of TLP packet
        .tx_st_err0             ( pcie_avalon_stream_tx_err   ), // [I][ 1] Error flag on transmitted TLP
        .tx_fifo_full0          (                             ), // [O][ 1] TX adapter FIFO full (unused)
        .tx_fifo_empty0         (                             ), // [O][ 1] TX adapter FIFO empty (unused)
        .tx_fifo_rdptr0         (                             ), // [O][ 4] TX FIFO read pointer (unused)
        .tx_fifo_wrptr0         (                             ), // [O][ 4] TX FIFO write pointer (unused)
        .tx_cred0               (                             ), // [O][36] Available TX credits (unused)
        //----------------------------------------------//-------------------------------
        // Reset and Training Signals                   // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .npor                   ( pcie_rst              ), // [I][ 1] Async active-low power-on reset (PERST#)
        .srst                   ( 1'b0                  ), // [I][ 1] Sync datapath reset (deasserted)
        .crst                   ( 1'b0                  ), // [I][ 1] Sync configuration reset (deasserted)
        .ltssm                  ( pcie_ltssm            ), // [O][ 5] LTSSM state encoding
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
        .app_msi_req            ( pcie_app_msi_req      ), // [I][ 1] Application MSI request
        .app_msi_ack            (                       ), // [O][ 1] MSI acknowledge (unused)
        .app_msi_tc             ( pcie_app_msi_tc       ), // [I][ 3] MSI traffic class
        .app_msi_num            ( pcie_app_msi_num      ), // [I][ 5] MSI offset number
        .pex_msi_num            ( pcie_pex_msi_num      ), // [I][ 5] Power management MSI number
        .app_int_sts            ( pcie_app_int_sts      ), // [I][ 1] Legacy interrupt assert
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
        .reconfig_fromgxb       ( pcie_reconfig_fromgxb ), // [O][ 5] GXB status to reconfig block
        .reconfig_togxb         ( pcie_reconfig_togxb   ), // [I][ 4] Reconfig block control to GXB
        .reconfig_clk           ( clk_27p00MHz          ), // [I][ 1] Reconfig controller clock (27 MHz)
        .cal_blk_clk            ( clk_27p00MHz          ), // [I][ 1] GXB calibration block clock (27 MHz)
        .fixedclk_serdes        ( core_clk              ), // [I][ 1] 125 MHz free-running serdes clock
        .busy_altgxb_reconfig   ( 1'b0                  ), // [I][ 1] Reconfig controller busy (deasserted)
        .pll_powerdown          ( 1'b0                  ), // [I][ 1] PLL power down (deasserted)
        .gxb_powerdown          ( 1'b0                  ), // [I][ 1] GXB power down (deasserted)
        //----------------------------------------------//-------------------------------
        // GXB Serial Interface                         // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .tx_out0                ( pcie_tx[0]            ), // [O][ 1] PCIe TX lane 0 (P-side)
        .tx_out1                ( pcie_tx[1]            ), // [O][ 1] PCIe TX lane 1 (P-side)
        .tx_out2                ( pcie_tx[2]            ), // [O][ 1] PCIe TX lane 2 (P-side)
        .tx_out3                ( pcie_tx[3]            ), // [O][ 1] PCIe TX lane 3 (P-side)
        .rx_in0                 ( pcie_rx[0]            ), // [I][ 1] PCIe RX lane 0 (P-side)
        .rx_in1                 ( pcie_rx[1]            ), // [I][ 1] PCIe RX lane 1 (P-side)
        .rx_in2                 ( pcie_rx[2]            ), // [I][ 1] PCIe RX lane 2 (P-side)
        .rx_in3                 ( pcie_rx[3]            )  // [I][ 1] PCIe RX lane 3 (P-side)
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

    // Shared DDR2 Arbiter — CPU AHB data-bus + PCIe DMA → Avalon-MM
    ddr_arb u_ddr_arb
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .clk                ( ddr2_phy_clock                ), // [I][ 1] DDR PHY clock
        .rstn               ( ddr2_reset_phy_clk_n          ), // [I][ 1] Active-low reset
        //----------------------------------------------//-------------------------------
        // Port 0 — CPU AHB Instruction-Bus            // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .instr_HSEL         ( cpu_i_HSEL                    ), // [I][ 1] Select
        .instr_HWRITE       ( cpu_i_HWRITE                  ), // [I][ 1] Write enable (always 0)
        .instr_HTRANS       ( cpu_i_HTRANS                  ), // [I][ 2] Transfer type
        .instr_HSIZE        ( cpu_i_HSIZE                   ), // [I][ 3] Transfer size
        .instr_HPROT        ( cpu_i_HPROT                   ), // [I][ 4] Protection control
        .instr_HADDR        ( cpu_i_HADDR                   ), // [I][32] Fetch address
        .instr_HWDATA       ( cpu_i_HWDATA                  ), // [I][32] Write data (unused)
        .instr_HRDATA       ( cpu_i_HRDATA                  ), // [O][32] Instruction word
        .instr_HREADY       ( cpu_i_HREADY                  ), // [O][ 1] Fetch complete
        //----------------------------------------------//-------------------------------
        // Port 1 — CPU AHB Data-Bus                   // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .cpu_HSEL           ( cpu_d_HSEL                    ), // [I][ 1] Select
        .cpu_HWRITE         ( cpu_d_HWRITE                  ), // [I][ 1] Write enable
        .cpu_HTRANS         ( cpu_d_HTRANS                  ), // [I][ 2] Transfer type
        .cpu_HSIZE          ( cpu_d_HSIZE                   ), // [I][ 3] Transfer size
        .cpu_HADDR          ( cpu_d_HADDR                   ), // [I][32] Address
        .cpu_HWDATA         ( cpu_d_HWDATA                  ), // [I][32] Write data
        .cpu_HRDATA         ( cpu_d_HRDATA                  ), // [O][32] Read data
        .cpu_HREADY         ( cpu_d_HREADY                  ), // [O][ 1] Ready
        //----------------------------------------------//-------------------------------
        // Port 2 — PCIe Avalon-ST                     // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .pcie_rx_data       ( pcie_avalon_stream_rx_data    ), // [I][64] TLP data from PCIe core
        .pcie_rx_valid      ( pcie_avalon_stream_rx_valid   ), // [I][ 1] TLP valid
        .pcie_rx_sop        ( pcie_avalon_stream_rx_sop     ), // [I][ 1] Start of TLP
        .pcie_rx_eop        ( pcie_avalon_stream_rx_eop     ), // [I][ 1] End of TLP
        .pcie_rx_err        ( pcie_avalon_stream_rx_err     ), // [I][ 1] TLP error
        .pcie_rx_ready      ( pcie_avalon_stream_rx_ready   ), // [O][ 1] Ready to accept
        .pcie_tx_data       ( pcie_avalon_stream_tx_data    ), // [O][64] Completion TLP data
        .pcie_tx_valid      ( pcie_avalon_stream_tx_valid   ), // [O][ 1] Completion TLP valid
        .pcie_tx_sop        ( pcie_avalon_stream_tx_sop     ), // [O][ 1] Start of completion TLP
        .pcie_tx_eop        ( pcie_avalon_stream_tx_eop     ), // [O][ 1] End of completion TLP
        .pcie_tx_err        ( pcie_avalon_stream_tx_err     ), // [O][ 1] Completion TLP error
        .pcie_tx_ready      ( pcie_avalon_stream_tx_ready   ), // [I][ 1] PCIe core ready to accept
        //----------------------------------------------//-------------------------------
        // Avalon-MM Interface                          // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .avl_address        ( avalon_mm_address             ), // [O][24] Byte address
        .avl_read           ( avalon_mm_read                ), // [O][ 1] Read request
        .avl_write          ( avalon_mm_write               ), // [O][ 1] Write request
        .avl_byteenable     ( avalon_mm_byteenable          ), // [O][ 8] Byte enables
        .avl_size           ( avalon_mm_size                ), // [O][ 1] Burst size
        .avl_burstbegin     ( avalon_mm_burst               ), // [O][ 1] Burst begin
        .avl_writedata      ( avalon_mm_write_data          ), // [O][64] Write data
        .avl_ready          ( avalon_mm_ready               ), // [I][ 1] Controller ready
        .avl_readdata       ( avalon_mm_read_data           ), // [I][64] Read data
        .avl_readdatavalid  ( avalon_mm_read_data_valid     )  // [I][ 1] Read data valid
    );

    // Peripheral Subsystem (AHB slave on CPU p_* port)
    // Address window: 0x1000_0000..0x1000_FFFF (64 KB, decoded inside mips32_1x4)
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
        .clk        ( cpu_clk           ), // [I][ 1] System clock (ddr2_phy_clock)
        .rstn       ( cpu_rstn          ), // [I][ 1] Active-low reset
        //----------------------------------------------//-------------------------------
        // AHB Slave Port (from CPU p_*)                // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .HSEL       ( cpu_p_HSEL        ), // [I][ 1] Select
        .HWRITE     ( cpu_p_HWRITE      ), // [I][ 1] Write enable
        .HTRANS     ( cpu_p_HTRANS      ), // [I][ 2] Transfer type
        .HSIZE      ( cpu_p_HSIZE       ), // [I][ 3] Transfer size
        .HADDR      ( cpu_p_HADDR       ), // [I][32] Address
        .HWDATA     ( cpu_p_HWDATA      ), // [I][32] Write data
        .HRDATA     ( cpu_p_HRDATA      ), // [O][32] Read data
        .HREADY     ( cpu_p_HREADY      ), // [O][ 1] Ready
        //----------------------------------------------//-------------------------------
        // External Peripheral I/O                      // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .gpio_out   ( gpio_out          ), // [O][32] GPIO output data
        .gpio_oe    ( gpio_oe           ), // [O][32] GPIO output enable
        .gpio_in    ( gpio_in           ), // [I][32] GPIO input data
        .uart0_txd  ( uart0_txd         ), // [O][ 1] UART0 TXD
        .uart0_rxd  ( uart0_rxd         ), // [I][ 1] UART0 RXD
        .timer0_irq ( timer0_irq        )  // [O][ 1] Timer0 interrupt
    );

    // 4-core MIPS32 CPU Complex
    // Memory map (data bus decoder, inside mips32_1x4):
    //   0x0000_0000..0x0000_FFFF  Boot ROM    64 KB (internal NOP stub)
    //   0x1000_0000..0x1000_FFFF  Peripherals 64 KB (p_* port)
    //   0x8000_0000..0x8FFF_FFFF  DDR2       256 MB (d_* port → AHB-to-Avalon-MM bridge stub)
    mips32_1x4 #(
        //-------------------------------//--------------------------------------------------
        // Parameters                    // Descriptions
        //-------------------------------//--------------------------------------------------
        .A  ( 32 ),                     // AHB address width
        .D  ( 32 ),                     // AHB data width
        .O  (  5 )                      // GPR / coprocessor register address width
    ) u_cpu (
        //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .cpu_clk    ( cpu_clk           ), // [I][ 1] CPU clock (ddr2_phy_clock)
        .cpu_rstn   ( cpu_rstn          ), // [I][ 1] Active-low reset
        //----------------------------------------------//-------------------------------
        // Instruction-Bus AHB Master (→ stub)          // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .i_HSEL     ( cpu_i_HSEL        ), // [O][ 1] Select
        .i_HWRITE   ( cpu_i_HWRITE      ), // [O][ 1] Write enable
        .i_HTRANS   ( cpu_i_HTRANS      ), // [O][ 2] Transfer type
        .i_HSIZE    ( cpu_i_HSIZE       ), // [O][ 3] Transfer size
        .i_HPROT    ( cpu_i_HPROT       ), // [O][ 4] Protection
        .i_HADDR    ( cpu_i_HADDR       ), // [O][32] Address
        .i_HWDATA   ( cpu_i_HWDATA      ), // [O][32] Write data
        .i_HRDATA   ( cpu_i_HRDATA      ), // [I][32] Read data
        .i_HREADY   ( cpu_i_HREADY      ), // [I][ 1] Ready
        //----------------------------------------------//-------------------------------
        // Data DDR AHB Master (→ AHB-to-Avalon-MM bridge stub) // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .d_HSEL     ( cpu_d_HSEL        ), // [O][ 1] Select
        .d_HWRITE   ( cpu_d_HWRITE      ), // [O][ 1] Write enable
        .d_HTRANS   ( cpu_d_HTRANS      ), // [O][ 2] Transfer type
        .d_HSIZE    ( cpu_d_HSIZE       ), // [O][ 3] Transfer size
        .d_HADDR    ( cpu_d_HADDR       ), // [O][32] Address
        .d_HWDATA   ( cpu_d_HWDATA      ), // [O][32] Write data
        .d_HRDATA   ( cpu_d_HRDATA      ), // [I][32] Read data
        .d_HREADY   ( cpu_d_HREADY      ), // [I][ 1] Ready
        //----------------------------------------------//-------------------------------
        // Peripheral AHB Master (→ stub)               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .p_HSEL     ( cpu_p_HSEL        ), // [O][ 1] Select
        .p_HWRITE   ( cpu_p_HWRITE      ), // [O][ 1] Write enable
        .p_HTRANS   ( cpu_p_HTRANS      ), // [O][ 2] Transfer type
        .p_HSIZE    ( cpu_p_HSIZE       ), // [O][ 3] Transfer size
        .p_HADDR    ( cpu_p_HADDR       ), // [O][32] Address
        .p_HWDATA   ( cpu_p_HWDATA      ), // [O][32] Write data
        .p_HRDATA   ( cpu_p_HRDATA      ), // [I][32] Read data
        .p_HREADY   ( cpu_p_HREADY      )  // [I][ 1] Ready
    );

endmodule
