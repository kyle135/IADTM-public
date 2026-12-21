// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Module:  mips32_1x1
//  Description: Single-Core MIPS32 CPU (resource-optimized for EP4CGX150)
//
//  Architecture:
//    - 1× mips32_1 core with AHB instruction and data ports
//    - Minimal I-cache (passthrough AHB bridge)
//    - Direct AHB instruction and data masters to system bus
//    - Boot from 0x1FC0_0000 (shared boot ROM)
//
//  Memory Map:
//    0x0000_0000 .. 0x0FFF_FFFF   256 MB SDRAM (cacheable)
//    0x1000_0000 .. 0x1000_00FF   Peripherals (system APB)
//    0x1FC0_0000 .. 0x1FCF_FFFF   Boot ROM (64 KB)
//    0x1FFE_0000 .. 0x1FFE_000F   CPU Control Regs (unused in single-core)
//
//  Date: 2026-07-03
//---------------------------------------------------------------------------------------

`timescale 1 ps / 1 ps
`default_nettype none

module mips32_1x1 #(
    parameter ADDR_BITS = 32,
    parameter DATA_BITS = 32,
    // mips32_1 options (FEAT-051; the core README describes each). The defaults are the
    // core's: no shadow sets, no EIC, little-endian, no EJTAG, no MIPS16e, an FPU.
    parameter int SHADOW_SETS = 1,       // GPR shadow sets: 1, 2 or 4
    parameter bit EIC_ENABLE  = 1'b0,    // hw_irq is an external controller's RIPL (EIC mode)
    parameter bit BIG_ENDIAN  = 1'b0,    // big-endian data (BE-32)
    parameter bit EJTAG       = 1'b0,    // EJTAG debug mode, the processor side
    parameter bit MIPS16      = 1'b0,    // the MIPS16e ASE
    parameter bit SMALL_PAGES = 1'b0,    // 1 KB TLB pages (PageGrain)
    parameter int TLB_ENTRIES = 16,      // Dual TLB entries: 16 or 32
    parameter bit FPU_ENABLE  = 1'b1     // CP1, the FPU (0: CP1 encodings raise Coprocessor Unusable)
) (
    // Global signals
    input  wire                   clk,
    input  wire                   rst_n,

    // Instruction AHB master (to shared instruction bus)
    output wire                   i_HSEL,
    output wire [ADDR_BITS-1:0]   i_HADDR,
    output wire                   i_HWRITE,
    output wire [2:0]             i_HSIZE,
    output wire [1:0]             i_HTRANS,
    output wire [3:0]             i_HPROT,
    output wire [DATA_BITS-1:0]   i_HWDATA,
    input  wire [DATA_BITS-1:0]   i_HRDATA,
    input  wire                   i_HREADY,
    input  wire [1:0]             i_HRESP,

    // Data AHB master (to shared data bus)
    output wire                   d_HSEL,
    output wire [ADDR_BITS-1:0]   d_HADDR,
    output wire                   d_HWRITE,
    output wire [2:0]             d_HSIZE,
    output wire [1:0]             d_HTRANS,
    output wire [3:0]             d_HPROT,
    output wire [DATA_BITS-1:0]   d_HWDATA,
    input  wire [DATA_BITS-1:0]   d_HRDATA,
    input  wire                   d_HREADY,
    input  wire [1:0]             d_HRESP,

    // Interrupts and resets (FEAT-051). Tie to 0 if unused.
    input  wire [5:0]             hw_irq,      // Interrupt lines (the RIPL with EIC_ENABLE)
    input  wire                   nmi,         // NMI: a rising edge requests one
    input  wire                   soft_reset,  // Soft reset: a rising edge requests one
    input  wire                   dint,        // EJTAG debug interrupt (with EJTAG)
    input  wire [3:0]             eic_ss,      // EIC: the shadow set for the RIPL
    output wire [3:0]             eic_local,   // EIC: the core's own requests {PCI, TI, IP1, IP0}
    output wire                   eic_ack,     // EIC: the core took the interrupt presented
    //---------------------------------------------------------------------------------
    // EJTAG TAP (FEAT-086), with EJTAG; tie ej_trst_n low when no probe is fitted
    //---------------------------------------------------------------------------------
    input  wire                   ej_tck,      // TCK, independent of the core clock
    input  wire                   ej_tms,      // TMS
    input  wire                   ej_tdi,      // TDI
    input  wire                   ej_trst_n,   // TRST*: asynchronous TAP reset
    output wire                   ej_tdo,      // TDO (changes on the falling edge of TCK)
    output wire                   ej_tdo_oe,   // TDO is driven (Shift-IR, Shift-DR)
    output wire                   ej_prrst,    // ECR.PrRst (TCK domain): reset the core
    output wire                   ej_perrst    // ECR.PerRst (TCK domain): reset the peripherals
);

    // Instantiate single MIPS32 core
    mips32_1 #(
        .A          ( ADDR_BITS   ),
        .D          ( DATA_BITS   ),
        .CORE_ID    ( 0           ),
        .SHADOW_SETS( SHADOW_SETS ),
        .EIC_ENABLE ( EIC_ENABLE  ),
        .BIG_ENDIAN ( BIG_ENDIAN  ),
        .EJTAG      ( EJTAG       ),
        .MIPS16     ( MIPS16      ),
        .SMALL_PAGES( SMALL_PAGES ),
        .N          ( TLB_ENTRIES ),
        .FPU_ENABLE ( FPU_ENABLE  )
    ) u_cpu (
        .i_clk      ( clk         ),
        .i_rst_n     ( rst_n        ),
        .ll_invalidate ( 1'b0     ),
        
        // Instruction bus
        .i_HSEL     ( i_HSEL      ),
        .i_HADDR    ( i_HADDR     ),
        .i_HWRITE   ( i_HWRITE    ),
        .i_HSIZE    ( i_HSIZE     ),
        .i_HTRANS   ( i_HTRANS    ),
        .i_HPROT    ( i_HPROT     ),
        .i_HWDATA   ( i_HWDATA    ),
        .i_HRDATA   ( i_HRDATA    ),
        .i_HREADY   ( i_HREADY    ), .i_HRESP(1'b0),
        
        // Data bus
        .d_HSEL     ( d_HSEL      ),
        .d_HADDR    ( d_HADDR     ),
        .d_HWRITE   ( d_HWRITE    ),
        .d_HSIZE    ( d_HSIZE     ),
        .d_HTRANS   ( d_HTRANS    ),
        .d_HPROT    ( d_HPROT     ),
        .d_HWDATA   ( d_HWDATA    ),
        .d_HRDATA   ( d_HRDATA    ),
        .d_HREADY   ( d_HREADY    ), .d_HRESP(1'b0),
        .nmi        ( nmi         ),
        .dint       ( dint        ),
        .soft_reset ( soft_reset  ),
        .eic_ss     ( eic_ss      ),
        .eic_local  ( eic_local   ),
        .eic_ack    ( eic_ack     ),
        .perf_ext   ( 4'h0        ), // Performance-counter events 4-7: none (FEAT-026)
        .hw_irq     ( hw_irq      ), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .i_cop2_rdat ( 32'h0 ), .i_cop2_busy ( 1'b0 ), .i_cop2_cond ( 8'h0 ), // No CP2 in this top (COP2_ENABLE = 0)
        .o_store_pending     (    ),  // POSTED_STORES = 0
        .o_icache_invalidate (    ),  // No I-cache in this top
        .o_dcache_invalidate (    ),  // No D-cache in this top
        .o_iline_req         (    ),  // No I-cache line port in this top
        .o_iline_addr        (    ),
        .o_iline_cacheable   (    ),
        .i_iline_hit         ( 1'b0 ),
        .i_iline_data        ( '0   ),
        .ej_tck ( ej_tck ), .ej_tms ( ej_tms ), .ej_tdi ( ej_tdi ), .ej_trst_n ( ej_trst_n ),
        .ej_tdo ( ej_tdo ), .ej_tdo_oe ( ej_tdo_oe ), .ej_prrst ( ej_prrst ), .ej_perrst ( ej_perrst )
    );

endmodule : mips32_1x1
`default_nettype wire
