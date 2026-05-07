`timescale 1ns / 1ps
//============================================================================
// Module:  boot_rom_ahb
// Description: Read-only AHB-Lite slave serving the 64 KB MIPS32 Boot ROM.
//
// The ROM is loaded at simulation time (and FPGA BRAM init) from HEX_FILE
// using $readmemh.  Unspecified words default to 32'h0000_0000 (NOP).
//
// AHB protocol:
//   Address phase (cycle N) : HSEL & HTRANS[1] — word address registered.
//   Data phase    (cycle N+1): HRDATA valid (combinational from registered addr).
//   HREADY = 1 always (single-cycle response; no wait states).
//   HWRITE is ignored — writes are silently discarded.
//
// MIPS32 reset vector 0xBFC0_0000 (kseg1) → physical 0x1FC0_0000.
// The upstream AHB decoder must map BOOT_BASE = 32'h1FC0_0000 to this slave.
//============================================================================

`default_nettype none

module boot_rom_ahb
#(  //-------------------------------//------------------------------------------------
    // Parameters                    // Descriptions
    //-------------------------------//------------------------------------------------
    parameter int    A           = 32,          // AHB address width
    parameter int    D           = 32,          // AHB data width
    parameter int    DEPTH_WORDS = 16384,        // 64 KB = 16 K × 32-bit words
    parameter string HEX_FILE    = "boot_rom.hex" // Path to $readmemh firmware image
)(  //-------------------------------//------------------------------------------------
    // Global Signals                // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire         clk,         // System clock
    input  wire         rstn,        // Active-low asynchronous reset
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

    integer i;
    initial begin
        // Initialise all entries to 0 (sll $0,$0,0 = NOP) before loading.
        for (i = 0; i < DEPTH_WORDS; i = i + 1)
            rom[i] = {D{1'b0}};
        $readmemh(HEX_FILE, rom);
    end

    //=========================================================================
    // AHB Address-Phase Pipeline
    //=========================================================================
    // Register the word address at the end of the address phase so that
    // HRDATA is available (combinationally) in the subsequent data phase.
    //-------------------------------------------------------------------------
    reg [AWIDTH-1:0] addr_r;

    always @(posedge clk or negedge rstn) begin
        if (!rstn)
            addr_r <= '0;
        else if (HSEL && HTRANS[1])
            addr_r <= HADDR[AWIDTH+1:2];   // word index = byte_addr >> 2
    end

    //=========================================================================
    // Read Data Mux (combinational from registered address)
    //=========================================================================
    assign HRDATA = rom[addr_r];

    //=========================================================================
    // HREADY — always asserted (single-cycle response, no wait states)
    //=========================================================================
    assign HREADY = 1'b1;

endmodule

`default_nettype wire
