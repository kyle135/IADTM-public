//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_to_axis_dma_interface
// Description:  UVM Interface for axim_to_axis_dma verification.
//               Wraps all DMA control, AXI Read channel, and AXI-Stream
//               signals. Provides drive/capture tasks and a memory backdoor
//               array for the AXI read slave model.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
interface axim_to_axis_dma_interface
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer AXA = 32,         // Address bus width in bits
    parameter integer AXD = 64,         // Data bus width in bits
    parameter integer AXL = 8,          // Burst length field width in bits
    parameter integer AXS = 3,          // Burst size field width in bits
    parameter integer AXT = 2,          // Burst type field width in bits
    parameter integer AXR = 2,          // Response field width in bits
    parameter integer MEM_DEPTH = 8192  // Backdoor memory depth in words
)  (//----------------------------------//-----------------------------------------
    input  wire       axim_clk,         // AXI Memory-Mapped Clock
    input  wire       axis_clk          // AXI-Stream Clock
);

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    localparam integer ADDR_LSB = $clog2(AXD / 8);  // Byte-address LSBs (3 for 64-bit)

    //-------------------------------------------------------------------------
    // Resets
    //-------------------------------------------------------------------------
    logic         axim_rstn;            // AXI-MM Active-Low Reset
    logic         axis_rstn;            // AXI-Stream Active-Low Reset

    //-------------------------------------------------------------------------
    // DMA Control Signals (driven by UVM Driver)
    //-------------------------------------------------------------------------
    logic [AXA-1:0] read_addr;          // DMA Read Start Address
    logic [AXL-1:0] read_length;        // DMA Read Burst Length (0-based)
    logic           read_start;         // DMA Read Start Pulse
    logic           read_busy;          // DMA Read Busy (output from DUT)
    logic           read_done;          // DMA Read Done (output from DUT)

    //-------------------------------------------------------------------------
    // AXI Read Address Channel (DUT master → slave)
    //-------------------------------------------------------------------------
    logic [AXA-1:0] araddr;             // Read Address
    logic [AXL-1:0] arlen;              // Read Burst Length
    logic [AXS-1:0] arsize;             // Read Burst Size
    logic [AXT-1:0] arburst;            // Read Burst Type
    logic           arvalid;            // Read Address Valid
    logic           arready;            // Read Address Ready

    //-------------------------------------------------------------------------
    // AXI Read Data Channel (slave → DUT master)
    //-------------------------------------------------------------------------
    logic [AXD-1:0] rdata;              // Read Data
    logic [AXR-1:0] rresp;              // Read Response
    logic           rlast;              // Read Last Beat
    logic           rvalid;             // Read Data Valid
    logic           rready;             // Read Data Ready

    //-------------------------------------------------------------------------
    // AXI-Stream Output (DUT → downstream)
    //-------------------------------------------------------------------------
    logic [AXD-1:0] tdata;              // Stream Data
    logic           tvalid;             // Stream Data Valid
    logic           tready;             // Stream Data Ready

    //-------------------------------------------------------------------------
    // Memory Backdoor (pre-loaded by Driver, read by AXI slave model)
    //-------------------------------------------------------------------------
    logic [AXD-1:0] backdoor_mem [0:MEM_DEPTH-1];

    //-------------------------------------------------------------------------
    // Drive DMA Control — SETUP (set addr + length before start)
    //-------------------------------------------------------------------------
    task drive_dma_setup;
    input logic [AXA-1:0] i_addr;
    input logic [AXL-1:0] i_length;
    begin
        read_addr   = i_addr;
        read_length = i_length;
        read_start  = 1'b0;
    end
    endtask : drive_dma_setup

    //-------------------------------------------------------------------------
    // Drive DMA Control — START (pulse read_start high)
    //-------------------------------------------------------------------------
    task drive_dma_start;
    begin
        read_start = 1'b1;
    end
    endtask : drive_dma_start

    //-------------------------------------------------------------------------
    // Drive DMA Control — IDLE (deassert start)
    //-------------------------------------------------------------------------
    task drive_dma_idle;
    begin
        read_addr   = {AXA{1'b0}};
        read_length = {AXL{1'b0}};
        read_start  = 1'b0;
    end
    endtask : drive_dma_idle

    //-------------------------------------------------------------------------
    // Preload Memory Backdoor (word-addressed)
    //-------------------------------------------------------------------------
    task preload_memory;
    input logic [AXA-1:0] base_addr;
    input logic [AXD-1:0] data[];
    integer i;
    begin
        for (i = 0; i < data.size(); i++) begin
            backdoor_mem[(base_addr >> ADDR_LSB) + i] = data[i];
        end
    end
    endtask : preload_memory

    //-------------------------------------------------------------------------
    // Read Memory Backdoor (word-addressed)
    //-------------------------------------------------------------------------
    function logic [AXD-1:0] read_memory;
    input logic [AXA-1:0] byte_addr;
    begin
        read_memory = backdoor_mem[byte_addr >> ADDR_LSB];
    end
    endfunction : read_memory

endinterface : axim_to_axis_dma_interface
