// Author: Kyle D. Gilsdorf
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
//   0x1FC0_0000 .. 0x1FC0_FFFF — Boot ROM  (64 KB, MIPS32 kseg1 reset vector physical address)
//   0x1000_0000 .. 0x1000_FFFF — Peripherals (64 KB)
//   0x0000_0000 .. 0x0FFF_FFFF — DDR2 (256 MB): kseg0 0x8000_0000 and kseg1 0xA000_0000 (BUG-094)
//============================================================================

module ahb_decoder
#(
    parameter int A = 32,
    parameter int D = 32,

    // Address map (top bits for decode)
    parameter [A-1:0] BOOT_BASE = 32'h1FC0_0000,  // MIPS32 kseg1 reset vector physical address
    parameter [A-1:0] BOOT_MASK = 32'hFFFF_0000,  // 64 KB window
    parameter [A-1:0] PERI_BASE = 32'h1000_0000,
    parameter [A-1:0] PERI_MASK = 32'hFFFF_0000,
    parameter [A-1:0] DDR_BASE  = 32'h0000_0000,
    parameter [A-1:0] DDR_MASK  = 32'hF000_0000
)(
    input  wire             clk,
    input  wire             rst_n,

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
    // A slave sees an address phase only in the cycle it ends (m_HREADY high). While another
    // slave stretches the data phase before it, the address phase is still pending, and a slave
    // without an HREADY input would take it early, and again every cycle.
    wire w_sel    = m_HSEL && m_HREADY;
    wire sel_boot = w_sel && ((m_HADDR & BOOT_MASK) == BOOT_BASE);
    wire sel_peri = w_sel && ((m_HADDR & PERI_MASK) == PERI_BASE);
    wire sel_ddr  = w_sel && ((m_HADDR & DDR_MASK)  == DDR_BASE);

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
    // Data-phase tracking
    // In AHB-Lite the data phase lags the address phase by one cycle.
    // sel_* are address-phase signals; by the time a multi-cycle slave
    // (e.g. DDR) asserts HREADY, sel_* may already reflect the NEXT
    // address phase.  dp_sel latches the address-phase decode at the
    // end of each data phase (when m_HREADY is asserted) so the
    // response mux always steers HRDATA/HREADY from the correct slave.
    // ================================================================
    reg [2:0] dp_sel;   // {sel_ddr, sel_peri, sel_boot} captured at data-phase boundary

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            dp_sel <= 3'b000;
        else if (m_HREADY)
            dp_sel <= {sel_ddr, sel_peri, sel_boot};
    end

    // ================================================================
    // Response mux — driven from data-phase select register
    // ================================================================
    always @(*) begin
        if (dp_sel[2]) begin          // DDR (highest priority)
            m_HRDATA = s2_HRDATA;
            m_HREADY = s2_HREADY;
        end
        else if (dp_sel[1]) begin     // Peripherals
            m_HRDATA = s1_HRDATA;
            m_HREADY = s1_HREADY;
        end
        else if (dp_sel[0]) begin     // Boot ROM
            m_HRDATA = s0_HRDATA;
            m_HREADY = s0_HREADY;
        end
        else begin
            m_HRDATA = '0;
            m_HREADY = 1'b1;          // Idle / no target
        end
    end

endmodule
