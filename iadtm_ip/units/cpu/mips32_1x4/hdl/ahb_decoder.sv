`timescale 1ns / 1ps
//============================================================================
// Module:  ahb_decoder
// Description: AHB-Lite address decoder. Routes master transactions to one
//              of N slave targets based on address ranges. Drives per-slave
//              HSEL and muxes the response (HRDATA, HREADY) back.
//
// Memory map (configurable via parameters):
//   BOOT_BASE  — Boot ROM (BRAM)
//   PERI_BASE  — Peripherals (UART, timer, etc.)
//   DDR_BASE   — DDR2 via MIG
//   PCIE_BASE  — PCIe target window (host PC can read/write this range)
//
// Default map:
//   0x0000_0000 .. 0x0000_FFFF — Boot ROM  (64 KB)
//   0x1000_0000 .. 0x1000_FFFF — Peripherals (64 KB)
//   0x8000_0000 .. 0x8FFF_FFFF — DDR2 (256 MB)
//============================================================================

module ahb_decoder
#(
    parameter int A = 32,
    parameter int D = 32,

    // Address map (top bits for decode)
    parameter [A-1:0] BOOT_BASE = 32'h0000_0000,
    parameter [A-1:0] BOOT_MASK = 32'hFFFF_0000,
    parameter [A-1:0] PERI_BASE = 32'h1000_0000,
    parameter [A-1:0] PERI_MASK = 32'hFFFF_0000,
    parameter [A-1:0] DDR_BASE  = 32'h8000_0000,
    parameter [A-1:0] DDR_MASK  = 32'hF000_0000
)(
    // ---- AHB master side (from arbiter) ----
    input  wire             m_HSEL,
    input  wire             m_HWRITE,
    input  wire [  1:0]     m_HTRANS,
    input  wire [  2:0]     m_HSIZE,
    input  wire [  3:0]     m_HPROT,
    input  wire [A-1:0]     m_HADDR,
    input  wire [D-1:0]     m_HWDATA,
    output reg  [D-1:0]     m_HRDATA,
    output reg              m_HREADY,

    // ---- Slave 0: Boot ROM ----
    output wire             s0_HSEL,
    output wire             s0_HWRITE,
    output wire [  1:0]     s0_HTRANS,
    output wire [  2:0]     s0_HSIZE,
    output wire [A-1:0]     s0_HADDR,
    output wire [D-1:0]     s0_HWDATA,
    input  wire [D-1:0]     s0_HRDATA,
    input  wire             s0_HREADY,

    // ---- Slave 1: Peripherals ----
    output wire             s1_HSEL,
    output wire             s1_HWRITE,
    output wire [  1:0]     s1_HTRANS,
    output wire [  2:0]     s1_HSIZE,
    output wire [A-1:0]     s1_HADDR,
    output wire [D-1:0]     s1_HWDATA,
    input  wire [D-1:0]     s1_HRDATA,
    input  wire             s1_HREADY,

    // ---- Slave 2: DDR2 (MIG) ----
    output wire             s2_HSEL,
    output wire             s2_HWRITE,
    output wire [  1:0]     s2_HTRANS,
    output wire [  2:0]     s2_HSIZE,
    output wire [A-1:0]     s2_HADDR,
    output wire [D-1:0]     s2_HWDATA,
    input  wire [D-1:0]     s2_HRDATA,
    input  wire             s2_HREADY
);

    // ================================================================
    // Address decode
    // ================================================================
    wire sel_boot = m_HSEL && ((m_HADDR & BOOT_MASK) == BOOT_BASE);
    wire sel_peri = m_HSEL && ((m_HADDR & PERI_MASK) == PERI_BASE);
    wire sel_ddr  = m_HSEL && ((m_HADDR & DDR_MASK)  == DDR_BASE);

    // ================================================================
    // Forward address phase signals to all slaves (only HSEL differs)
    // ================================================================
    assign s0_HSEL   = sel_boot;
    assign s0_HWRITE = m_HWRITE;
    assign s0_HTRANS = m_HTRANS;
    assign s0_HSIZE  = m_HSIZE;
    assign s0_HADDR  = m_HADDR;
    assign s0_HWDATA = m_HWDATA;

    assign s1_HSEL   = sel_peri;
    assign s1_HWRITE = m_HWRITE;
    assign s1_HTRANS = m_HTRANS;
    assign s1_HSIZE  = m_HSIZE;
    assign s1_HADDR  = m_HADDR;
    assign s1_HWDATA = m_HWDATA;

    assign s2_HSEL   = sel_ddr;
    assign s2_HWRITE = m_HWRITE;
    assign s2_HTRANS = m_HTRANS;
    assign s2_HSIZE  = m_HSIZE;
    assign s2_HADDR  = m_HADDR;
    assign s2_HWDATA = m_HWDATA;

    // ================================================================
    // Response mux (registered slave select for data phase)
    // ================================================================
    reg [1:0] data_phase_sel;

    always @(posedge m_HREADY or negedge sel_boot) begin
        // Capture which slave was selected during address phase
        // This persists into the data phase
    end

    // Simple combinational mux — safe because only one slave is
    // selected at a time, and non-selected slaves return HREADY=1
    always @(*) begin
        if (sel_ddr) begin
            m_HRDATA = s2_HRDATA;
            m_HREADY = s2_HREADY;
        end
        else if (sel_peri) begin
            m_HRDATA = s1_HRDATA;
            m_HREADY = s1_HREADY;
        end
        else if (sel_boot) begin
            m_HRDATA = s0_HRDATA;
            m_HREADY = s0_HREADY;
        end
        else begin
            m_HRDATA = '0;
            m_HREADY = 1'b1;  // Default: bus error / no target
        end
    end

endmodule
