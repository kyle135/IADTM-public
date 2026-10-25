//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        blackbox_stubs.sv
//  Description:
//      Yosys black-box stub declarations for IP blocks that cannot be synthesized to
//      sky130A cells.  Yosys uses these to elaborate asic_top without errors.
//
//      ddr2_controller  — MIG-style DDR2 memory controller.
//                         Phase 3: replaced by liteDRAM DDR2 synthesizable RTL.
//
//      pcie_endpoint    — PCIe Gen1/2 x4 endpoint.
//                         Permanently black-boxed (sky130 has no SerDes).
//
//  Date:        2026-05-01
//---------------------------------------------------------------------------------------
`default_nettype none

//=======================================================================================
// ddr2_controller — MIG 7-series native-app style DDR2 controller
// Outputs: ui_clk (SoC clock domain), ui_clk_sync_rst, init_calib_complete
// MIG app: cmd/addr/en/rdy  +  wdf_data/mask/wren/end/rdy  +  rd_data/valid/end
//=======================================================================================
(* blackbox *)
module ddr2_controller (
    //------------------------------------------//---------------------------------------
    // System clock / reset                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_sys_clk,              // Board oscillator input
    input  wire         i_sys_rst_n,            // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // DDR2 physical interface (x32)            // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [12:0]  o_ddr2_addr,            // DDR2 row/column address
    output wire [ 2:0]  o_ddr2_ba,              // DDR2 bank address
    output wire         o_ddr2_ras_n,           // RAS#
    output wire         o_ddr2_cas_n,           // CAS#
    output wire         o_ddr2_we_n,            // WE#
    output wire [ 1:0]  o_ddr2_ck_p,            // Differential clock +
    output wire [ 1:0]  o_ddr2_ck_n,            // Differential clock −
    output wire [ 1:0]  o_ddr2_cke,             // Clock enable
    output wire [ 1:0]  o_ddr2_cs_n,            // Chip select
    output wire [ 3:0]  o_ddr2_dm,              // Data mask
    inout  wire [31:0]  t_ddr2_dq,              // Data bus (bidirectional)
    inout  wire [ 3:0]  t_ddr2_dqs_p,           // Data strobe +
    inout  wire [ 3:0]  t_ddr2_dqs_n,           // Data strobe −
    output wire [ 1:0]  o_ddr2_odt,             // On-die termination
    //------------------------------------------//---------------------------------------
    // UI clock and status outputs              // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         o_ui_clk,               // UI clock — drives all SoC logic
    output wire         o_ui_clk_sync_rst,       // Synchronous reset in ui_clk domain
    output wire         o_init_calib_complete,   // DDR2 calibration complete
    //------------------------------------------//---------------------------------------
    // MIG native app interface (slave)         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [ 2:0]  i_app_cmd,              // 3'b000=Write, 3'b001=Read
    input  wire [26:0]  i_app_addr,             // Word address (byte_addr >> 5)
    input  wire         i_app_en,               // Command enable strobe
    output wire         o_app_rdy,              // Ready to accept command
    input  wire [255:0] i_app_wdf_data,         // Write data (256-bit burst)
    input  wire [ 31:0] i_app_wdf_mask,         // Write byte mask (1 = ignore)
    input  wire         i_app_wdf_wren,          // Write data enable
    input  wire         i_app_wdf_end,           // Last beat of write burst
    output wire         o_app_wdf_rdy,           // Write FIFO ready
    output wire [255:0] o_app_rd_data,           // Read data (256-bit burst)
    output wire         o_app_rd_data_valid,     // Read data valid
    output wire         o_app_rd_data_end        // Last beat of read burst
);
endmodule : ddr2_controller

//=======================================================================================
// pcie_endpoint — PCIe Gen1/2 x4 TLP endpoint
// Exposes AXI-Stream TLP interface for DMA (ddr_arb).
// Permanently black-boxed — sky130 has no SerDes IP.
//=======================================================================================
(* blackbox *)
module pcie_endpoint (
    //------------------------------------------//---------------------------------------
    // Clocks / resets                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_sys_clk,              // System clock
    input  wire         i_pcie_refclk,          // PCIe 100 MHz reference clock
    input  wire         i_pcie_perst_n,         // PCIe fundamental reset (active-low)
    //------------------------------------------//---------------------------------------
    // PCIe serial lanes (x4)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [ 3:0]  i_pcie_rxp,             // Receive differential +
    input  wire [ 3:0]  i_pcie_rxn,             // Receive differential −
    output wire [ 3:0]  o_pcie_txp,             // Transmit differential +
    output wire [ 3:0]  o_pcie_txn,             // Transmit differential −
    //------------------------------------------//---------------------------------------
    // User logic interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         o_user_clk,             // PCIe user clock
    output wire         o_user_reset,           // PCIe user reset (active-high)
    output wire         o_user_lnk_up,          // PCIe link established
    //------------------------------------------//---------------------------------------
    // TLP RX: endpoint → DMA (m_axis_rx)       // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [63:0]  o_m_axis_rx_tdata,      // TLP inbound data
    output wire [ 7:0]  o_m_axis_rx_tkeep,      // TLP byte enables
    output wire         o_m_axis_rx_tvalid,     // TLP valid
    input  wire         i_m_axis_rx_tready,     // DMA ready to accept TLP
    output wire         o_m_axis_rx_tlast,      // End-of-TLP
    //------------------------------------------//---------------------------------------
    // TLP TX: DMA → endpoint (s_axis_tx)       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [63:0]  i_s_axis_tx_tdata,      // Completion TLP data
    input  wire [ 7:0]  i_s_axis_tx_tkeep,      // Completion byte enables
    input  wire         i_s_axis_tx_tvalid,     // Completion valid
    output wire         o_s_axis_tx_tready,     // Endpoint ready to accept completion
    input  wire         i_s_axis_tx_tlast       // End-of-completion TLP
);
endmodule : pcie_endpoint

//=======================================================================================
// ahb_direct_mapped_cache — Direct-mapped write-back cache with AHB-Lite ports
// Blackboxed: internal implementation uses packed structs unsupported by Yosys 0.63.
// Two instances in mips32_1x2: u_i_cache (instruction) and u_d_cache (data).
//=======================================================================================
(* blackbox *)
module ahb_direct_mapped_cache #(
    parameter int A = 32,                       // Address width in bits
    parameter int D = 32                        // Data width in bits
)(
    input  logic         i_clk,
    input  logic         i_rst_n,
    // AHB-Lite slave port (CPU → cache)
    input  logic         i_s_HSEL,
    input  logic [  1:0] i_s_HTRANS,
    input  logic         s_HWRITE,
    input  logic [  2:0] s_HSIZE,
    input  logic [A-1:0] s_HADDR,
    input  logic [D-1:0] s_HWDATA,
    output logic [D-1:0] s_HRDATA,
    output logic         s_HREADY,
    // AHB-Lite master port (cache → memory)
    output logic         m_HSEL,
    output logic [  1:0] m_HTRANS,
    output logic         m_HWRITE,
    output logic [  2:0] m_HSIZE,
    output logic [A-1:0] m_HADDR,
    output logic [D-1:0] m_HWDATA,
    input  logic [D-1:0] m_HRDATA,
    input  logic         m_HREADY
);
endmodule : ahb_direct_mapped_cache

`default_nettype wire
