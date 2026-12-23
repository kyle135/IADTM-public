//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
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
//      sky130_sram_*    — OpenRAM macros from the PDK's sky130_sram_macros library, used by
//                         cache_sram_1r1w. Their area and timing come from the library's
//                         .lib files and their layout from its LEF and GDS.
//
//  Date:        2026-05-01
//---------------------------------------------------------------------------------------
`default_nettype none

//=======================================================================================
// ddr2_controller — MIG 7-series native-app style DDR2 controller
// Runs on the SoC clock and returns its app interface on that clock, as LiteDRAM's user
// port does; it supplies no clock or reset to the SoC (BUG-096). o_app_rdy stays low until
// init_calib_complete, so an early access waits.
// MIG app: cmd/addr/en/rdy  +  wdf_data/mask/wren/end/rdy  +  rd_data/valid/end
//=======================================================================================
(* blackbox *)
module ddr2_controller (
    //------------------------------------------//---------------------------------------
    // System clock / reset                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_sys_clk,              // SoC clock; the app interface is synchronous to it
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
    // Status output                            // Descriptions
    //------------------------------------------//---------------------------------------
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
// sky130_sram_1kbyte_1rw1r_32x256_8 — 256 x 32 SRAM, one read/write and one read port
// Inputs are taken on the rising clock edge; a read's data follows the falling edge.
//=======================================================================================
(* blackbox *)
module sky130_sram_1kbyte_1rw1r_32x256_8 (
    //------------------------------------------//---------------------------------------
    // Port 0: read/write                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         clk0,                   // Clock
    input  wire         csb0,                   // Chip select (active-low)
    input  wire         web0,                   // Write enable (active-low)
    input  wire [ 3:0]  wmask0,                 // Byte write mask
    input  wire [ 7:0]  addr0,                  // Word address
    input  wire [31:0]  din0,                   // Write data
    output wire [31:0]  dout0,                  // Read data
    //------------------------------------------//---------------------------------------
    // Port 1: read                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         clk1,                   // Clock
    input  wire         csb1,                   // Chip select (active-low)
    input  wire [ 7:0]  addr1,                  // Word address
    output wire [31:0]  dout1                   // Read data
);
endmodule : sky130_sram_1kbyte_1rw1r_32x256_8

//=======================================================================================
// sky130_sram_2kbyte_1rw1r_32x512_8 — 512 x 32 SRAM, one read/write and one read port
// Inputs are taken on the rising clock edge; a read's data follows the falling edge.
//=======================================================================================
(* blackbox *)
module sky130_sram_2kbyte_1rw1r_32x512_8 (
    //------------------------------------------//---------------------------------------
    // Port 0: read/write                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         clk0,                   // Clock
    input  wire         csb0,                   // Chip select (active-low)
    input  wire         web0,                   // Write enable (active-low)
    input  wire [ 3:0]  wmask0,                 // Byte write mask
    input  wire [ 8:0]  addr0,                  // Word address
    input  wire [31:0]  din0,                   // Write data
    output wire [31:0]  dout0,                  // Read data
    //------------------------------------------//---------------------------------------
    // Port 1: read                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         clk1,                   // Clock
    input  wire         csb1,                   // Chip select (active-low)
    input  wire [ 8:0]  addr1,                  // Word address
    output wire [31:0]  dout1                   // Read data
);
endmodule : sky130_sram_2kbyte_1rw1r_32x512_8

`default_nettype wire
