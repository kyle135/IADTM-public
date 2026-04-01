//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  HVL Package for axim_to_axis_dma UVM Testbench.
//               No DPI-C needed — predictor uses backdoor memory access.
//-----------------------------------------------------------------------------
package axim_to_axis_dma_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    typedef byte unsigned       uint8_t;
    typedef byte signed         int8_t;
    typedef shortint unsigned   uint16_t;
    typedef shortint signed     int16_t;
    typedef int unsigned        uint32_t;
    typedef int signed          int32_t;
    typedef longint unsigned    uint64_t;
    typedef longint signed      int64_t;

    //-------------------------------------------------------------------------
    // Testbench Parameters (match DUT defaults)
    //-------------------------------------------------------------------------
    parameter string  DUT       = "axim_to_axis_dma";
    parameter integer AXI       = 1;
    parameter integer AXA       = 32;       // Address bus width
    parameter integer AXL       = 8;        // Burst length field width
    parameter integer AXS       = 3;        // Burst size field width
    parameter integer AXT       = 2;        // Burst type field width
    parameter integer AXP       = 3;        // Protection flags width
    parameter integer AXC       = 3;        // Cache flags width
    parameter integer AXD       = 64;       // Data bus width
    parameter integer AXB       = AXD / 8;  // Byte strobe width
    parameter integer AXR       = 2;        // Response width
    parameter integer AXSAMPLE  = 8192;     // FIFO depth
    parameter integer MEM_DEPTH = 8192;     // Backdoor memory depth
    parameter integer ADDR_LSB  = $clog2(AXD / 8);  // Byte address LSBs (3 for 64-bit)

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    //-------------------------------------------------------------------------
    // Include UVM components in dependency order
    //-------------------------------------------------------------------------
    `include "hvl/sequence_items/src/axim_to_axis_dma_sequence_item.svh"
    `include "hvl/config/src/axim_to_axis_dma_config.svh"
    `include "hvl/sequence/src/axim_to_axis_dma_sequence.svh"
    `include "hvl/sequencer/src/axim_to_axis_dma_sequencer.svh"
    `include "hvl/monitor/src/axim_to_axis_dma_monitor.svh"
    `include "hvl/driver/src/axim_to_axis_dma_driver.svh"
    `include "hvl/predictor/src/axim_to_axis_dma_predictor.svh"
    `include "hvl/agent/src/axim_to_axis_dma_agent.svh"
    `include "hvl/score_board/src/axim_to_axis_dma_score_board.svh"
    `include "hvl/environment/src/axim_to_axis_dma_environment.svh"
    `include "hvl/test/src/axim_to_axis_dma_test.svh"

endpackage : axim_to_axis_dma_hvl_pkg
