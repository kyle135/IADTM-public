
//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        asic_top.sv
//  Module:      asic_top
//  Description:
//      Top-level ASIC integration for the IADTM_1000 SoC targeting SkyWater sky130A.
//      Instantiates the full SoC IP set of the FPGA reference designs:
//        - 4-core MIPS32 CPU complex and boot ROM (asic_cpu_complex, mips32_1x4)
//        - DDR2 256 MB controller (ddr2_controller — black-boxed; liteDRAM Phase 3)
//        - DDR2 arbiter, CPU I-bus + D-bus + PCIe DMA (ddr_arb)
//        - PCIe Gen1/2 x4 endpoint (pcie_endpoint — permanently black-boxed)
//        - Peripheral subsystem: GPIO + UART0 + Timer0 (periph_top)
//        - AXI4 fabric for the CPU's data bus (ahb_to_axim, axim_xbar, axim_to_axil):
//            0x1100_0000  off-chip SRAM (axim_sram), 512 KB at the default address width
//            0x1180_0000  UART1 (axim_uart), 64 bytes
//          Anything else in 0x1100_0000 .. 0x11FF_FFFF reads 0 and ignores writes.
//      The SoC runs on i_clk; reset_synchronizer releases i_rst_n in that domain. The DDR2
//      controller takes the same clock, so the CPU boots from ROM before DDR2 is ready (BUG-096).
//
//  Date:        2026-05-01
//---------------------------------------------------------------------------------------
`default_nettype none

module asic_top
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer SRAM_ADDRESS_WIDTH = 18,  // SRAM address bus width in bits, at most 22
    parameter integer SRAM_DATA_WIDTH    = 16,  // SRAM data bus width in bits: only 16
    // SRAM timing in i_clk clocks, set for a 10 ns part (ISSI IS61WV25616BLL-10) at 100 MHz:
    // a read is 1 + SRAM_READ_WAIT clocks; a write holds address and data SRAM_WRITE_SETUP
    // clocks before WE# falls and SRAM_WRITE_HOLD after it rises, with WE#, LB# and UB# low
    // for SRAM_WRITE_PULSE clocks
    parameter integer SRAM_READ_WAIT     = 1,   // 20 ns read: tAA 10 ns, the rest for pads and board
    parameter integer SRAM_WRITE_SETUP   = 1,   // 10 ns address setup to WE# (tSA 0 ns)
    parameter integer SRAM_WRITE_PULSE   = 1,   // 10 ns WE# pulse (tPWE1 8 ns)
    parameter integer SRAM_WRITE_HOLD    = 1,   // 10 ns address and data hold after WE# (tHA, tHD 0 ns)
    parameter integer CLK_FREQ = 100_000_000    // i_clk frequency in Hz (UART1 baud rate)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                          i_clk,              // SoC clock, from the board oscillator
    input  wire                          i_rst_n,             // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // DDR2 physical interface (x32, 256 MB)    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [12:0]                   o_ddr2_addr,        // DDR2 row/column address
    output wire [ 2:0]                   o_ddr2_ba,          // DDR2 bank address
    output wire                          o_ddr2_ras_n,       // DDR2 row address strobe
    output wire                          o_ddr2_cas_n,       // DDR2 column address strobe
    output wire                          o_ddr2_we_n,        // DDR2 write enable
    output wire [ 1:0]                   o_ddr2_ck_p,        // DDR2 differential clock +
    output wire [ 1:0]                   o_ddr2_ck_n,        // DDR2 differential clock −
    output wire [ 1:0]                   o_ddr2_cke,         // DDR2 clock enable
    output wire [ 1:0]                   o_ddr2_cs_n,        // DDR2 chip select
    output wire [ 3:0]                   o_ddr2_dm,          // DDR2 data mask
    inout  wire [31:0]                   t_ddr2_dq,          // DDR2 data bus (bidirectional)
    inout  wire [ 3:0]                   t_ddr2_dqs_p,       // DDR2 data strobe +
    inout  wire [ 3:0]                   t_ddr2_dqs_n,       // DDR2 data strobe −
    output wire [ 1:0]                   o_ddr2_odt,         // DDR2 on-die termination
    //------------------------------------------//---------------------------------------
    // PCIe Gen1/2 x4 (black-boxed)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                          i_pcie_refclk,      // PCIe 100 MHz reference clock
    input  wire                          i_pcie_perst_n,     // PCIe fundamental reset
    input  wire [ 3:0]                   i_pcie_rxp,         // PCIe receive differential +
    input  wire [ 3:0]                   i_pcie_rxn,         // PCIe receive differential −
    output wire [ 3:0]                   o_pcie_txp,         // PCIe transmit differential +
    output wire [ 3:0]                   o_pcie_txn,         // PCIe transmit differential −
    //------------------------------------------//---------------------------------------
    // SRAM interface (off-chip)                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [SRAM_ADDRESS_WIDTH-1:0] o_sram_address,     // SRAM address bus
    inout  wire [SRAM_DATA_WIDTH   -1:0] t_sram_io,          // SRAM bidirectional data bus
    output wire                          o_sram_ce_n,        // SRAM CE#, chip enable
    output wire                          o_sram_oe_n,        // SRAM OE#, output enable
    output wire                          o_sram_we_n,        // SRAM WE#, write enable
    output wire                          o_sram_lb_n,        // SRAM LB#, enables t_sram_io[7:0]
    output wire                          o_sram_ub_n,        // SRAM UB#, enables t_sram_io[15:8]
    //------------------------------------------//---------------------------------------
    // UART0 (via periph_top)                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire                          o_uart0_txd,        // UART0 transmit data
    input  wire                          i_uart0_rxd,        // UART0 receive data
    //------------------------------------------//---------------------------------------
    // UART1 (via axim_uart)                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire                          o_uart1_txd,        // UART1 transmit data
    input  wire                          i_uart1_rxd,        // UART1 receive data
    //------------------------------------------//---------------------------------------
    // GPIO (via periph_top)                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [31:0]                   o_gpio,             // GPIO output data
    output wire [31:0]                   o_gpio_oe,          // GPIO output enable (1=output)
    input  wire [31:0]                   i_gpio,             // GPIO input data
    //------------------------------------------//---------------------------------------
    // Status outputs                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire                          o_ddr2_init_done,   // DDR2 calibration complete
    output wire                          o_pcie_link_up,     // PCIe link established
    output wire                          o_heartbeat         // ~0.75 Hz alive indicator
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int AXA =  32;       // AXI address width
    localparam int AXD =  32;       // AXI data width: the CPU bus's, and axim_uart's register width
    localparam int AXB = AXD / 8;   // AXI byte-strobe width (derived)
    localparam int AXI =   1;       // ID width at the crossbar's masters
    localparam int AXM = AXI + 1;   // ID width at its slaves

    // AXI slaves
    localparam int               NS        = 2;
    localparam int               SRAM      = 0;
    localparam int               UART1     = 1;
    localparam logic [AXA-1:0]   SRAM_BASE = 32'h1100_0000;
    localparam logic [AXA-1:0]   SRAM_SIZE = AXA'(2) << SRAM_ADDRESS_WIDTH; // Bytes
    localparam logic [NS*AXA-1:0] AXI_BASE = {32'h1180_0000, SRAM_BASE};
    localparam logic [NS*AXA-1:0] AXI_MASK = {32'hFFFF_FFC0, ~(SRAM_SIZE - AXA'(1))};

    // SoC clock and reset — the pads, not the DDR2 controller (BUG-096)
    //-----------------------------------------------------------------------------------
    wire        w_soc_clk = i_clk;      // Clock of all SoC logic
    wire        w_cpu_rst_n;            // Asserts with i_rst_n, released on w_soc_clk
    wire        w_ddr2_init_calib_complete; // DDR2 calibration done flag

    reset_synchronizer u_reset_synchronizer (
        .i_clk                  ( w_soc_clk                  ), // [I][1]     SoC clock
        .i_async_rst_n          ( i_rst_n                    ), // [I][1]     Reset pad
        .o_rst_n                ( w_cpu_rst_n                )  // [O][1]     SoC reset
    );

    //-----------------------------------------------------------------------------------
    // Heartbeat counter — ~0.75 Hz at 100 MHz (bit[26] of 27-bit counter)
    //-----------------------------------------------------------------------------------
    reg [26:0] r_heartbeat_cnt;

    always_ff @(posedge w_soc_clk or negedge w_cpu_rst_n) begin
        if (!w_cpu_rst_n)
            r_heartbeat_cnt <= 27'd0;
        else
            r_heartbeat_cnt <= r_heartbeat_cnt + 27'd1;
    end

    //-----------------------------------------------------------------------------------
    // Status outputs
    //-----------------------------------------------------------------------------------
    assign o_ddr2_init_done = w_ddr2_init_calib_complete;
    assign o_heartbeat      = r_heartbeat_cnt[26];

    //-----------------------------------------------------------------------------------
    // MIG native app interface (ddr2_controller ↔ ddr_arb)
    //-----------------------------------------------------------------------------------
    wire [ 2:0] w_app_cmd;
    wire [26:0] w_app_addr;
    wire        w_app_en;
    wire        w_app_rdy;
    wire [255:0] w_app_wdf_data;
    wire [ 31:0] w_app_wdf_mask;
    wire        w_app_wdf_wren;
    wire        w_app_wdf_end;
    wire        w_app_wdf_rdy;
    wire [255:0] w_app_rd_data;
    wire        w_app_rd_data_valid;
    wire        w_app_rd_data_end;

    //-----------------------------------------------------------------------------------
    // PCIe endpoint outputs
    //-----------------------------------------------------------------------------------
    wire        w_pcie_user_clk;    // PCIe user clock (unused in fabric; kept for BFM)
    wire        w_pcie_user_reset;  // PCIe user reset (unused in fabric; kept for BFM)
    wire        w_pcie_user_lnk_up; // PCIe link status → o_pcie_link_up

    assign o_pcie_link_up = w_pcie_user_lnk_up;

    // PCIe AXI-Stream: RX = endpoint → ddr_arb (TLP inbound)
    wire [63:0] w_pcie_rx_tdata;
    wire [ 7:0] w_pcie_rx_tkeep;
    wire        w_pcie_rx_tvalid;
    wire        w_pcie_rx_tready;
    wire        w_pcie_rx_tlast;

    // PCIe AXI-Stream: TX = ddr_arb → endpoint (completion outbound)
    wire [63:0] w_pcie_tx_tdata;
    wire [ 7:0] w_pcie_tx_tkeep;
    wire        w_pcie_tx_tvalid;
    wire        w_pcie_tx_tready;
    wire        w_pcie_tx_tlast;

    //-----------------------------------------------------------------------------------
    // CPU AHB buses
    //-----------------------------------------------------------------------------------
    // Instruction bus (asic_cpu_complex → ddr_arb port 0)
    wire        w_cpu_i_HSEL;
    wire        w_cpu_i_HWRITE;
    wire [ 1:0] w_cpu_i_HTRANS;
    wire [ 2:0] w_cpu_i_HSIZE;
    wire [ 3:0] w_cpu_i_HPROT;
    wire [31:0] w_cpu_i_HADDR;
    wire [31:0] w_cpu_i_HWDATA;
    wire [31:0] w_cpu_i_HRDATA;
    wire        w_cpu_i_HREADY;

    // Data DDR bus (asic_cpu_complex → ddr_arb port 1)
    wire        w_cpu_d_HSEL;
    wire        w_cpu_d_HWRITE;
    wire [ 1:0] w_cpu_d_HTRANS;
    wire [ 2:0] w_cpu_d_HSIZE;
    wire [31:0] w_cpu_d_HADDR;
    wire [31:0] w_cpu_d_HWDATA;
    wire [31:0] w_cpu_d_HRDATA;
    wire        w_cpu_d_HREADY;

    // Peripheral bus (asic_cpu_complex → periph_top)
    wire        w_cpu_p_HSEL;
    wire        w_cpu_p_HWRITE;
    wire [ 1:0] w_cpu_p_HTRANS;
    wire [ 2:0] w_cpu_p_HSIZE;
    wire [31:0] w_cpu_p_HADDR;
    wire [31:0] w_cpu_p_HWDATA;
    wire [31:0] w_cpu_p_HRDATA;
    wire        w_cpu_p_HREADY;

    // AXI fabric bus (asic_cpu_complex → ahb_to_axim)
    wire        w_cpu_x_HSEL;
    wire        w_cpu_x_HWRITE;
    wire [ 1:0] w_cpu_x_HTRANS;
    wire [ 2:0] w_cpu_x_HSIZE;
    wire [31:0] w_cpu_x_HADDR;
    wire [31:0] w_cpu_x_HWDATA;
    wire [31:0] w_cpu_x_HRDATA;
    wire        w_cpu_x_HREADY;

    //-----------------------------------------------------------------------------------
    // GPIO / UART0 wires (from periph_top)
    //-----------------------------------------------------------------------------------
    wire [31:0] w_gpio_out;
    wire [31:0] w_gpio_oe;
    wire        w_uart0_txd;
    wire        w_uart0_irq;
    wire        w_timer0_irq;
    wire [ 5:0] w_cpu_irq;

    assign o_gpio      = w_gpio_out;
    assign o_gpio_oe   = w_gpio_oe;
    assign o_uart0_txd = w_uart0_txd;

    //-----------------------------------------------------------------------------------
    // AXI fabric: ahb_to_axim → axim_xbar (one AXI4 master) → axim_to_axil → AXI4-Lite slaves
    //-----------------------------------------------------------------------------------
    // From ahb_to_axim, AXI4-Lite
    wire           w_m_axi_awvalid;
    wire           w_m_axi_awready;
    wire [AXA-1:0] w_m_axi_awaddr;
    wire           w_m_axi_arvalid;
    wire           w_m_axi_arready;
    wire [AXA-1:0] w_m_axi_araddr;
    wire           w_m_axi_wvalid;
    wire           w_m_axi_wready;
    wire [AXD-1:0] w_m_axi_wdata;
    wire [AXB-1:0] w_m_axi_wstrb;
    wire           w_m_axi_bvalid;
    wire           w_m_axi_bready;
    wire [1:0]     w_m_axi_bresp;
    wire           w_m_axi_rvalid;
    wire           w_m_axi_rready;
    wire [AXD-1:0] w_m_axi_rdata;
    wire [1:0]     w_m_axi_rresp;

    // Crossbar to bridges, AXI4: one element a slave
    wire [NS-1:0]          w_x_axi_awvalid;
    wire [NS-1:0]          w_x_axi_awready;
    wire [NS-1:0][AXA-1:0] w_x_axi_awaddr;
    wire [NS-1:0][AXM-1:0] w_x_axi_awid;
    wire [NS-1:0][7:0]     w_x_axi_awlen;
    wire [NS-1:0][2:0]     w_x_axi_awsize;
    wire [NS-1:0][1:0]     w_x_axi_awburst;
    wire [NS-1:0]          w_x_axi_arvalid;
    wire [NS-1:0]          w_x_axi_arready;
    wire [NS-1:0][AXA-1:0] w_x_axi_araddr;
    wire [NS-1:0][AXM-1:0] w_x_axi_arid;
    wire [NS-1:0][7:0]     w_x_axi_arlen;
    wire [NS-1:0][2:0]     w_x_axi_arsize;
    wire [NS-1:0][1:0]     w_x_axi_arburst;
    wire [NS-1:0]          w_x_axi_wvalid;
    wire [NS-1:0]          w_x_axi_wready;
    wire [NS-1:0][AXD-1:0] w_x_axi_wdata;
    wire [NS-1:0][AXB-1:0] w_x_axi_wstrb;
    wire [NS-1:0]          w_x_axi_wlast;
    wire [NS-1:0]          w_x_axi_bvalid;
    wire [NS-1:0]          w_x_axi_bready;
    wire [NS-1:0][1:0]     w_x_axi_bresp;
    wire [NS-1:0][AXM-1:0] w_x_axi_bid;
    wire [NS-1:0]          w_x_axi_rvalid;
    wire [NS-1:0]          w_x_axi_rready;
    wire [NS-1:0][AXD-1:0] w_x_axi_rdata;
    wire [NS-1:0][1:0]     w_x_axi_rresp;
    wire [NS-1:0][AXM-1:0] w_x_axi_rid;
    wire [NS-1:0]          w_x_axi_rlast;

    // Bridges to slaves, AXI4-Lite: one element a slave
    wire [NS-1:0]          w_s_axi_awvalid;
    wire [NS-1:0]          w_s_axi_awready;
    wire [NS-1:0][AXA-1:0] w_s_axi_awaddr;
    wire [NS-1:0]          w_s_axi_arvalid;
    wire [NS-1:0]          w_s_axi_arready;
    wire [NS-1:0][AXA-1:0] w_s_axi_araddr;
    wire [NS-1:0]          w_s_axi_wvalid;
    wire [NS-1:0]          w_s_axi_wready;
    wire [NS-1:0][AXD-1:0] w_s_axi_wdata;
    wire [NS-1:0][AXB-1:0] w_s_axi_wstrb;
    wire [NS-1:0]          w_s_axi_bvalid;
    wire [NS-1:0]          w_s_axi_bready;
    wire [NS-1:0][1:0]     w_s_axi_bresp;
    wire [NS-1:0]          w_s_axi_rvalid;
    wire [NS-1:0]          w_s_axi_rready;
    wire [NS-1:0][AXD-1:0] w_s_axi_rdata;
    wire [NS-1:0][1:0]     w_s_axi_rresp;

    // axim_sram's controls are active high; an SRAM's pins are active low
    wire           w_sram_ce, w_sram_oe, w_sram_we, w_sram_lb, w_sram_ub;

    assign o_sram_ce_n = !w_sram_ce;
    assign o_sram_oe_n = !w_sram_oe;
    assign o_sram_we_n = !w_sram_we;
    assign o_sram_lb_n = !w_sram_lb;
    assign o_sram_ub_n = !w_sram_ub;

    //===================================================================================
    // Module Instances
    //===================================================================================

    //-----------------------------------------------------------------------------------
    // DDR2 Controller (black-boxed — sky130 has no DDR2 PHY)
    // Phase 3: replace with liteDRAM DDR2 RTL.
    //-----------------------------------------------------------------------------------
    ddr2_controller u_ddr2_controller (
        //-----------------------------------//------------------------------------------
        // System clock / reset             // Direction, width, description
        //-----------------------------------//------------------------------------------
        .i_sys_clk              ( w_soc_clk                  ), // [I][1]     SoC clock
        .i_sys_rst_n            ( i_rst_n                     ), // [I][1]     Active-low reset
        //-----------------------------------//------------------------------------------
        // DDR2 physical interface          // Direction, width, description
        //-----------------------------------//------------------------------------------
        .o_ddr2_addr            ( o_ddr2_addr                ), // [O][13]    Row/col address
        .o_ddr2_ba              ( o_ddr2_ba                  ), // [O][3]     Bank address
        .o_ddr2_ras_n           ( o_ddr2_ras_n               ), // [O][1]     RAS#
        .o_ddr2_cas_n           ( o_ddr2_cas_n               ), // [O][1]     CAS#
        .o_ddr2_we_n            ( o_ddr2_we_n                ), // [O][1]     WE#
        .o_ddr2_ck_p            ( o_ddr2_ck_p                ), // [O][2]     CK+
        .o_ddr2_ck_n            ( o_ddr2_ck_n                ), // [O][2]     CK−
        .o_ddr2_cke             ( o_ddr2_cke                 ), // [O][2]     CKE
        .o_ddr2_cs_n            ( o_ddr2_cs_n                ), // [O][2]     CS#
        .o_ddr2_dm              ( o_ddr2_dm                  ), // [O][4]     DM
        .t_ddr2_dq              ( t_ddr2_dq                  ), // [IO][32]   DQ bus
        .t_ddr2_dqs_p           ( t_ddr2_dqs_p               ), // [IO][4]    DQS+
        .t_ddr2_dqs_n           ( t_ddr2_dqs_n               ), // [IO][4]    DQS−
        .o_ddr2_odt             ( o_ddr2_odt                 ), // [O][2]     ODT
        //-----------------------------------//------------------------------------------
        // Status                           // Direction, width, description
        //-----------------------------------//------------------------------------------
        .o_init_calib_complete  ( w_ddr2_init_calib_complete ), // [O][1]     DDR2 ready
        //-----------------------------------//------------------------------------------
        // MIG native app interface         // Direction, width, description
        //-----------------------------------//------------------------------------------
        .i_app_cmd              ( w_app_cmd                  ), // [I][3]     Command (R/W)
        .i_app_addr             ( w_app_addr                 ), // [I][27]    Word address
        .i_app_en               ( w_app_en                   ), // [I][1]     Command enable
        .o_app_rdy              ( w_app_rdy                  ), // [O][1]     Accept command
        .i_app_wdf_data         ( w_app_wdf_data             ), // [I][256]   Write data
        .i_app_wdf_mask         ( w_app_wdf_mask             ), // [I][32]    Write byte mask
        .i_app_wdf_wren         ( w_app_wdf_wren             ), // [I][1]     WDF write enable
        .i_app_wdf_end          ( w_app_wdf_end              ), // [I][1]     WDF last beat
        .o_app_wdf_rdy          ( w_app_wdf_rdy              ), // [O][1]     WDF FIFO ready
        .o_app_rd_data          ( w_app_rd_data              ), // [O][256]   Read data
        .o_app_rd_data_valid    ( w_app_rd_data_valid        ), // [O][1]     Read valid
        .o_app_rd_data_end      ( w_app_rd_data_end          )  // [O][1]     Read last beat
    );

    //-----------------------------------------------------------------------------------
    // PCIe Gen1/2 x4 Endpoint (permanently black-boxed — sky130 has no SerDes)
    // Expose TLP AXI-Stream interface at SoC boundary for external ASIC v2 integration.
    //-----------------------------------------------------------------------------------
    pcie_endpoint u_pcie_endpoint (
        //-----------------------------------//------------------------------------------
        // Clocks / resets                  // Direction, width, description
        //-----------------------------------//------------------------------------------
        .i_sys_clk              ( w_soc_clk                  ), // [I][1]    System clock
        .i_pcie_refclk          ( i_pcie_refclk              ), // [I][1]    100 MHz PCIe ref
        .i_pcie_perst_n         ( i_pcie_perst_n             ), // [I][1]    PCIe fundamental rst
        //-----------------------------------//------------------------------------------
        // PCIe serial lanes                // Direction, width, description
        //-----------------------------------//------------------------------------------
        .i_pcie_rxp             ( i_pcie_rxp                 ), // [I][4]    RX differential +
        .i_pcie_rxn             ( i_pcie_rxn                 ), // [I][4]    RX differential −
        .o_pcie_txp             ( o_pcie_txp                 ), // [O][4]    TX differential +
        .o_pcie_txn             ( o_pcie_txn                 ), // [O][4]    TX differential −
        //-----------------------------------//------------------------------------------
        // User interface                   // Direction, width, description
        //-----------------------------------//------------------------------------------
        .o_user_clk             ( w_pcie_user_clk            ), // [O][1]    User clock
        .o_user_reset           ( w_pcie_user_reset          ), // [O][1]    User reset
        .o_user_lnk_up          ( w_pcie_user_lnk_up         ), // [O][1]    Link status
        //-----------------------------------//------------------------------------------
        // TLP RX: endpoint → ddr_arb       // Direction, width, description
        //-----------------------------------//------------------------------------------
        .o_m_axis_rx_tdata      ( w_pcie_rx_tdata            ), // [O][64]   TLP inbound data
        .o_m_axis_rx_tkeep      ( w_pcie_rx_tkeep            ), // [O][8]    TLP byte enables
        .o_m_axis_rx_tvalid     ( w_pcie_rx_tvalid           ), // [O][1]    TLP valid
        .i_m_axis_rx_tready     ( w_pcie_rx_tready           ), // [I][1]    DMA ready
        .o_m_axis_rx_tlast      ( w_pcie_rx_tlast            ), // [O][1]    TLP end-of-packet
        //-----------------------------------//------------------------------------------
        // TLP TX: ddr_arb → endpoint       // Direction, width, description
        //-----------------------------------//------------------------------------------
        .i_s_axis_tx_tdata      ( w_pcie_tx_tdata            ), // [I][64]   Completion data
        .i_s_axis_tx_tkeep      ( w_pcie_tx_tkeep            ), // [I][8]    Completion byte en
        .i_s_axis_tx_tvalid     ( w_pcie_tx_tvalid           ), // [I][1]    Completion valid
        .o_s_axis_tx_tready     ( w_pcie_tx_tready           ), // [O][1]    Endpoint ready
        .i_s_axis_tx_tlast      ( w_pcie_tx_tlast            )  // [I][1]    Completion EOP
    );

    //-----------------------------------------------------------------------------------
    // DDR2 Arbiter — CPU I-bus + CPU D-bus + PCIe DMA → MIG native app interface
    // Source: iadtm_ip/units/memory/ddr_arb/hdl/ddr_arb.sv
    // Phase 3 adapts the memory-side interface for liteDRAM.
    //-----------------------------------------------------------------------------------
    ddr_arb u_ddr_arb (
        //-----------------------------------//------------------------------------------
        // Global                           // Direction, width, description
        //-----------------------------------//------------------------------------------
        .clk                    ( w_soc_clk                  ), // [I][1]    SoC clock
        .rst_n                   ( w_cpu_rst_n                 ), // [I][1]    Sync reset (2-FF)
        //-----------------------------------//------------------------------------------
        // Port 0 — CPU instruction bus     // Direction, width, description
        //-----------------------------------//------------------------------------------
        .instr_HSEL             ( w_cpu_i_HSEL               ), // [I][1]    I-bus select
        .instr_HWRITE           ( w_cpu_i_HWRITE             ), // [I][1]    I-bus write (always 0)
        .instr_HTRANS           ( w_cpu_i_HTRANS             ), // [I][2]    I-bus transfer type
        .instr_HSIZE            ( w_cpu_i_HSIZE              ), // [I][3]    I-bus transfer size
        .instr_HPROT            ( w_cpu_i_HPROT              ), // [I][4]    I-bus protection
        .instr_HADDR            ( w_cpu_i_HADDR              ), // [I][32]   I-bus address
        .instr_HWDATA           ( w_cpu_i_HWDATA             ), // [I][32]   I-bus write data
        .instr_HRDATA           ( w_cpu_i_HRDATA             ), // [O][32]   I-bus read data
        .instr_HREADY           ( w_cpu_i_HREADY             ), // [O][1]    I-bus ready
        //-----------------------------------//------------------------------------------
        // Port 1 — CPU data bus            // Direction, width, description
        //-----------------------------------//------------------------------------------
        .cpu_HSEL               ( w_cpu_d_HSEL               ), // [I][1]    D-bus select
        .cpu_HWRITE             ( w_cpu_d_HWRITE             ), // [I][1]    D-bus write enable
        .cpu_HTRANS             ( w_cpu_d_HTRANS             ), // [I][2]    D-bus transfer type
        .cpu_HSIZE              ( w_cpu_d_HSIZE              ), // [I][3]    D-bus transfer size
        .cpu_HADDR              ( w_cpu_d_HADDR              ), // [I][32]   D-bus address
        .cpu_HWDATA             ( w_cpu_d_HWDATA             ), // [I][32]   D-bus write data
        .cpu_HRDATA             ( w_cpu_d_HRDATA             ), // [O][32]   D-bus read data
        .cpu_HREADY             ( w_cpu_d_HREADY             ), // [O][1]    D-bus ready
        //-----------------------------------//------------------------------------------
        // Port 2 — PCIe AXI-Stream RX/TX  // Direction, width, description
        //-----------------------------------//------------------------------------------
        .pcie_rx_tdata          ( w_pcie_rx_tdata            ), // [I][64]   TLP inbound data
        .pcie_rx_tkeep          ( w_pcie_rx_tkeep            ), // [I][8]    TLP byte enables
        .pcie_rx_tvalid         ( w_pcie_rx_tvalid           ), // [I][1]    TLP valid
        .pcie_rx_tready         ( w_pcie_rx_tready           ), // [O][1]    DMA ready
        .pcie_rx_tlast          ( w_pcie_rx_tlast            ), // [I][1]    TLP last beat
        .pcie_tx_tdata          ( w_pcie_tx_tdata            ), // [O][64]   Completion data
        .pcie_tx_tkeep          ( w_pcie_tx_tkeep            ), // [O][8]    Completion byte en
        .pcie_tx_tvalid         ( w_pcie_tx_tvalid           ), // [O][1]    Completion valid
        .pcie_tx_tready         ( w_pcie_tx_tready           ), // [I][1]    Endpoint ready
        .pcie_tx_tlast          ( w_pcie_tx_tlast            ), // [O][1]    Completion last
        //-----------------------------------//------------------------------------------
        // MIG native app interface         // Direction, width, description
        //-----------------------------------//------------------------------------------
        .app_cmd                ( w_app_cmd                  ), // [O][3]    Command (R/W)
        .app_addr               ( w_app_addr                 ), // [O][27]   Word address
        .app_en                 ( w_app_en                   ), // [O][1]    Command enable
        .app_rdy                ( w_app_rdy                  ), // [I][1]    Accept command
        .app_wdf_data           ( w_app_wdf_data             ), // [O][256]  Write data
        .app_wdf_mask           ( w_app_wdf_mask             ), // [O][32]   Write byte mask
        .app_wdf_wren           ( w_app_wdf_wren             ), // [O][1]    WDF write enable
        .app_wdf_end            ( w_app_wdf_end              ), // [O][1]    WDF last beat
        .app_wdf_rdy            ( w_app_wdf_rdy              ), // [I][1]    WDF FIFO ready
        .app_rd_data            ( w_app_rd_data              ), // [I][256]  Read data
        .app_rd_data_valid      ( w_app_rd_data_valid        ), // [I][1]    Read valid
        .app_rd_data_end        ( w_app_rd_data_end          )  // [I][1]    Read last beat
    );

    //-----------------------------------------------------------------------------------
    // Four-core MIPS32 CPU complex, with the boot ROM and the address decoder
    //-----------------------------------------------------------------------------------
    asic_cpu_complex u_cpu (
        //-----------------------------------//------------------------------------------
        // Global                           // Direction, width, description
        //-----------------------------------//------------------------------------------
        .i_clk                  ( w_soc_clk                  ), // [I][1]    SoC clock
        .i_rst_n                ( w_cpu_rst_n                ), // [I][1]    SoC reset
        //-----------------------------------//------------------------------------------
        // Instruction bus → ddr_arb port 0 // Direction, width, description
        //-----------------------------------//------------------------------------------
        .i_HSEL                 ( w_cpu_i_HSEL               ), // [O][1]    I-bus select
        .i_HWRITE               ( w_cpu_i_HWRITE             ), // [O][1]    I-bus write
        .i_HTRANS               ( w_cpu_i_HTRANS             ), // [O][2]    I-bus transfer type
        .i_HSIZE                ( w_cpu_i_HSIZE              ), // [O][3]    I-bus transfer size
        .i_HPROT                ( w_cpu_i_HPROT              ), // [O][4]    I-bus protection
        .i_HADDR                ( w_cpu_i_HADDR              ), // [O][32]   I-bus address
        .i_HWDATA               ( w_cpu_i_HWDATA             ), // [O][32]   I-bus write data
        .i_HRDATA               ( w_cpu_i_HRDATA             ), // [I][32]   I-bus read data
        .i_HREADY               ( w_cpu_i_HREADY             ), // [I][1]    I-bus ready
        //-----------------------------------//------------------------------------------
        // Data DDR bus → ddr_arb port 1    // Direction, width, description
        //-----------------------------------//------------------------------------------
        .d_HSEL                 ( w_cpu_d_HSEL               ), // [O][1]    D-bus select
        .d_HWRITE               ( w_cpu_d_HWRITE             ), // [O][1]    D-bus write enable
        .d_HTRANS               ( w_cpu_d_HTRANS             ), // [O][2]    D-bus transfer type
        .d_HSIZE                ( w_cpu_d_HSIZE              ), // [O][3]    D-bus transfer size
        .d_HADDR                ( w_cpu_d_HADDR              ), // [O][32]   D-bus address
        .d_HWDATA               ( w_cpu_d_HWDATA             ), // [O][32]   D-bus write data
        .d_HRDATA               ( w_cpu_d_HRDATA             ), // [I][32]   D-bus read data
        .d_HREADY               ( w_cpu_d_HREADY             ), // [I][1]    D-bus ready
        //-----------------------------------//------------------------------------------
        // Peripheral bus → periph_top      // Direction, width, description
        //-----------------------------------//------------------------------------------
        .p_HSEL                 ( w_cpu_p_HSEL               ), // [O][1]    P-bus select
        .p_HWRITE               ( w_cpu_p_HWRITE             ), // [O][1]    P-bus write enable
        .p_HTRANS               ( w_cpu_p_HTRANS             ), // [O][2]    P-bus transfer type
        .p_HSIZE                ( w_cpu_p_HSIZE              ), // [O][3]    P-bus transfer size
        .p_HADDR                ( w_cpu_p_HADDR              ), // [O][32]   P-bus address
        .p_HWDATA               ( w_cpu_p_HWDATA             ), // [O][32]   P-bus write data
        .p_HRDATA               ( w_cpu_p_HRDATA             ), // [I][32]   P-bus read data
        .p_HREADY               ( w_cpu_p_HREADY             ), // [I][1]    P-bus ready
        .x_HSEL                 ( w_cpu_x_HSEL               ), // [O][1]    X-bus select
        .x_HWRITE               ( w_cpu_x_HWRITE             ), // [O][1]    X-bus write enable
        .x_HTRANS               ( w_cpu_x_HTRANS             ), // [O][2]    X-bus transfer type
        .x_HSIZE                ( w_cpu_x_HSIZE              ), // [O][3]    X-bus transfer size
        .x_HADDR                ( w_cpu_x_HADDR              ), // [O][32]   X-bus address
        .x_HWDATA               ( w_cpu_x_HWDATA             ), // [O][32]   X-bus write data
        .x_HRDATA               ( w_cpu_x_HRDATA             ), // [I][32]   X-bus read data
        .x_HREADY               ( w_cpu_x_HREADY             ), // [I][1]    X-bus ready
        .i_hw_irq               ( w_cpu_irq                  )  // [I][6]    Peripheral interrupts
    );

    //-----------------------------------------------------------------------------------
    // Peripheral subsystem — GPIO + UART0 + Timer0
    //-----------------------------------------------------------------------------------
    periph_top u_periph (
        //-----------------------------------//------------------------------------------
        // Global                           // Direction, width, description
        //-----------------------------------//------------------------------------------
        .clk                    ( w_soc_clk                  ), // [I][1]    SoC clock
        .rst_n                   ( w_cpu_rst_n                 ), // [I][1]    Active-low reset
        //-----------------------------------//------------------------------------------
        // AHB slave (from CPU p-bus)       // Direction, width, description
        //-----------------------------------//------------------------------------------
        .HSEL                   ( w_cpu_p_HSEL               ), // [I][1]    Peripheral select
        .HWRITE                 ( w_cpu_p_HWRITE             ), // [I][1]    Write enable
        .HTRANS                 ( w_cpu_p_HTRANS             ), // [I][2]    Transfer type
        .HSIZE                  ( w_cpu_p_HSIZE              ), // [I][3]    Transfer size
        .HADDR                  ( w_cpu_p_HADDR              ), // [I][32]   Address
        .HWDATA                 ( w_cpu_p_HWDATA             ), // [I][32]   Write data
        .HRDATA                 ( w_cpu_p_HRDATA             ), // [O][32]   Read data
        .HREADY                 ( w_cpu_p_HREADY             ), // [O][1]    Transfer complete
        //-----------------------------------//------------------------------------------
        // GPIO                             // Direction, width, description
        //-----------------------------------//------------------------------------------
        .gpio_out               ( w_gpio_out                 ), // [O][32]   Output data
        .gpio_oe                ( w_gpio_oe                  ), // [O][32]   Output enable
        .gpio_in                ( i_gpio                     ), // [I][32]   Input from pads
        //-----------------------------------//------------------------------------------
        // UART0                            // Direction, width, description
        //-----------------------------------//------------------------------------------
        .uart0_txd              ( w_uart0_txd                ), // [O][1]    UART0 TX
        .uart0_rxd              ( i_uart0_rxd                ), // [I][1]    UART0 RX
        .uart0_irq              ( w_uart0_irq                ), // [O][1]    UART0 RX interrupt
        //-----------------------------------//------------------------------------------
        // Timer0                           // Direction, width, description
        //-----------------------------------//------------------------------------------
        .timer0_irq             ( w_timer0_irq               ), // [O][1]    Timer interrupt
        .cpu_irq                ( w_cpu_irq                  )  // [O][6]    CPU hardware interrupts
    );

    //-----------------------------------------------------------------------------------
    // CPU data bus to AXI4-Lite. An error response reads 0 here and is otherwise dropped: the
    // cores have no bus-error input.
    //-----------------------------------------------------------------------------------
    ahb_to_axim #( .A ( AXA ), .D ( AXD )) u_ahb_to_axim (
        .clk                    ( w_soc_clk                  ),
        .rst_n                  ( w_cpu_rst_n                ),
        .HSEL                   ( w_cpu_x_HSEL               ),
        .HWRITE                 ( w_cpu_x_HWRITE             ),
        .HTRANS                 ( w_cpu_x_HTRANS             ),
        .HSIZE                  ( w_cpu_x_HSIZE              ),
        .HADDR                  ( w_cpu_x_HADDR              ),
        .HWDATA                 ( w_cpu_x_HWDATA             ),
        .HREADY                 ( 1'b1                       ),
        .HRDATA                 ( w_cpu_x_HRDATA             ),
        .HREADYOUT              ( w_cpu_x_HREADY             ),
        .HRESP                  (                            ),
        .m_axi_awvalid          ( w_m_axi_awvalid            ),
        .m_axi_awready          ( w_m_axi_awready            ),
        .m_axi_awaddr           ( w_m_axi_awaddr             ),
        .m_axi_wvalid           ( w_m_axi_wvalid             ),
        .m_axi_wready           ( w_m_axi_wready             ),
        .m_axi_wdata            ( w_m_axi_wdata              ),
        .m_axi_wstrb            ( w_m_axi_wstrb              ),
        .m_axi_bvalid           ( w_m_axi_bvalid             ),
        .m_axi_bready           ( w_m_axi_bready             ),
        .m_axi_bresp            ( w_m_axi_bresp              ),
        .m_axi_arvalid          ( w_m_axi_arvalid            ),
        .m_axi_arready          ( w_m_axi_arready            ),
        .m_axi_araddr           ( w_m_axi_araddr             ),
        .m_axi_rvalid           ( w_m_axi_rvalid             ),
        .m_axi_rready           ( w_m_axi_rready             ),
        .m_axi_rdata            ( w_m_axi_rdata              ),
        .m_axi_rresp            ( w_m_axi_rresp              )
    );

    //-----------------------------------------------------------------------------------
    // Crossbar. Its one master sends single beats. PCIe reaches DDR2 through ddr_arb, not this.
    //-----------------------------------------------------------------------------------
    axim_xbar
    #(  .NM                     ( 1                          ),
        .NS                     ( NS                         ),
        .IDW                    ( AXI                        ),
        .AW                     ( AXA                        ),
        .DW                     ( AXD                        ),
        .MAXO                   ( 1                          ),
        .BASE                   ( AXI_BASE                   ),
        .MASK                   ( AXI_MASK                   ))
    u_axim_xbar (
        .clk                    ( w_soc_clk                  ),
        .rst_n                  ( w_cpu_rst_n                ),
        .s_awvalid              ( w_m_axi_awvalid            ),
        .s_awready              ( w_m_axi_awready            ),
        .s_awid                 ( '0                         ),
        .s_awaddr               ( w_m_axi_awaddr             ),
        .s_awlen                ( 8'd0                       ),
        .s_awsize               ( 3'd2                       ),
        .s_awburst              ( 2'b01                      ),
        .s_wvalid               ( w_m_axi_wvalid             ),
        .s_wready               ( w_m_axi_wready             ),
        .s_wdata                ( w_m_axi_wdata              ),
        .s_wstrb                ( w_m_axi_wstrb              ),
        .s_wlast                ( 1'b1                       ),
        .s_bvalid               ( w_m_axi_bvalid             ),
        .s_bready               ( w_m_axi_bready             ),
        .s_bid                  (                            ),
        .s_bresp                ( w_m_axi_bresp              ),
        .s_arvalid              ( w_m_axi_arvalid            ),
        .s_arready              ( w_m_axi_arready            ),
        .s_arid                 ( '0                         ),
        .s_araddr               ( w_m_axi_araddr             ),
        .s_arlen                ( 8'd0                       ),
        .s_arsize               ( 3'd2                       ),
        .s_arburst              ( 2'b01                      ),
        .s_rvalid               ( w_m_axi_rvalid             ),
        .s_rready               ( w_m_axi_rready             ),
        .s_rid                  (                            ),
        .s_rdata                ( w_m_axi_rdata              ),
        .s_rresp                ( w_m_axi_rresp              ),
        .s_rlast                (                            ),
        .s_awlock               ( 1'b0                       ),
        .s_awprot               ( 3'b000                     ),
        .s_arlock               ( 1'b0                       ),
        .s_arprot               ( 3'b000                     ),
        .m_awvalid              ( w_x_axi_awvalid            ),
        .m_awready              ( w_x_axi_awready            ),
        .m_awid                 ( w_x_axi_awid               ),
        .m_awaddr               ( w_x_axi_awaddr             ),
        .m_awlen                ( w_x_axi_awlen              ),
        .m_awsize               ( w_x_axi_awsize             ),
        .m_awburst              ( w_x_axi_awburst            ),
        .m_wvalid               ( w_x_axi_wvalid             ),
        .m_wready               ( w_x_axi_wready             ),
        .m_wdata                ( w_x_axi_wdata              ),
        .m_wstrb                ( w_x_axi_wstrb              ),
        .m_wlast                ( w_x_axi_wlast              ),
        .m_bvalid               ( w_x_axi_bvalid             ),
        .m_bready               ( w_x_axi_bready             ),
        .m_bid                  ( w_x_axi_bid                ),
        .m_bresp                ( w_x_axi_bresp              ),
        .m_arvalid              ( w_x_axi_arvalid            ),
        .m_arready              ( w_x_axi_arready            ),
        .m_arid                 ( w_x_axi_arid               ),
        .m_araddr               ( w_x_axi_araddr             ),
        .m_arlen                ( w_x_axi_arlen              ),
        .m_arsize               ( w_x_axi_arsize             ),
        .m_arburst              ( w_x_axi_arburst            ),
        .m_rvalid               ( w_x_axi_rvalid             ),
        .m_rready               ( w_x_axi_rready             ),
        .m_rid                  ( w_x_axi_rid                ),
        .m_rdata                ( w_x_axi_rdata              ),
        .m_rresp                ( w_x_axi_rresp              ),
        .m_rlast                ( w_x_axi_rlast              ),
        .m_awlock               (                            ),
        .m_awprot               (                            ),
        .m_arlock               (                            ),
        .m_arprot               (                            )
    );

    //-----------------------------------------------------------------------------------
    // AXI4 to AXI4-Lite, one bridge a slave
    //-----------------------------------------------------------------------------------
    for (genvar s = 0; s < NS; s++) begin : g_axil
        axim_to_axil
        #(  .IDW                ( AXM                        ),
            .A                  ( AXA                        ),
            .D                  ( AXD                        ))
        u_axim_to_axil (
            .i_clk              ( w_soc_clk                  ),
            .i_rst_n            ( w_cpu_rst_n                ),
            .i_s_axi_awvalid    ( w_x_axi_awvalid[s]         ),
            .o_s_axi_awready    ( w_x_axi_awready[s]         ),
            .i_s_axi_awid       ( w_x_axi_awid[s]            ),
            .i_s_axi_awaddr     ( w_x_axi_awaddr[s]          ),
            .i_s_axi_awlen      ( w_x_axi_awlen[s]           ),
            .i_s_axi_awsize     ( w_x_axi_awsize[s]          ),
            .i_s_axi_awburst    ( w_x_axi_awburst[s]         ),
            .i_s_axi_wvalid     ( w_x_axi_wvalid[s]          ),
            .o_s_axi_wready     ( w_x_axi_wready[s]          ),
            .i_s_axi_wdata      ( w_x_axi_wdata[s]           ),
            .i_s_axi_wstrb      ( w_x_axi_wstrb[s]           ),
            .i_s_axi_wlast      ( w_x_axi_wlast[s]           ),
            .o_s_axi_bvalid     ( w_x_axi_bvalid[s]          ),
            .i_s_axi_bready     ( w_x_axi_bready[s]          ),
            .o_s_axi_bid        ( w_x_axi_bid[s]             ),
            .o_s_axi_bresp      ( w_x_axi_bresp[s]           ),
            .i_s_axi_arvalid    ( w_x_axi_arvalid[s]         ),
            .o_s_axi_arready    ( w_x_axi_arready[s]         ),
            .i_s_axi_arid       ( w_x_axi_arid[s]            ),
            .i_s_axi_araddr     ( w_x_axi_araddr[s]          ),
            .i_s_axi_arlen      ( w_x_axi_arlen[s]           ),
            .i_s_axi_arsize     ( w_x_axi_arsize[s]          ),
            .i_s_axi_arburst    ( w_x_axi_arburst[s]         ),
            .o_s_axi_rvalid     ( w_x_axi_rvalid[s]          ),
            .i_s_axi_rready     ( w_x_axi_rready[s]          ),
            .o_s_axi_rid        ( w_x_axi_rid[s]             ),
            .o_s_axi_rdata      ( w_x_axi_rdata[s]           ),
            .o_s_axi_rresp      ( w_x_axi_rresp[s]           ),
            .o_s_axi_rlast      ( w_x_axi_rlast[s]           ),
            .o_m_axi_awvalid    ( w_s_axi_awvalid[s]         ),
            .i_m_axi_awready    ( w_s_axi_awready[s]         ),
            .o_m_axi_awaddr     ( w_s_axi_awaddr[s]          ),
            .o_m_axi_wvalid     ( w_s_axi_wvalid[s]          ),
            .i_m_axi_wready     ( w_s_axi_wready[s]          ),
            .o_m_axi_wdata      ( w_s_axi_wdata[s]           ),
            .o_m_axi_wstrb      ( w_s_axi_wstrb[s]           ),
            .i_m_axi_bvalid     ( w_s_axi_bvalid[s]          ),
            .o_m_axi_bready     ( w_s_axi_bready[s]          ),
            .i_m_axi_bresp      ( w_s_axi_bresp[s]           ),
            .o_m_axi_arvalid    ( w_s_axi_arvalid[s]         ),
            .i_m_axi_arready    ( w_s_axi_arready[s]         ),
            .o_m_axi_araddr     ( w_s_axi_araddr[s]          ),
            .i_m_axi_rvalid     ( w_s_axi_rvalid[s]          ),
            .o_m_axi_rready     ( w_s_axi_rready[s]          ),
            .i_m_axi_rdata      ( w_s_axi_rdata[s]           ),
            .i_m_axi_rresp      ( w_s_axi_rresp[s]           )
        );
    end : g_axil

    //-----------------------------------------------------------------------------------
    // Off-chip SRAM, 16 bits wide. WSTRB drives LB# and UB#, so a byte write leaves its neighbour.
    // A read takes 1 + SRAM_READ_WAIT clocks; a write puts its WE# pulse inside the address window.
    //-----------------------------------------------------------------------------------
    axim_sram
    #(  .A                      ( AXA                        ),
        .D                      ( AXD                        ),
        .ADDR_WIDTH             ( SRAM_ADDRESS_WIDTH         ),
        .READ_WAIT              ( SRAM_READ_WAIT             ),
        .WRITE_SETUP            ( SRAM_WRITE_SETUP           ),
        .WRITE_PULSE            ( SRAM_WRITE_PULSE           ),
        .WRITE_HOLD             ( SRAM_WRITE_HOLD            ))
    u_axim_sram_0 (
        .i_clk                  ( w_soc_clk                  ),
        .i_rst_n                ( w_cpu_rst_n                ),
        .i_s_axi_awvalid        ( w_s_axi_awvalid[SRAM]      ),
        .o_s_axi_awready        ( w_s_axi_awready[SRAM]      ),
        .i_s_axi_awaddr         ( w_s_axi_awaddr[SRAM] - SRAM_BASE ),
        .i_s_axi_wvalid         ( w_s_axi_wvalid[SRAM]       ),
        .o_s_axi_wready         ( w_s_axi_wready[SRAM]       ),
        .i_s_axi_wdata          ( w_s_axi_wdata[SRAM]        ),
        .i_s_axi_wstrb          ( w_s_axi_wstrb[SRAM]        ),
        .o_s_axi_bvalid         ( w_s_axi_bvalid[SRAM]       ),
        .i_s_axi_bready         ( w_s_axi_bready[SRAM]       ),
        .o_s_axi_bresp          ( w_s_axi_bresp[SRAM]        ),
        .i_s_axi_arvalid        ( w_s_axi_arvalid[SRAM]      ),
        .o_s_axi_arready        ( w_s_axi_arready[SRAM]      ),
        .i_s_axi_araddr         ( w_s_axi_araddr[SRAM] - SRAM_BASE ),
        .o_s_axi_rvalid         ( w_s_axi_rvalid[SRAM]       ),
        .i_s_axi_rready         ( w_s_axi_rready[SRAM]       ),
        .o_s_axi_rdata          ( w_s_axi_rdata[SRAM]        ),
        .o_s_axi_rresp          ( w_s_axi_rresp[SRAM]        ),
        .clk_o                  (                            ),
        .addr_o                 ( o_sram_address             ),
        .addr_valid_o           (                            ),
        .cntl_reg_enable_o      (                            ),
        .chip_enable_o          ( w_sram_ce                  ),
        .output_enable_o        ( w_sram_oe                  ),
        .write_en_o             ( w_sram_we                  ),
        .lower_byte_en_o        ( w_sram_lb                  ),
        .upper_byte_en_o        ( w_sram_ub                  ),
        .data_io                ( t_sram_io                  ),
        .wait_i                 ( 1'b0                       )
    );

    //-----------------------------------------------------------------------------------
    // UART1. It has no interrupt output: software polls STATUS.
    //-----------------------------------------------------------------------------------
    axim_uart
    #(  .CLK_FREQ               ( CLK_FREQ                   ),
        .AXA                    ( AXA                        ),
        .AXD                    ( AXD                        ),
        .RATE_PIPE              ( 1'b1                       ))  // the bit rate's multiply has its own clock
    u_axim_uart_1 (
        .s_axim_clk             ( w_soc_clk                  ),
        .s_axim_rst_n           ( w_cpu_rst_n                ),
        .s_axim_awvalid         ( w_s_axi_awvalid[UART1]     ),
        .s_axim_awready         ( w_s_axi_awready[UART1]     ),
        .s_axim_awaddr          ( w_s_axi_awaddr[UART1]      ),
        .s_axim_awlen           ( 8'd0                       ),
        .s_axim_awsize          ( 3'd2                       ),
        .s_axim_awburst         ( 2'b01                      ),
        .s_axim_wvalid          ( w_s_axi_wvalid[UART1]      ),
        .s_axim_wready          ( w_s_axi_wready[UART1]      ),
        .s_axim_wdata           ( w_s_axi_wdata[UART1]       ),
        .s_axim_wstrb           ( w_s_axi_wstrb[UART1]       ),
        .s_axim_wlast           ( 1'b1                       ),
        .s_axim_bvalid          ( w_s_axi_bvalid[UART1]      ),
        .s_axim_bready          ( w_s_axi_bready[UART1]      ),
        .s_axim_bresp           ( w_s_axi_bresp[UART1]       ),
        .s_axim_arvalid         ( w_s_axi_arvalid[UART1]     ),
        .s_axim_arready         ( w_s_axi_arready[UART1]     ),
        .s_axim_araddr          ( w_s_axi_araddr[UART1]      ),
        .s_axim_arlen           ( 8'd0                       ),
        .s_axim_arsize          ( 3'd2                       ),
        .s_axim_arburst         ( 2'b01                      ),
        .s_axim_rvalid          ( w_s_axi_rvalid[UART1]      ),
        .s_axim_rready          ( w_s_axi_rready[UART1]      ),
        .s_axim_rdata           ( w_s_axi_rdata[UART1]       ),
        .s_axim_rresp           ( w_s_axi_rresp[UART1]       ),
        .s_axim_rlast           (                            ),
        .TxD                    ( o_uart1_txd                ),
        .RxD                    ( i_uart1_rxd                )
    );

endmodule : asic_top
`default_nettype wire
