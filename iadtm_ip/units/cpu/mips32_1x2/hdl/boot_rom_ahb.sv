// Author: Kyle D. Gilsdorf
`timescale 1ns / 1ps
//============================================================================
// Module:  boot_rom_ahb
// Description: Read-only AHB-Lite slave serving the 64 KB MIPS32 Boot ROM.
//
// The ROM is loaded at simulation time (and FPGA BRAM init) from HEX_FILE
// using $readmemh.  Unspecified words default to 32'h0000_0000 (NOP).
// With SYNTHESIS defined and no XILINX_ISE (the ASIC flow) the contents are the
// constants of boot_rom_image_pkg, generated from hdl/boot_rom.hex (BUG-095).
//
// AHB protocol:
//   Address phase (cycle N) : HSEL & HTRANS[1] — word address registered.
//   Data phase    (cycle N+1): HRDATA valid (combinational from registered addr).
//   HREADY = 1 always (single-cycle response; no wait states).
//   HWRITE is ignored — writes are silently discarded.
//
// MIPS32 reset vector 0xBFC0_0000 (kseg1) → physical 0x1FC0_0000.
// The upstream AHB decoder must map BOOT_BASE = 32'h1FC0_0000 to this slave.
//
// Port B (B_HSEL, B_HTRANS, B_HADDR, B_HRDATA) is a second read-only port on the
// same array, with the same timing and no wait states. mips32_1x2 serves instruction
// fetches from it (BUG-072). Tie B_HSEL low when it is not used.
//============================================================================

`default_nettype wire

import math_common_pkg::clog2;
module boot_rom_ahb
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
    input  wire         rst_n,        // Active-low asynchronous reset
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
    output wire         HREADY,      // Transfer complete (always 1)
    //-------------------------------//------------------------------------------------
    // Port B: second read port      // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire         B_HSEL,      // Port B select, active high
    input  wire [  1:0] B_HTRANS,    // Port B transfer type
    input  wire [A-1:0] B_HADDR,     // Port B transfer address
    output wire [D-1:0] B_HRDATA     // Port B read data (HREADY is always 1)
);

    localparam AWIDTH = clog2(DEPTH_WORDS);  // 14 bits for 16 K words

    //=========================================================================
    // ROM Array — initialised from HEX_FILE; remaining words = 0 (NOP)
    //=========================================================================

    // Simulation and XST load HEX_FILE; with SYNTHESIS alone (the ASIC flow) there
    // is no array, only boot_rom_image_pkg's constants (see the read mux). XST 14.7
    // (the ML505 build defines both SYNTHESIS and XILINX_ISE) infers an
    // initialized block RAM from this $readmemh.
`ifdef XILINX_ISE
    reg [D-1:0] rom [0:DEPTH_WORDS-1];
    initial begin
        $readmemh(HEX_FILE, rom);
    end
`elsif SYNTHESIS
    `define BOOT_ROM_CONSTANTS
    // The constants hold hdl/boot_rom.hex only: refuse any other image.
    if (HEX_FILE != "boot_rom.hex" && HEX_FILE != "hdl/boot_rom.hex") begin : gen_bad_image
        $error("boot_rom_ahb: the SYNTHESIS build holds hdl/boot_rom.hex, not HEX_FILE");
    end
`else
    reg [D-1:0] rom [0:DEPTH_WORDS-1];
    initial begin
        $readmemh(HEX_FILE, rom);
    end
`endif

    //=========================================================================
    // AHB Address-Phase Pipeline
    //=========================================================================
    // Register the word address at the end of the address phase so that
    // HRDATA is available (combinationally) in the subsequent data phase.
    //-------------------------------------------------------------------------
    reg [AWIDTH-1:0] addr_r;
    reg [AWIDTH-1:0] b_addr_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            addr_r <= '0;
        else if (HSEL && HTRANS[1])
            addr_r <= HADDR[AWIDTH+1:2];   // word index = byte_addr >> 2
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            b_addr_r <= '0;
        else if (B_HSEL && B_HTRANS[1])
            b_addr_r <= B_HADDR[AWIDTH+1:2];
    end

    //=========================================================================
    // Read Data Mux (combinational from registered address)
    //=========================================================================
`ifdef BOOT_ROM_CONSTANTS
    assign HRDATA   = boot_rom_image_pkg::boot_rom_word(32'(addr_r));
    assign B_HRDATA = boot_rom_image_pkg::boot_rom_word(32'(b_addr_r));
    `undef BOOT_ROM_CONSTANTS
`else
    assign HRDATA   = rom[addr_r];
    assign B_HRDATA = rom[b_addr_r];
`endif

    //=========================================================================
    // HREADY — always asserted (single-cycle response, no wait states)
    //=========================================================================
    assign HREADY = 1'b1;

endmodule

`default_nettype wire
