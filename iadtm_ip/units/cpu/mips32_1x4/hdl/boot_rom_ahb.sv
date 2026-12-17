// Author: Kyle D. Gilsdorf
`timescale 1ns / 1ps
//============================================================================
// Module:  mips32_1x4_boot_rom_ahb (renamed from boot_rom_ahb: mips32_1x2 has its own,
//          two-port boot_rom_ahb)
// Description: Read-only AHB-Lite slave serving the MIPS32 Boot ROM
//              (DEPTH_WORDS x 32 bits; 64 KB by default).
//
// The ROM is loaded at simulation time (and FPGA BRAM init) from HEX_FILE
// using $readmemh.  Unspecified words default to 32'h0000_0000 (NOP).
//
// AHB protocol:
//   Address phase (cycle N) : HSEL & HTRANS[1] — word read at the clock edge.
//   Data phase    (cycle N+1): HRDATA valid (registered read data).
//   HREADY = 1 always (single-cycle response; no wait states).
//   HWRITE is ignored — writes are silently discarded.
//
// The read is synchronous and its register has no reset, so the array maps
// to block RAM (M9K on Cyclone IV). Quartus 18.0 builds the ROM in logic
// if the read register is reset or if the array is read combinationally
// from a registered address. HRDATA is undefined until the first read.
//
// MIPS32 reset vector 0xBFC0_0000 (kseg1) → physical 0x1FC0_0000.
// The upstream AHB decoder must map BOOT_BASE = 32'h1FC0_0000 to this slave.
//============================================================================

`default_nettype wire

module mips32_1x4_boot_rom_ahb
#(  //-------------------------------//------------------------------------------------
    // Parameters                    // Descriptions
    //-------------------------------//------------------------------------------------
    parameter int    A           = 32,          // AHB address width
    parameter int    D           = 32,          // AHB data width
    parameter int    DEPTH_WORDS = 16384,        // 64 KB = 16 K × 32-bit words
    parameter HEX_FILE    = "boot_rom.hex" // Path to $readmemh firmware image
)(  //-------------------------------//------------------------------------------------
    // Global Signals                // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire         clk,         // System clock
    input  wire         rst_n,        // Active-low asynchronous reset (unused; see the read register)
    //-------------------------------//------------------------------------------------
    // AHB-Lite Slave Port           // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire         HSEL,        // Slave select, active high
    input  wire         HWRITE,      // Write enable (ignored — ROM is read-only)
    input  wire [  1:0] HTRANS,      // Transfer type (IDLE/BUSY/NONSEQ/SEQ)
    input  wire [  2:0] HSIZE,       // Transfer size
    input  wire [A-1:0] HADDR,       // Transfer address
    input  wire [D-1:0] HWDATA,      // Write data (ignored)
    output wire [D-1:0] HRDATA,      // Read data to master
    output wire         HREADY       // Transfer complete (always 1)
);

    localparam AWIDTH = $clog2(DEPTH_WORDS);  // 14 bits for 16 K words

    //=========================================================================
    // ROM Array — initialised from HEX_FILE; remaining words = 0 (NOP)
    //=========================================================================
    reg [D-1:0] rom [0:DEPTH_WORDS-1];

    initial begin
        $readmemh(HEX_FILE, rom);
    end

    //=========================================================================
    // AHB Address-Phase Read
    //=========================================================================
    // Read the addressed word at the end of the address phase so that HRDATA
    // holds it through the subsequent data phase. The register keeps its
    // value between transfers and is not reset (see the header).
    //-------------------------------------------------------------------------
    reg [D-1:0] rdata_r;

    always @(posedge clk) begin
        if (HSEL && HTRANS[1])
            rdata_r <= rom[HADDR[AWIDTH+1:2]];   // word index = byte_addr >> 2
    end

    assign HRDATA = rdata_r;

    //=========================================================================
    // HREADY — always asserted (single-cycle response, no wait states)
    //=========================================================================
    assign HREADY = 1'b1;

endmodule

`default_nettype wire
