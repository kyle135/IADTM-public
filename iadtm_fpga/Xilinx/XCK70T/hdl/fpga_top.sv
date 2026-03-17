`timescale 1ns / 1ps
//---------------------------------------------------------------------------------------
// HVS HYVISION PCIE-OPT01 REV F — XC7K70TFBG676-1
// Top-Level Module: PCIe Gen2 x4 + DDR2 256MB (32-bit)
//
// This module instantiates:
//   - Clock infrastructure (IBUFGDS for 200 MHz, IBUF for 50 MHz)
//   - Xilinx MIG DDR2 controller (32-bit, 800 MT/s)
//   - Xilinx 7 Series Integrated Block for PCIe (Gen2 x4)
//   - A simple AXI interconnect bridge between PCIe and DDR2
//   - LED heartbeat / status indicators
//
// Prerequisites (generate these in Vivado IP Catalog first):
//   1. mig_7series_0    — MIG DDR2 controller
//   2. pcie_7x_0        — 7 Series PCIe endpoint
//   3. axi_interconnect — (optional) AXI crossbar if using AXI-based DMA
//
// NOTE: Adapt port names to match YOUR specific IP configuration.
//       The names below follow Vivado default naming conventions.
//----------------------------------------------------------------------------------------
module fpga_top
(   //--------------------------------------//-------------------------------------------
    // Clock Inputs                         // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        sys_clk_50m,         // 50 MHz single-ended
    input  wire        sys_clk_200m_p,      // 200 MHz LVDS (+)
    input  wire        sys_clk_200m_n,      // 200 MHz LVDS (-)
    // -------------------------------------//-------------------------------------------
    // DDR2 Memory Interface                // Descriptions
    // -------------------------------------//-------------------------------------------
    output wire [12:0] ddr2_addr,           // DDR2 address bus
    output wire [2:0]  ddr2_ba,             // DDR2 bank address
    output wire        ddr2_cas_n,          // DDR2 CAS# (active low)
    output wire        ddr2_ck_p,           // DDR2 clock positive
    output wire        ddr2_ck_n,           // DDR2 clock negative
    output wire        ddr2_cke,            // DDR2 clock enable
    output wire        ddr2_cs_n,           // DDR2 chip select (active low)
    output wire [3:0]  ddr2_dm,             // DDR2 data mask (one per byte lane)
    inout  wire [31:0] ddr2_dq,             // DDR2 data bus (32 bits for x32 configuration)
    inout  wire [3:0]  ddr2_dqs_p,          // DDR2 data strobe positive
    inout  wire [3:0]  ddr2_dqs_n,          // DDR2 data strobe negative
    output wire        ddr2_odt,            // DDR2 on-die termination
    output wire        ddr2_ras_n,          // DDR2 RAS# (active low)
    output wire        ddr2_we_n,           // DDR2 WE# (active low)
    output wire        ddr2_reset_n,        // DDR2 reset (active low)
    // -------------------------------------//-------------------------------------------
    // PCIe Gen2 x4 Interface               // Descriptions
    // -------------------------------------//-------------------------------------------
    input  wire        pcie_refclk_p,       // 100 MHz from PCIe slot (LVDS +)
    input  wire        pcie_refclk_n,       // 100 MHz from PCIe slot (LVDS -)
    input  wire        pcie_perst_n,        // PCIe reset (active low)
    input  wire [3:0]  pcie_rxp,            // PCIe RX lanes (LVDS +)
    input  wire [3:0]  pcie_rxn,            // PCIe RX lanes (LVDS -)
    output wire [3:0]  pcie_txp,            // PCIe TX lanes (LVDS +)
    output wire [3:0]  pcie_txn,            // PCIe TX lanes (LVDS -)
    // -------------------------------------//-------------------------------------------
    // User I/O                             // Descriptions
    // -------------------------------------//-------------------------------------------
    output wire [3:0]  led                  // Active-low LEDs
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // Clocks & Resets                      //-------------------------------------------
    wire        clk_200m;                   // 200 MHz buffered
    wire        clk_50m;                    // 50 MHz buffered
    wire        pcie_refclk;                // 100 MHz PCIe ref (buffered)
    wire        sys_rst_n;                  // Global reset (active low)
    // MIG DDR2 user interface signals      //-------------------------------------------
    wire        mig_ui_clk;                 // MIG output clock (typ. 100 MHz)
    wire        mig_ui_clk_sync_rst;        // MIG sync reset (active high)
    wire        mig_init_calib_complete;    // DDR2 calibration done
    wire        mig_mmcm_locked;            // MMCM locked (stable clock)
    // MIG AXI4 interface                   //--------------------------------------------
    wire [27:0] s_axi_mig_awaddr;           // AXI4 write address
    wire [7:0]  s_axi_mig_awlen;            // AXI4 write burst length
    wire [2:0]  s_axi_mig_awsize;           // AXI4 write burst size (0=1B, 1=2B, 2=4B, 3=8B, etc.)
    wire [1:0]  s_axi_mig_awburst;          // AXI4 write burst type (0=FIXED, 1=INCR, 2=WRAP)
    wire        s_axi_mig_awlock;           // AXI4 write lock (0=normal, 1=exclusive, 2=lock, 3=reserved)
    wire [3:0]  s_axi_mig_awcache;          // AXI4 write cache (bitmask: 1=bufferable, 2=modifiable, 4=read-alloc, 8=write-alloc)
    wire [2:0]  s_axi_mig_awprot;           // AXI4 write protection (bitmask: 1=privileged, 2=secure, 4=fetch)
    wire [3:0]  s_axi_mig_awqos;            // AXI4 write QoS (quality of service, 0-15, higher = higher priority)
    wire        s_axi_mig_awvalid;          // AXI4 write address valid
    wire        s_axi_mig_awready;          // AXI4 write address ready
    wire [255:0] s_axi_mig_wdata;           // AXI4 write data (256 bits for 32-byte bursts)
    wire [31:0] s_axi_mig_wstrb;            // AXI4 write strobe (one bit per byte lane, 32 bits for 256-bit data)
    wire        s_axi_mig_wlast;            // AXI4 write last (indicates end of burst)
    wire        s_axi_mig_wvalid;           // AXI4 write valid
    wire        s_axi_mig_wready;           // AXI4 write ready
    wire [1:0]  s_axi_mig_bresp;            // AXI4 write response (0=OKAY, 1=EXOKAY, 2=SLVERR, 3=DECERR)
    wire        s_axi_mig_bvalid;           // AXI4 write response valid
    wire        s_axi_mig_bready;           // AXI4 write response ready
    wire [27:0] s_axi_mig_araddr;           // AXI4 read address
    wire [7:0]  s_axi_mig_arlen;            // AXI4 read burst length
    wire [2:0]  s_axi_mig_arsize;           // AXI4 read burst size (0=1B, 1=2B, 2=4B, 3=8B, etc.)
    wire [1:0]  s_axi_mig_arburst;          // AXI4 read burst type (0=FIXED, 1=INCR, 2=WRAP)
    wire        s_axi_mig_arlock;           // AXI4 read lock (0=normal, 1=exclusive, 2=lock, 3=reserved)
    wire [3:0]  s_axi_mig_arcache;          // AXI4 read cache (bitmask: 1=bufferable, 2=modifiable, 4=read-alloc, 8=write-alloc)
    wire [2:0]  s_axi_mig_arprot;           // AXI4 read protection (bitmask: 1=privileged, 2=secure, 4=fetch)
    wire [3:0]  s_axi_mig_arqos;            // AXI4 read QoS (quality of service, 0-15, higher = higher priority)
    wire        s_axi_mig_arvalid;          // AXI4 read address valid
    wire        s_axi_mig_arready;          // AXI4 read address ready
    wire [255:0] s_axi_mig_rdata;           // AXI4 read data (256 bits for 32-byte bursts)
    wire [1:0]  s_axi_mig_rresp;            // AXI4 read response (0=OKAY, 1=EXOKAY, 2=SLVERR, 3=DECERR)
    wire        s_axi_mig_rlast;            // AXI4 read last (indicates end of burst)
    wire        s_axi_mig_rvalid;           // AXI4 read valid
    wire        s_axi_mig_rready;           // AXI4 read ready
    // PCIe core signals                    //-------------------------------------------
    wire        pcie_user_clk;              // PCIe user clock (62.5 or 125 MHz)
    wire        pcie_user_reset;            // PCIe user reset (active high)
    wire        pcie_user_lnk_up;           // Link is up
    wire        pcie_cfg_interrupt;         // PCIe interrupt request (to user logic)
    wire        pcie_cfg_interrupt_rdy;     // PCIe interrupt ready (from core, indicates it can accept interrupts)
    // PCIe AXI-Stream TX (logic to PCIe)   //-------------------------------------------
    wire [63:0] m_axis_tx_tdata;            // AXI-Stream data (64 bits for 64-bit width)
    wire [7:0]  m_axis_tx_tkeep;            // AXI-Stream byte enable (one bit per byte lane, 8 bits for 64-bit data)
    wire        m_axis_tx_tvalid;           // AXI-Stream valid
    wire        m_axis_tx_tready;           // AXI-Stream ready (from PCIe core, indicates it can accept data)
    wire        m_axis_tx_tlast;            // AXI-Stream last (indicates end of packet)
    // PCIe AXI-Stream RX (PCIe to logic)   //-------------------------------------------
    wire [63:0] s_axis_rx_tdata;            // AXI-Stream data (64 bits for 64-bit width)
    wire [7:0]  s_axis_rx_tkeep;            // AXI-Stream byte enable (one bit per byte lane, 8 bits for 64-bit data)
    wire        s_axis_rx_tvalid;           // AXI-Stream valid
    wire        s_axis_rx_tready;           // AXI-Stream ready (from logic, indicates it can accept data)
    wire        s_axis_rx_tlast;            // AXI-Stream last (indicates end of packet)
    // Heartbeat                            //-------------------------------------------
    reg  [26:0] heartbeat_cnt = 0;          // Heartbeat counter for LED blinking (27 bits for ~0.67 Hz at 100 MHz)
    reg [7:0] rst_shift = 8'h00;


    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // Reset Generation and Synchronization //-------------------------------------------
    assign sys_rst_n = rst_shift[7];        // Global reset (active low) after 8 cycles of power-on (simple power-on reset)
    // LED Status Indicators                //-------------------------------------------
    assign led[0] = ~heartbeat_cnt[26];     // Heartbeat (~0.67 Hz @ 100 MHz)
    assign led[1] = ~mig_init_calib_complete;// On when DDR2 ready
    assign led[2] = ~pcie_user_lnk_up;      // On when PCIe linked
    assign led[3] = ~mig_mmcm_locked;       // On when MIG PLL locked

    // PCIe-to-DDR2 Bridge (User Logic Placeholder)
    // This is where you implement your application logic.
    // Common approaches:
    //   Option A: Custom TLP parser
    //     - Parse incoming TLPs from s_axis_rx_*
    //     - Convert memory read/write TLPs to AXI4 transactions
    //     - Drive s_axi_mig_* to access DDR2
    //     - Build completion TLPs and send via m_axis_tx_*
    //   Option B: Xilinx AXI Memory Mapped to PCIe (axi_pcie)
    //     - Replace pcie_7x_0 with the AXI PCIe bridge IP
    //     - Connect its AXI master port through an AXI interconnect
    //       to the MIG AXI slave port
    //     - Much simpler, handles TLP conversion automatically
    //   Option C: XDMA (DMA/Bridge Subsystem for PCIe)
    //     - Use Xilinx XDMA IP for scatter-gather DMA
    //     - Provides high-throughput DMA with driver support
    //     - Connect XDMA AXI master -> AXI interconnect -> MIG
    //
    // For now, tie off the AXI and TX interfaces to safe defaults:    
    // Tie off AXI write channel (no writes)
    assign s_axi_mig_awaddr   = 28'd0;
    assign s_axi_mig_awlen    = 8'd0;
    assign s_axi_mig_awsize   = 3'b010;
    assign s_axi_mig_awburst  = 2'b01;
    assign s_axi_mig_awlock   = 1'b0;
    assign s_axi_mig_awcache  = 4'b0011;
    assign s_axi_mig_awprot   = 3'd0;
    assign s_axi_mig_awqos    = 4'd0;
    assign s_axi_mig_awvalid  = 1'b0;
    assign s_axi_mig_wdata    = 256'd0;
    assign s_axi_mig_wstrb    = 32'd0;
    assign s_axi_mig_wlast    = 1'b0;
    assign s_axi_mig_wvalid   = 1'b0;
    assign s_axi_mig_bready   = 1'b1;
    // Tie off AXI read channel (no reads)
    assign s_axi_mig_araddr   = 28'd0;
    assign s_axi_mig_arlen    = 8'd0;
    assign s_axi_mig_arsize   = 3'b010;
    assign s_axi_mig_arburst  = 2'b01;
    assign s_axi_mig_arlock   = 1'b0;
    assign s_axi_mig_arcache  = 4'b0011;
    assign s_axi_mig_arprot   = 3'd0;
    assign s_axi_mig_arqos    = 4'd0;
    assign s_axi_mig_arvalid  = 1'b0;
    assign s_axi_mig_rready   = 1'b1;
    // Tie off PCIe TX (no transmissions)
    assign m_axis_tx_tdata    = 64'd0;
    assign m_axis_tx_tkeep    = 8'd0;
    assign m_axis_tx_tvalid   = 1'b0;
    assign m_axis_tx_tlast    = 1'b0;
    // Accept all PCIe RX (discard)
    assign s_axis_rx_tready   = 1'b1;
    // No interrupts
    assign pcie_cfg_interrupt = 1'b0;

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------    
    always @(posedge clk_50m) begin         // Simple reset synchronizer on 50 MHz domain
        rst_shift <= {rst_shift[6:0], 1'b1};
    end
    
    always @(posedge mig_ui_clk) begin
        if (mig_ui_clk_sync_rst)
            heartbeat_cnt <= 27'd0;
        else
            heartbeat_cnt <= heartbeat_cnt + 27'd1;
    end

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------    
    IBUFGDS                                              // 200 MHz differential -> single-ended
    #(  // ----------------------------------------------//------------------------------
        .DIFF_TERM           ( "TRUE"                 ), // Enable internal differential termination
        .IOSTANDARD          ( "LVDS_25"              )) // Specify the I/O standard for the differential pair
    u_ibufgds_200m                                       //------------------------------
    (   // ----------------------------------------------//------------------------------
        // Ports                                         // Size & Descriptions
        // ----------------------------------------------//------------------------------
        .I                   ( sys_clk_200m_p         ), // [ 1] Differential clock positive input from FPGA pin
        .IB                  ( sys_clk_200m_n         ), // [ 1] Differential clock negative input from FPGA pin
        .O                   ( clk_200m               ));// [ 1] Buffered single-ended clock output (internal signal)

    IBUF u_ibuf_50m                                      // 50 MHz single-ended buffer
    (   //-----------------------------------------------//------------------------------
        // Ports                                         // Size & Descriptions
        // ----------------------------------------------//------------------------------
        .I                   ( sys_clk_50m            ), // [  1] Single-ended clock input from FPGA pin
        .O                   ( clk_50m                ));// [  1] Buffered clock output (internal signal)
    
    IBUFDS_GTE2 u_pcie_refclk_buf                        // PCIe 100 MHz reference clock buffer (GTX dedicated)
    (   // ----------------------------------------------//------------------------------
        // Ports                                         // Size & Descriptions
        // ----------------------------------------------//------------------------------
        .O                   ( pcie_refclk            ), // [  1] Buffered single-ended reference clock output (internal signal)
        .ODIV2               (                        ), // [  1] Optional divided-by-2 output (not used, leave unconnected)
        .I                   ( pcie_refclk_p          ), // [  1] Differential clock positive input from PCIe slot
        .IB                  ( pcie_refclk_n          ), // [  1] Differential clock negative input from PCIe slot
        .CEB                 ( 1'b0                   ));// [  1] Clock enable (active low, tie to 0 for always enabled)

    // MIG DDR2 Controller
    // Generate this IP via Vivado IP Catalog:
    //   IP Catalog -> Memory Interface Generator (MIG 7 Series)
    //   Memory Type:     DDR2 SDRAM
    //   Data Width:      32
    //   Part:            xc7k70tfbg676-1
    //   Input Clock:     200 MHz (sys_clk_200m)
    //   Clock Period:    2500 ps  (400 MHz -> 800 MT/s)
    //   AXI Interface:   Enabled (AXI4)
    //
    // After generation, the module name will match what you configured.
    // Adapt the instance name and port map below accordingly.
    mig_7series_0 u_mig
    (   //-----------------------------------------------//-------------------------------
        // DDR2 physical interface                       // Size & Descriptions
        //-----------------------------------------------//-------------------------------
        .ddr2_addr           ( ddr2_addr              ), // [ 13] DDR2 address bus
        .ddr2_ba             ( ddr2_ba                ), // [  3] DDR2 bank address
        .ddr2_cas_n          ( ddr2_cas_n             ), // [  1] DDR2 CAS# (active low)
        .ddr2_ck_p           ( ddr2_ck_p              ), // [  1] DDR2 clock positive
        .ddr2_ck_n           ( ddr2_ck_n              ), // [  1] DDR2 clock negative
        .ddr2_cke            ( ddr2_cke               ), // [  1] DDR2 clock enable
        .ddr2_cs_n           ( ddr2_cs_n              ), // [  1] DDR2 chip select (active low)
        .ddr2_dm             ( ddr2_dm                ), // [  4] DDR2 data mask (one per byte lane)
        .ddr2_dq             ( ddr2_dq                ), // [ 32] DDR2 data bus (32 bits for x32 configuration)
        .ddr2_dqs_p          ( ddr2_dqs_p             ), // [  4] DDR2 data strobe positive
        .ddr2_dqs_n          ( ddr2_dqs_n             ), // [  4] DDR2 data strobe negative
        .ddr2_odt            ( ddr2_odt               ), // [  1] DDR2 on-die termination
        .ddr2_ras_n          ( ddr2_ras_n             ), // [  1] DDR2 RAS# (active low)
        .ddr2_we_n           ( ddr2_we_n              ), // [  1] DDR2 WE# (active low)
        .ddr2_reset_n        ( ddr2_reset_n           ), // [  1] DDR2 reset (active low)
        //-----------------------------------------------//------------------------------
        // Application / AXI4 interface                  // Size & Descriptions
        //-----------------------------------------------//------------------------------
        .ui_clk              ( mig_ui_clk             ), // [  1] User interface clock (output from MIG, typically 100 MHz for DDR2)
        .ui_clk_sync_rst     ( mig_ui_clk_sync_rst    ), // [  1] User interface synchronous reset (active high, typically tied to global reset)
        .init_calib_complete ( mig_init_calib_complete), // [  1] Indicates DDR2 initialization and calibration is complete
        .mmcm_locked         ( mig_mmcm_locked        ), // [  1] Indicates the internal MMCM is locked (stable clock)
        //-----------------------------------------------//------------------------------
        // AXI4 slave port                               // Size & Descriptions
        //-----------------------------------------------//------------------------------
        .s_axi_awid          ( 4'd0                   ), // [  4] AXI write address ID (not used, tie off or leave unconnected)
        .s_axi_awaddr        ( s_axi_mig_awaddr       ), // [ 28] AXI write address
        .s_axi_awlen         ( s_axi_mig_awlen        ), // [  8] AXI write burst length (number of beats in burst)
        .s_axi_awsize        ( s_axi_mig_awsize       ), // [  3] AXI write burst size (0=1B, 1=2B, 2=4B, 3=8B, etc.)
        .s_axi_awburst       ( s_axi_mig_awburst      ), // [  2] AXI write burst type (0=FIXED, 1=INCR, 2=WRAP)
        .s_axi_awlock        ( s_axi_mig_awlock       ), // [  1] AXI write lock (0=normal, 1=exclusive, 2=lock, 3=reserved)
        .s_axi_awcache       ( s_axi_mig_awcache      ), // [  4] AXI write cache (bitmask: 1=bufferable, 2=modifiable, 4=read-alloc, 8=write-alloc)
        .s_axi_awprot        ( s_axi_mig_awprot       ), // [  3] AXI write protection (bitmask: 1=privileged, 2=secure, 4=fetch)
        .s_axi_awqos         ( s_axi_mig_awqos        ), // [  4] AXI write QoS (quality of service, 0-15, higher = higher priority)
        .s_axi_awvalid       ( s_axi_mig_awvalid      ), // [  1] AXI write address valid
        .s_axi_awready       ( s_axi_mig_awready      ), // [  1] AXI write address handshake
        .s_axi_wdata         ( s_axi_mig_wdata        ), // [256] AXI write data
        .s_axi_wstrb         ( s_axi_mig_wstrb        ), // [ 32] AXI write strobe (one bit per byte lane)
        .s_axi_wlast         ( s_axi_mig_wlast        ), // [  1] AXI write last (indicates end of burst)
        .s_axi_wvalid        ( s_axi_mig_wvalid       ), // [  1] AXI write valid
        .s_axi_wready        ( s_axi_mig_wready       ), // [  1] AXI write ready
        .s_axi_bready        ( s_axi_mig_bready       ), // [  1] AXI write response ready
        .s_axi_bid           (                        ), // [  4] AXI write response ID (not used, tie off or leave unconnected)
        .s_axi_bresp         ( s_axi_mig_bresp        ), // [  2] AXI write response
        .s_axi_bvalid        ( s_axi_mig_bvalid       ), // [  1] AXI write response valid
        .s_axi_arid          ( 4'd0                   ), // [  4] AXI read address ID (not used, tie off or leave unconnected)
        .s_axi_araddr        ( s_axi_mig_araddr       ), // [ 28] AXI read address
        .s_axi_arlen         ( s_axi_mig_arlen        ), // [  8] AXI read burst length
        .s_axi_arsize        ( s_axi_mig_arsize       ), // [  3] AXI read burst size (0=1B, 1=2B, 2=4B, 3=8B, etc.)
        .s_axi_arburst       ( s_axi_mig_arburst      ), // [  2] AXI read burst type (0=FIXED, 1=INCR, 2=WRAP)
        .s_axi_arlock        ( s_axi_mig_arlock       ), // [  1] AXI read lock (0=normal, 1=exclusive, 2=lock, 3=reserved)
        .s_axi_arcache       ( s_axi_mig_arcache      ), // [  4] AXI read cache (bitmask: 1=bufferable, 2=modifiable, 4=read-alloc, 8=write-alloc)
        .s_axi_arprot        ( s_axi_mig_arprot       ), // [  3] AXI read protection (bitmask: 1=privileged, 2=secure, 4=fetch)
        .s_axi_arqos         ( s_axi_mig_arqos        ), // [  4] AXI read QoS (quality of service, 0-15, higher = higher priority)
        .s_axi_arvalid       ( s_axi_mig_arvalid      ), // [  1] AXI read address valid
        .s_axi_arready       ( s_axi_mig_arready      ), // [  1] AXI read address handshake
        .s_axi_rid           (                        ), // [  1] AXI read response ID (not used, tie off or leave unconnected)
        .s_axi_rdata         ( s_axi_mig_rdata        ), // [256] AXI read data
        .s_axi_rresp         ( s_axi_mig_rresp        ), // [  2] AXI read response
        .s_axi_rlast         ( s_axi_mig_rlast        ), // [  1] AXI read last
        .s_axi_rvalid        ( s_axi_mig_rvalid       ), // [  1] AXI read valid
        .s_axi_rready        ( s_axi_mig_rready       ), // [  1] AXI read ready
        //-----------------------------------------------//-------------------------------
        // System                                        // Size & Descriptions
        //-----------------------------------------------//-------------------------------
        .sys_clk_i           ( clk_200m               ), // [ 1] 200 MHz input clock (from IBUFGDS)
        .sys_rst             ( sys_rst_n              ), // [ 1] Active low for MIG
        .aresetn             (~mig_ui_clk_sync_rst    ));// [ 1] Active low reset for MIG (synchronous to ui_clk)

    // PCIe Gen2 x4 Endpoint
    // Generate this IP via Vivado IP Catalog:
    //   IP Catalog -> 7 Series Integrated Block for PCI Express
    //   Link Speed:       5.0 GT/s (Gen2)
    //   Lane Width:       x4
    //   Reference Clock:  100 MHz
    //   AXI-Stream Width: 64-bit
    //   Max Payload:      256 bytes (or 128 bytes)
    //   BAR0:             Memory, 64-bit, 256 MB (to map DDR2)
    pcie_7x_0 u_pcie
    (   //-----------------------------------------------//------------------------------
        // PCIe serial interface                         // Size & Descriptions
        //-----------------------------------------------//------------------------------
        .pci_exp_txp         ( pcie_txp               ), // [ 4] PCIe TX lanes (LVDS +)
        .pci_exp_txn         ( pcie_txn               ), // [ 4] PCIe TX lanes (LVDS -)
        .pci_exp_rxp         ( pcie_rxp               ), // [ 4] PCIe RX lanes (LVDS +)
        .pci_exp_rxn         ( pcie_rxn               ), // [ 4] PCIe RX lanes (LVDS -)
        //-----------------------------------------------//------------------------------
        // Clock & Reset                                 // Size & Descriptions
        //-----------------------------------------------//------------------------------
        .sys_clk             ( pcie_refclk            ), // [ 1] PCIe reference clock (100 MHz, buffered)
        .sys_rst_n           ( pcie_perst_n           ), // [ 1] PCIe reset (active low)
        //-----------------------------------------------//------------------------------
        // User clock & status                           // Size & Descriptions
        //-----------------------------------------------//------------------------------
        .user_clk_out        ( pcie_user_clk          ), // [ 1] User clock output (typically 62.5 MHz for Gen2 x4, but depends on your configuration)
        .user_reset_out      ( pcie_user_reset        ), // [ 1] Active high reset for user logic, typically synchronous to user_clk_out
        .user_lnk_up         ( pcie_user_lnk_up       ), // [ 1] Indicates when the PCIe link is up and ready for transactions
        //-----------------------------------------------//-------------------------------
        // AXI-Stream TX (master: logic -> PCIe)         // Size & Descriptions
        //-----------------------------------------------//-------------------------------
        .s_axis_tx_tdata     ( m_axis_tx_tdata        ), // [64] Driven by user logic to provide data to transmit
        .s_axis_tx_tkeep     ( m_axis_tx_tkeep        ), // [ 8] Indicates which bytes in tdata are valid (one bit per byte lane)
        .s_axis_tx_tvalid    ( m_axis_tx_tvalid       ), // [ 1] Driven by user logic to indicate valid data
        .s_axis_tx_tready    ( m_axis_tx_tready       ), // [ 1] Driven by PCIe core to indicate it can accept data
        .s_axis_tx_tlast     ( m_axis_tx_tlast        ), // [ 1] Indicates end of packet
        .s_axis_tx_tuser     ( 4'd0                   ), // [ 4] Optional user signal to core (e.g. error flags), set to 0 if not used
        //-----------------------------------------------//------------------------------
        // AXI-Stream RX (slave: PCIe -> logic)          // Size & Descriptions
        //-----------------------------------------------//------------------------------
        .m_axis_rx_tdata     ( s_axis_rx_tdata        ), // [64] Driven by PCIe core to provide received data
        .m_axis_rx_tkeep     ( s_axis_rx_tkeep        ), // [ 8] Indicates which bytes in tdata are valid (one bit per byte lane)
        .m_axis_rx_tvalid    ( s_axis_rx_tvalid       ), // [ 1] Driven by PCIe core to indicate valid data
        .m_axis_rx_tready    ( s_axis_rx_tready       ), // [ 1] Driven by user logic to indicate it can accept data
        .m_axis_rx_tlast     ( s_axis_rx_tlast        ), // [ 1] Indicates end of packet
        .m_axis_rx_tuser     (                        ), // [ 4] Optional user signal from core (e.g. error flags), leave unconnected if not used
        //-----------------------------------------------//-------------------------------
        // Configuration                                 // Size & Descriptions
        //-----------------------------------------------//-------------------------------
        .cfg_interrupt       ( pcie_cfg_interrupt     ), // [ 1] Interrupt request from user logic
        .cfg_interrupt_rdy   ( pcie_cfg_interrupt_rdy ), // [ 1] Indicates core can accept interrupts
        .cfg_interrupt_assert( 1'b0                   ), // [ 1] Assert interrupt (active high, pulse)
        .cfg_interrupt_di    ( 8'd0                   ), // [ 8] Interrupt data (optional, depends on your driver)
        .cfg_turnoff_ok      ( 1'b0                   ), // [ 1] Acknowledge power-down request from host
        .cfg_trn_pending     ( 1'b0                   ), // [ 1] Indicates pending transactions (optional, depends on your driver)
        .cfg_pm_wake         ( 1'b0                   ), // [ 1] Power management wake (optional, depends on your driver)
        .cfg_dsn             ( 64'd0                  ), // [64] Device Serial Number (optional, can be set in PCIe configuration space)
        //-----------------------------------------------//-------------------------------
        // Flow control                                  // Size & Descriptions
        //-----------------------------------------------//-------------------------------
        .fc_sel              ( 3'd0                   ), // [ 3] Select flow control type (0=all, 1=non-posted, 2=posted, 3=completion)
        .tx_cfg_gnt          ( 1'b1                   ), // [ 1] Allow all transactions (not recommended for production, but fine for testing)
        .rx_np_ok            ( 1'b1                   ), // [ 1] Allow all non-posted requests
        .rx_np_req           ( 1'b1                   ));// [ 1] Tie off flow control to allow all transactions (not recommended for production, but fine for testing)

endmodule : fpga_top