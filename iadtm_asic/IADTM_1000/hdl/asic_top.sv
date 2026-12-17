
//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        asic_top.sv
//  Module:      asic_top
//  Description:
//      Top-level ASIC integration for the IADTM_1000 SoC targeting SkyWater sky130A.
//      Instantiates the full SoC IP set matching both FPGA reference designs:
//        - 2-core MIPS32 CPU complex (mips32_1x2)
//        - DDR2 256 MB controller (ddr2_controller — black-boxed; liteDRAM Phase 3)
//        - DDR2 arbiter, CPU I-bus + D-bus + PCIe DMA (ddr_arb)
//        - PCIe Gen1/2 x4 endpoint (pcie_endpoint — permanently black-boxed)
//        - Peripheral subsystem: GPIO + UART0 + Timer0 (periph_top)
//        - Off-chip SRAM controller (axim_sram — AXI4-Lite slave, fabric stub, Phase 3)
//        - UART1 AXI4-MM UART (axim_uart — fabric stub, Phase 3)
//      2-FF reset synchronizer bridges board async reset into the DDR2 ui_clk domain.
//
//  Date:        2026-05-01
//---------------------------------------------------------------------------------------
`default_nettype none

module asic_top
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer SRAM_ADDRESS_WIDTH = 18,  // SRAM address bus width in bits
    parameter integer SRAM_DATA_WIDTH    = 16   // SRAM data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                          i_clk,              // Board oscillator (feeds DDR2 ctrl)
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
    output wire                          o_sram_oe,          // SRAM output enable
    output wire                          o_sram_we,          // SRAM write enable
    output wire                          o_sram_ce,          // SRAM chip enable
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
    localparam int AXA =  32;       // AXI address bus width (matches axim_uart default)
    localparam int AXL =   8;       // AXI burst-length width
    localparam int AXS =   3;       // AXI burst-size width
    localparam int AXT =   2;       // AXI burst-type width
    localparam int AXD =  64;       // AXI data bus width
    localparam int AXB = AXD / 8;   // AXI byte-strobe width (derived)
    localparam int AXR =   2;       // AXI response width

    //-----------------------------------------------------------------------------------
    // DDR2 controller clock / reset outputs
    //-----------------------------------------------------------------------------------
    wire        w_ui_clk;               // UI clock from DDR2 controller (drives all SoC)
    wire        w_ui_clk_sync_rst;      // Synchronous reset from DDR2 controller
    wire        w_ddr2_init_calib_complete; // DDR2 calibration done flag

    //-----------------------------------------------------------------------------------
    // 2-FF reset synchronizer — board async reset → w_ui_clk domain
    //-----------------------------------------------------------------------------------
    reg [1:0] r_cpu_rst_n_sync;

    always_ff @(posedge w_ui_clk or negedge i_rst_n) begin
        if (!i_rst_n)
            r_cpu_rst_n_sync <= 2'b00;
        else
            r_cpu_rst_n_sync <= {r_cpu_rst_n_sync[0], ~w_ui_clk_sync_rst};
    end

    wire w_cpu_rst_n = r_cpu_rst_n_sync[1];

    //-----------------------------------------------------------------------------------
    // Heartbeat counter — ~0.75 Hz at 100 MHz ui_clk (bit[26] of 27-bit counter)
    //-----------------------------------------------------------------------------------
    reg [26:0] r_heartbeat_cnt;

    always_ff @(posedge w_ui_clk or negedge i_rst_n) begin
        if (!i_rst_n)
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
    // Instruction bus (mips32_1x2 → ddr_arb port 0)
    wire        w_cpu_i_HSEL;
    wire        w_cpu_i_HWRITE;
    wire [ 1:0] w_cpu_i_HTRANS;
    wire [ 2:0] w_cpu_i_HSIZE;
    wire [ 3:0] w_cpu_i_HPROT;
    wire [31:0] w_cpu_i_HADDR;
    wire [31:0] w_cpu_i_HWDATA;
    wire [31:0] w_cpu_i_HRDATA;
    wire        w_cpu_i_HREADY;

    // Data DDR bus (mips32_1x2 → ddr_arb port 1)
    wire        w_cpu_d_HSEL;
    wire        w_cpu_d_HWRITE;
    wire [ 1:0] w_cpu_d_HTRANS;
    wire [ 2:0] w_cpu_d_HSIZE;
    wire [31:0] w_cpu_d_HADDR;
    wire [31:0] w_cpu_d_HWDATA;
    wire [31:0] w_cpu_d_HRDATA;
    wire        w_cpu_d_HREADY;

    // Peripheral bus (mips32_1x2 → periph_top)
    wire        w_cpu_p_HSEL;
    wire        w_cpu_p_HWRITE;
    wire [ 1:0] w_cpu_p_HTRANS;
    wire [ 2:0] w_cpu_p_HSIZE;
    wire [31:0] w_cpu_p_HADDR;
    wire [31:0] w_cpu_p_HWDATA;
    wire [31:0] w_cpu_p_HRDATA;
    wire        w_cpu_p_HREADY;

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
    // UART1 AXI-MM stub wires — TODO Phase 3: connect to AXI-MM crossbar
    //-----------------------------------------------------------------------------------
    wire [AXA-1:0] w_axim_uart1_awaddr;
    wire [AXL-1:0] w_axim_uart1_awlen;
    wire [AXS-1:0] w_axim_uart1_awsize;
    wire [AXT-1:0] w_axim_uart1_awburst;
    wire           w_axim_uart1_awvalid;
    wire           w_axim_uart1_awready;
    wire [AXD-1:0] w_axim_uart1_wdata;
    wire [AXB-1:0] w_axim_uart1_wstrb;
    wire           w_axim_uart1_wlast;
    wire           w_axim_uart1_wvalid;
    wire           w_axim_uart1_wready;
    wire [AXR-1:0] w_axim_uart1_bresp;
    wire           w_axim_uart1_bvalid;
    wire           w_axim_uart1_bready;
    wire [AXA-1:0] w_axim_uart1_araddr;
    wire [AXL-1:0] w_axim_uart1_arlen;
    wire [AXS-1:0] w_axim_uart1_arsize;
    wire [AXT-1:0] w_axim_uart1_arburst;
    wire           w_axim_uart1_arvalid;
    wire           w_axim_uart1_arready;
    wire [AXD-1:0] w_axim_uart1_rdata;
    wire [AXR-1:0] w_axim_uart1_rresp;
    wire           w_axim_uart1_rvalid;
    wire           w_axim_uart1_rlast;
    wire           w_axim_uart1_rready;

    assign w_axim_uart1_awaddr  = '0;
    assign w_axim_uart1_awlen   = '0;
    assign w_axim_uart1_awsize  = '0;
    assign w_axim_uart1_awburst = '0;
    assign w_axim_uart1_awvalid = 1'b0;
    assign w_axim_uart1_wdata   = '0;
    assign w_axim_uart1_wstrb   = '0;
    assign w_axim_uart1_wlast   = 1'b0;
    assign w_axim_uart1_wvalid  = 1'b0;
    assign w_axim_uart1_bready  = 1'b0;
    assign w_axim_uart1_araddr  = '0;
    assign w_axim_uart1_arlen   = '0;
    assign w_axim_uart1_arsize  = '0;
    assign w_axim_uart1_arburst = '0;
    assign w_axim_uart1_arvalid = 1'b0;
    assign w_axim_uart1_rready  = 1'b0;

    //-----------------------------------------------------------------------------------
    // SRAM AXI4-Lite stub wires — TODO Phase 3: connect to AXI-MM crossbar
    //-----------------------------------------------------------------------------------
    wire [AXA-1:0] w_axi_sram_awaddr;
    wire           w_axi_sram_awvalid;
    wire           w_axi_sram_awready;
    wire [   31:0] w_axi_sram_wdata;
    wire [    3:0] w_axi_sram_wstrb;
    wire           w_axi_sram_wvalid;
    wire           w_axi_sram_wready;
    wire [AXR-1:0] w_axi_sram_bresp;
    wire           w_axi_sram_bvalid;
    wire           w_axi_sram_bready;
    wire [AXA-1:0] w_axi_sram_araddr;
    wire           w_axi_sram_arvalid;
    wire           w_axi_sram_arready;
    wire [   31:0] w_axi_sram_rdata;
    wire [AXR-1:0] w_axi_sram_rresp;
    wire           w_axi_sram_rvalid;
    wire           w_axi_sram_rready;
    wire                          w_sram_addr_valid;
    wire                          w_sram_cntl_reg_en;
    wire                          w_sram_clk_o;
    wire                          w_sram_lbe;
    wire                          w_sram_ube;

    assign w_axi_sram_awaddr  = '0;
    assign w_axi_sram_awvalid = 1'b0;
    assign w_axi_sram_wdata   = '0;
    assign w_axi_sram_wstrb   = '0;
    assign w_axi_sram_wvalid  = 1'b0;
    assign w_axi_sram_bready  = 1'b0;
    assign w_axi_sram_araddr  = '0;
    assign w_axi_sram_arvalid = 1'b0;
    assign w_axi_sram_rready  = 1'b0;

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
        .i_sys_clk              ( i_clk                      ), // [I][1]     Board oscillator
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
        // UI clock and status              // Direction, width, description
        //-----------------------------------//------------------------------------------
        .o_ui_clk               ( w_ui_clk                   ), // [O][1]     UI clock (SoC clock)
        .o_ui_clk_sync_rst      ( w_ui_clk_sync_rst          ), // [O][1]     UI sync reset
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
        .i_sys_clk              ( i_clk                      ), // [I][1]    System clock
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
        .clk                    ( w_ui_clk                   ), // [I][1]    MIG UI clock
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
    // 2-core MIPS32 CPU complex
    //-----------------------------------------------------------------------------------
    mips32_1x2 u_cpu (
        //-----------------------------------//------------------------------------------
        // Global                           // Direction, width, description
        //-----------------------------------//------------------------------------------
        .cpu_clk                ( w_ui_clk                   ), // [I][1]    CPU clock (= ui_clk)
        .cpu_rst_n               ( w_cpu_rst_n                 ), // [I][1]    CPU reset (2-FF sync)
        .core_enable            ( 2'b11                      ), // [I][2]    Start both cores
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
        .hw_irq                 ( w_cpu_irq                  ), // [I][6]    Peripheral interrupts
        .nmi                    ( '0                         ), // [I][N]    No NMI source (FEAT-051)
        .soft_reset             ( '0                         ), // [I][N]    No soft-reset source
        .dint                   ( '0                         ),  // [I][N]    No EJTAG probe (EJTAG = 0)
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst()
    );

    //-----------------------------------------------------------------------------------
    // Peripheral subsystem — GPIO + UART0 + Timer0
    //-----------------------------------------------------------------------------------
    periph_top u_periph (
        //-----------------------------------//------------------------------------------
        // Global                           // Direction, width, description
        //-----------------------------------//------------------------------------------
        .clk                    ( w_ui_clk                   ), // [I][1]    SoC clock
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
    // Off-chip SRAM: AXI4-Lite slave (16-bit SRAM; SRAM_DATA_WIDTH must be 16)
    //-----------------------------------------------------------------------------------
    axim_sram
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                      ( AXA                        ), // AXI address width
        .D                      ( 32                         ), // AXI data width
        .ADDR_WIDTH             ( SRAM_ADDRESS_WIDTH         )) // SRAM address bus width
    u_axim_sram_0
    (   //-----------------------------------------//------------------------------------
        // Clock and reset                         // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk                  ( w_ui_clk                   ), // [I][1]          SoC clock
        .i_rst_n                ( w_cpu_rst_n                ), // [I][1]          Active-low reset (2-FF sync)
        //-----------------------------------------//------------------------------------
        // AXI4-Lite slave (TODO Phase 3: crossbar) // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_s_axi_awvalid        ( w_axi_sram_awvalid         ), // [I][1]
        .o_s_axi_awready        ( w_axi_sram_awready         ), // [O][1]
        .i_s_axi_awaddr         ( w_axi_sram_awaddr          ), // [I][AXA]
        .i_s_axi_wvalid         ( w_axi_sram_wvalid          ), // [I][1]
        .o_s_axi_wready         ( w_axi_sram_wready          ), // [O][1]
        .i_s_axi_wdata          ( w_axi_sram_wdata           ), // [I][32]
        .i_s_axi_wstrb          ( w_axi_sram_wstrb           ), // [I][4]
        .o_s_axi_bvalid         ( w_axi_sram_bvalid          ), // [O][1]
        .i_s_axi_bready         ( w_axi_sram_bready          ), // [I][1]
        .o_s_axi_bresp          ( w_axi_sram_bresp           ), // [O][2]
        .i_s_axi_arvalid        ( w_axi_sram_arvalid         ), // [I][1]
        .o_s_axi_arready        ( w_axi_sram_arready         ), // [O][1]
        .i_s_axi_araddr         ( w_axi_sram_araddr          ), // [I][AXA]
        .o_s_axi_rvalid         ( w_axi_sram_rvalid          ), // [O][1]
        .i_s_axi_rready         ( w_axi_sram_rready          ), // [I][1]
        .o_s_axi_rdata          ( w_axi_sram_rdata           ), // [O][32]
        .o_s_axi_rresp          ( w_axi_sram_rresp           ), // [O][2]
        //-----------------------------------------//------------------------------------
        // SRAM physical pins                      // Direction, width, description
        //-----------------------------------------//------------------------------------
        .clk_o                  ( w_sram_clk_o               ), // [O][1]          Clock mirror (unused)
        .addr_o                 ( o_sram_address             ), // [O][ADDR_WIDTH] Address bus
        .data_io                ( t_sram_io                  ), // [IO][16]        Bidirectional data
        .output_enable_o        ( o_sram_oe                  ), // [O][1]          Output enable
        .write_en_o             ( o_sram_we                  ), // [O][1]          Write enable
        .chip_enable_o          ( o_sram_ce                  ), // [O][1]          Chip enable
        .addr_valid_o           ( w_sram_addr_valid          ), // [O][1]          Address valid (unused)
        .cntl_reg_enable_o      ( w_sram_cntl_reg_en         ), // [O][1]          Ctrl reg enable (unused)
        .lower_byte_en_o        ( w_sram_lbe                 ), // [O][1]          Lower byte enable (no pin)
        .upper_byte_en_o        ( w_sram_ube                 ), // [O][1]          Upper byte enable (no pin)
        .wait_i                 ( 1'b0                       )); // [I][1]          No wait states

    //-----------------------------------------------------------------------------------
    // UART1 — AXI4-MM UART (fabric stub — TODO Phase 3: connect to AXI-MM crossbar)
    //-----------------------------------------------------------------------------------
    axim_uart
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLK_FREQ               ( 100000000                  )) // 100 MHz SoC clock
    u_axim_uart_1
    (   //-----------------------------------------//------------------------------------
        // AXI global                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_clk             ( w_ui_clk                   ), // [I][1]   SoC clock
        .s_axim_rst_n            ( w_cpu_rst_n                 ), // [I][1]   Active-low reset
        //-----------------------------------------//------------------------------------
        // AXI write address channel               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_awaddr          ( w_axim_uart1_awaddr        ), // [I][AXA] Write address stub
        .s_axim_awlen           ( w_axim_uart1_awlen         ), // [I][AXL] Burst length stub
        .s_axim_awsize          ( w_axim_uart1_awsize        ), // [I][AXS] Burst size stub
        .s_axim_awburst         ( w_axim_uart1_awburst       ), // [I][AXT] Burst type stub
        .s_axim_awvalid         ( w_axim_uart1_awvalid       ), // [I][1]   AW valid stub
        .s_axim_awready         ( w_axim_uart1_awready       ), // [O][1]   AW ready
        //-----------------------------------------//------------------------------------
        // AXI write data channel                  // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_wdata           ( w_axim_uart1_wdata         ), // [I][AXD] Write data stub
        .s_axim_wstrb           ( w_axim_uart1_wstrb         ), // [I][AXB] Write strobes stub
        .s_axim_wlast           ( w_axim_uart1_wlast         ), // [I][1]   Write last stub
        .s_axim_wvalid          ( w_axim_uart1_wvalid        ), // [I][1]   W valid stub
        .s_axim_wready          ( w_axim_uart1_wready        ), // [O][1]   W ready
        //-----------------------------------------//------------------------------------
        // AXI write response channel              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_bresp           ( w_axim_uart1_bresp         ), // [O][AXR] Write response
        .s_axim_bvalid          ( w_axim_uart1_bvalid        ), // [O][1]   B valid
        .s_axim_bready          ( w_axim_uart1_bready        ), // [I][1]   B ready stub
        //-----------------------------------------//------------------------------------
        // AXI read address channel                // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_araddr          ( w_axim_uart1_araddr        ), // [I][AXA] Read address stub
        .s_axim_arlen           ( w_axim_uart1_arlen         ), // [I][AXL] Burst length stub
        .s_axim_arsize          ( w_axim_uart1_arsize        ), // [I][AXS] Burst size stub
        .s_axim_arburst         ( w_axim_uart1_arburst       ), // [I][AXT] Burst type stub
        .s_axim_arvalid         ( w_axim_uart1_arvalid       ), // [I][1]   AR valid stub
        .s_axim_arready         ( w_axim_uart1_arready       ), // [O][1]   AR ready
        //-----------------------------------------//------------------------------------
        // AXI read data channel                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_rdata           ( w_axim_uart1_rdata         ), // [O][AXD] Read data
        .s_axim_rresp           ( w_axim_uart1_rresp         ), // [O][AXR] Read response
        .s_axim_rvalid          ( w_axim_uart1_rvalid        ), // [O][1]   R valid
        .s_axim_rlast           ( w_axim_uart1_rlast         ), // [O][1]   R last
        .s_axim_rready          ( w_axim_uart1_rready        ), // [I][1]   R ready stub
        //-----------------------------------------//------------------------------------
        // UART1 physical pins                     // Direction, width, description
        //-----------------------------------------//------------------------------------
        .TxD                    ( o_uart1_txd                ), // [O][1]   UART1 transmit
        .RxD                    ( i_uart1_rxd                )); // [I][1]   UART1 receive

endmodule : asic_top
`default_nettype wire
