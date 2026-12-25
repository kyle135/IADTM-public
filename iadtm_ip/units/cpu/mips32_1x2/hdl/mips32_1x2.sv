// Author: Kyle D. Gilsdorf
`timescale 1ns / 1ps
//============================================================================
// Module:  mips32_1x2
// Description: N-core MIPS32 CPU Complex (parameterized by NUM_CORES; default=2).
//
// Architecture:
//   - NUM_CORES × mips32_1 cores, each with an AHB instruction port and data port
//   - Instruction-bus AHB arbiter  (NUM_CORES cores → i_* master port)
//   - Data-bus AHB arbiter         (NUM_CORES cores → AHB decoder)
//   - AHB address decoder:
//       Slave 0 (boot_*) — 64 KB Boot ROM, boot_rom_ahb (0x1FC0_0000..0x1FC0_FFFF)
//       Slave 1 (p_*)    — Peripheral window, exposed externally
//       Slave 2 (d_*)    — DDR window, exposed externally
//
// Clock domain:
//   cpu_clk — dedicated CPU clock, independent of DDR / PCIe clocks.
//
// External AHB master ports:
//   i_*   Instruction bus   (→ upstream system arbiter → DDR); fetches in the boot ROM
//         window are served inside the complex from the boot ROM's port B (BUG-072)
//   d_*   Data DDR window   (→ upstream system arbiter → DDR)
//   p_*   Peripheral window (→ upstream peripheral interconnect)
//
// Default memory map (data bus decoder):
//   0x1FC0_0000 .. 0x1FC0_FFFF   Boot ROM     64 KB  (internal, MIPS32 reset vector phys addr;
//                                                    instruction fetches see the same window)
//   0x1000_0000 .. 0x1000_FFFF   Peripherals  64 KB  (p_* port)
//   0x0000_0000 .. 0x0FFF_FFFF   DDR2        256 MB  (d_* port; kseg0 0x8000_0000, kseg1 0xA000_0000)
//
// IRQ_CTRL = 1 adds mips32_1x4_irq_ctrl on the shared data bus, after the data arbiter, in
// either mode: its 256-byte window at 0x1FFE_0000 is served inside the complex (it never
// reaches d_*, p_* or the decoder) and holds each core's IRQ_MASK, IRQ_STATUS, IPI_PENDING
// and IPI_SET, START_PC, and CORE_RUN at 0x1FFE_00C0 (bit n = 0 holds core n in reset,
// ANDed with core_enable; bit 0 always 1). Each core then gets hw_irq through its own
// IRQ_MASK, with its pending IPIs ORed onto line IPI_LINE (mips32_1x4_irq_ctrl.sv).
//============================================================================

import mips32_1_hdl_pkg::*;

module mips32_1x2
#(  //-------------------------------//------------------------------------------------
    // Parameters                    // Descriptions
    //-------------------------------//------------------------------------------------
    parameter int NUM_CORES = 2,     // Number of CPU cores (typically 2 or 4)
    parameter int A = 32,            // AHB address width
    parameter int D = 32,            // AHB data width
    parameter int O = 5,             // GPR / coprocessor register address width
    parameter BOOT_ROM_HEX_FILE = "hdl/boot_rom.hex",
    // Per-core FPU (cpu/fpu_integration): bit n = 1 gives core n its own CP1; 0 builds it
    // without one (CP1 encodings raise Coprocessor Unusable). CP1 is never shared.
    parameter logic [NUM_CORES-1:0] FPU_ENABLE = '1,
    // mips32_1 options for every core (FEAT-051; the core README describes each). EIC is
    // not offered: hw_irq goes to every core, so an external controller's level could not
    // name one core.
    parameter int SHADOW_SETS = 1,   // GPR shadow sets: 1, 2 or 4
    parameter bit BIG_ENDIAN  = 1'b0,// big-endian data (BE-32)
    parameter bit EJTAG       = 1'b0,// EJTAG debug mode, the processor side
    parameter bit MIPS16      = 1'b0, // the MIPS16e ASE
    parameter bit SMALL_PAGES = 1'b0, // 1 KB TLB pages (PageGrain)
    parameter int TLB_ENTRIES = 16, // Dual TLB entries: 16 or 32
    // SYSTEM_BUS = 1: the system decodes the whole address space, as for mips32_1x4. There
    // is no boot ROM or decoder inside; i_* carries every fetch and d_* every data access
    // (p_* is idle). A transfer the core marks cacheable (HPROT[3], kseg0 or a cacheable
    // TLB page) goes through the shared cache, any other around it, and CACHE's I-cache
    // invalidate (and, with DCACHE_WRITE_THROUGH, its D-cache invalidate) clears the shared
    // cache. SYSTEM_BUS = 0 (default): the map in the header, unchanged.
    parameter bit SYSTEM_BUS = 1'b0,
    parameter bit DCACHE_WRITE_THROUGH = 1'b0, // 1: the D-cache writes every store to memory
    parameter int CACHE_LINES = 4,   // Lines of 16 bytes in each shared cache (power of two, >= 2)
    // IRQ_CTRL = 1: per-core interrupt routing, IPIs and run control (header). 0 (default):
    // hw_irq goes to every core and core_enable alone runs them, as before.
    parameter bit IRQ_CTRL = 1'b0,
    parameter int IPI_LINE = 4,      // With IRQ_CTRL: the hw_irq line pending IPIs drive (0-5)
    parameter logic [NUM_CORES-1:0] CORE_RUN_RESET = '1 // With IRQ_CTRL: CORE_RUN after reset
)(  //-------------------------------//------------------------------------------------
    // Global Signals                // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire         cpu_clk,     // CPU complex clock (independent of DDR/PCIe)
    input  wire         cpu_rst_n,    // Active-low asynchronous reset
    input  wire [NUM_CORES-1:0] core_enable, // Per-core run enable; low holds that core in reset
    //-------------------------------//------------------------------------------------
    // Instruction-bus AHB master    // → upstream system arbiter → DDR
    //-------------------------------//------------------------------------------------
    output wire         i_HSEL,      // Core instruction port select (active high)
    output wire         i_HWRITE,    // Core instruction port write enable (active high)
    output wire [  1:0] i_HTRANS,    // Core instruction port transfer type
    output wire [  2:0] i_HSIZE,     // Core instruction port transfer size (0=8-bit, 1=16-bit, 2=32-bit)
    output wire [  3:0] i_HPROT,     // Core instruction port protection (bit 0 = data access, bit 1 = privileged, bit 2 = fetch, bit 3 = locked) 
    output wire [A-1:0] i_HADDR,     // Core instruction port address
    output wire [D-1:0] i_HWDATA,    // Core instruction port write data (ignored by slaves, but may be used by a trace unit)
    input  wire [D-1:0] i_HRDATA,    // Core instruction port read data
    input  wire         i_HREADY,    // Core instruction port ready (from slave, active high)
    //-------------------------------//------------------------------------------------
    // Data DDR AHB master           // → upstream system arbiter → DDR
    //-------------------------------//------------------------------------------------
    output wire         d_HSEL,      // Core data port select (active high)
    output wire         d_HWRITE,    // Core data port write enable (active high)
    output wire [  1:0] d_HTRANS,    // Core data port transfer type
    output wire [  2:0] d_HSIZE,     // Core data port transfer size (0=8-bit, 1=16-bit, 2=32-bit)
    output wire [  3:0] d_HPROT,     // Core data port protection ([3] cacheable); with SYSTEM_BUS = 0 always 4'b1011
    output wire [A-1:0] d_HADDR,     // Core data port address
    output wire [D-1:0] d_HWDATA,    // Core data port write data
    input  wire [D-1:0] d_HRDATA,    // Core data port read data
    input  wire         d_HREADY,    // Core data port ready (from slave, active high)
    //-------------------------------//------------------------------------------------
    // Peripheral AHB master         // → upstream peripheral interconnect
    //-------------------------------//------------------------------------------------
    output wire         p_HSEL,      // Peripheral port select (active high)
    output wire         p_HWRITE,    // Peripheral port write enable (active high)
    output wire [  1:0] p_HTRANS,    // Peripheral port transfer type
    output wire [  2:0] p_HSIZE,     // Peripheral port transfer size (0=8-bit, 1=16-bit, 2=32-bit)
    output wire [A-1:0] p_HADDR,     // Peripheral port address
    output wire [D-1:0] p_HWDATA,    // Peripheral port write data
    input  wire [D-1:0] p_HRDATA,    // Peripheral port read data
    input  wire         p_HREADY,    // Peripheral port ready (from slave, active high)
    //-------------------------------//------------------------------------------------
    // Hardware Interrupt Lines      // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire [  5:0] hw_irq,      // HW interrupt lines: to every core, or through IRQ_CTRL's masks
    input  wire [NUM_CORES-1:0] nmi,        // Per-core NMI: a rising edge requests one (FEAT-051)
    input  wire [NUM_CORES-1:0] soft_reset, // Per-core soft reset: a rising edge requests one
    input  wire [NUM_CORES-1:0] dint,       // Per-core EJTAG debug interrupt (with EJTAG)
    //---------------------------------------------------------------------------------
    // EJTAG TAP (FEAT-086), with EJTAG; tie ej_trst_n low when no probe is fitted
    // The cores' TAPs form one chain: TDI → core 0 → core 1 → ... → TDO (one 5-bit IR each)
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

    //-----------------------------------------------------------------------------------
    // Per-core AHB signals — instruction ports (cores → I-bus arbiter)
    //-----------------------------------------------------------------------------------
    wire [    NUM_CORES-1:0] w_ci_HSEL;
    wire [    NUM_CORES-1:0] w_ci_HWRITE;
    wire [  NUM_CORES*2-1:0] w_ci_HTRANS;
    wire [  NUM_CORES*3-1:0] w_ci_HSIZE;
    wire [  NUM_CORES*4-1:0] w_ci_HPROT;
    wire [NUM_CORES*A  -1:0] w_ci_HADDR;
    wire [NUM_CORES*D  -1:0] w_ci_HWDATA;
    wire [NUM_CORES*D  -1:0] w_ci_HRDATA;
    wire [    NUM_CORES-1:0] w_ci_HREADY;

    //-----------------------------------------------------------------------------------
    // Per-core AHB signals — data ports (cores → D-bus arbiter)
    //-----------------------------------------------------------------------------------
    wire [    NUM_CORES-1:0] w_cd_HSEL;
    wire [    NUM_CORES-1:0] w_cd_HWRITE;
    wire [  NUM_CORES*2-1:0] w_cd_HTRANS;
    wire [  NUM_CORES*3-1:0] w_cd_HSIZE;
    wire [  NUM_CORES*4-1:0] w_cd_HPROT;
    wire [NUM_CORES*A  -1:0] w_cd_HADDR;
    wire [NUM_CORES*D  -1:0] w_cd_HWDATA;
    wire [NUM_CORES*D  -1:0] w_cd_HRDATA;
    wire [    NUM_CORES-1:0] w_cd_HREADY;

    //-----------------------------------------------------------------------------------
    // D-bus arbiter output → AHB decoder
    //-----------------------------------------------------------------------------------
    wire         w_darb_HSEL;
    wire         w_darb_HWRITE;
    wire [  1:0] w_darb_HTRANS;
    wire [  2:0] w_darb_HSIZE;
    wire [  3:0] w_darb_HPROT;
    wire [A-1:0] w_darb_HADDR;
    wire [D-1:0] w_darb_HWDATA;
    wire [D-1:0] w_darb_HRDATA;
    wire         w_darb_HREADY;
    wire         w_ll_invalidate;
    // The data arbiter's own slave side; w_darb_* is the bus after the optional
    // interrupt controller (the same wires without IRQ_CTRL)
    wire         w_darbo_HSEL;
    wire         w_darbo_HWRITE;
    wire [  1:0] w_darbo_HTRANS;
    wire [  2:0] w_darbo_HSIZE;
    wire [  3:0] w_darbo_HPROT;
    wire [A-1:0] w_darbo_HADDR;
    wire [D-1:0] w_darbo_HWDATA;
    wire [D-1:0] w_darbo_HRDATA;
    wire         w_darbo_HREADY;
    wire [NUM_CORES-1:0][5:0] w_core_irq;    // Each core's interrupt lines
    wire [NUM_CORES-1:0]      w_core_run;    // CORE_RUN (all ones without IRQ_CTRL)

    // Any completed store on the shared data bus, the controller's window included
    assign w_ll_invalidate = w_darbo_HSEL && w_darbo_HWRITE &&
                             w_darbo_HTRANS[1] && w_darbo_HREADY;

    //-----------------------------------------------------------------------------------
    // I-cache bridge wires  (I-bus arbiter output → I-cache → i_* port)
    //-----------------------------------------------------------------------------------
    wire         w_iarb_HSEL;
    wire         w_iarb_HWRITE;
    wire [  1:0] w_iarb_HTRANS;
    wire [  2:0] w_iarb_HSIZE;
    wire [  3:0] w_iarb_HPROT;
    wire [A-1:0] w_iarb_HADDR;
    wire [D-1:0] w_iarb_HWDATA;
    wire [D-1:0] w_iarb_HRDATA;
    wire         w_iarb_HREADY;
    // Instruction-side split: boot ROM window → boot ROM port B, the rest → I-cache
    localparam logic [A-1:0] IBOOT_BASE = 32'h1FC0_0000; // Same window as the data decoder's slave 0
    localparam logic [A-1:0] IBOOT_MASK = 32'hFFFF_0000; // 64 KB
    wire         w_iboot_sel;    // Address phase targets the boot ROM window
    reg          r_iboot_dp;     // Data phase belongs to the boot ROM
    wire [D-1:0] w_iboot_HRDATA; // Boot ROM port B read data
    wire [D-1:0] w_icache_HRDATA;// I-cache slave read data
    wire         w_icache_HREADY;// I-cache slave ready

    //-----------------------------------------------------------------------------------
    // D-cache bridge wires  (AHB decoder DDR slave → D-cache → d_* port)
    //-----------------------------------------------------------------------------------
    wire         w_ddec_HSEL;
    wire         w_ddec_HWRITE;
    wire [  1:0] w_ddec_HTRANS;
    wire [  2:0] w_ddec_HSIZE;
    wire [A-1:0] w_ddec_HADDR;
    wire [D-1:0] w_ddec_HWDATA;
    wire [D-1:0] w_ddec_HRDATA;
    wire         w_ddec_HREADY;

    //-----------------------------------------------------------------------------------
    // Boot ROM signals (AHB decoder slave 0 — internal)
    //-----------------------------------------------------------------------------------
    wire         w_boot_HSEL;
    wire         w_boot_HWRITE;
    wire [  1:0] w_boot_HTRANS;
    wire [  2:0] w_boot_HSIZE;
    wire [A-1:0] w_boot_HADDR;
    wire [D-1:0] w_boot_HWDATA;
    wire [D-1:0] w_boot_HRDATA;
    wire         w_boot_HREADY;

    //-----------------------------------------------------------------------------------
    // NUM_CORES × mips32_1 cores
    //-----------------------------------------------------------------------------------

    // EJTAG (FEAT-086): one TAP chain through the cores, core 0 nearest TDI
    wire [NUM_CORES:0]   w_ej_chain;
    wire [NUM_CORES-1:0] w_ej_oe, w_ej_prrst, w_ej_perrst;
    assign w_ej_chain[0] = ej_tdi;
    assign ej_tdo        = w_ej_chain[NUM_CORES];
    assign ej_tdo_oe     = |w_ej_oe;
    assign ej_prrst      = |w_ej_prrst;
    assign ej_perrst     = |w_ej_perrst;

    wire [NUM_CORES-1:0] w_icache_inv, w_dcache_inv;   // Each core's CACHE invalidate pulses
    wire                 w_icache_clear = SYSTEM_BUS ? |w_icache_inv : 1'b0;
    wire                 w_dcache_clear = (SYSTEM_BUS && DCACHE_WRITE_THROUGH) ? |w_dcache_inv : 1'b0;

    genvar ci;
    generate
        for (ci = 0; ci < NUM_CORES; ci++) begin : gen_core
            mips32_1
			#(	//---------------------------------------//------------------------------
				// Parameters                            // Description(s)
				//---------------------------------------//------------------------------
                .A        ( A 						 ), // AHB address width
                .D        ( D 						 ), // AHB data width
                .O  	  ( O 						 ), // GPR address width
                .CORE_ID  ( ci						 ), // Per-core CPUNum for EBase[9:0]
                .FPU_ENABLE ( FPU_ENABLE[ci]		 ), // Per-core CP1 (FPU)
                .SHADOW_SETS( SHADOW_SETS            ), // FEAT-051 options
                .BIG_ENDIAN ( BIG_ENDIAN             ),
                .EJTAG      ( EJTAG                  ),
                .MIPS16     ( MIPS16                 ),
                .SMALL_PAGES( SMALL_PAGES            ),
                .N          ( TLB_ENTRIES            ))
            u_core
			(	//--------------------------------------//-------------------------------
				// Global Signals
				//--------------------------------------//-------------------------------
                
                .i_clk    ( cpu_clk                  ), // [  1] CPU clock
                .i_rst_n   ( cpu_rst_n & core_enable[ci] & w_core_run[ci] ), // [  1] Global reset plus per-core release
                .ll_invalidate ( w_ll_invalidate      ), // [  1] Any completed shared-path store
                //-------------------------------// Instruction AHB port (→ I-bus arbiter)
                .i_HSEL   ( w_ci_HSEL  [ci]          ),  // [  1]
                .i_HWRITE ( w_ci_HWRITE[ci]          ),  // [  1]
                .i_HTRANS ( w_ci_HTRANS[ci*2 +: 2]   ),  // [  2]
                .i_HSIZE  ( w_ci_HSIZE [ci*3 +: 3]   ),  // [  3]
                .i_HPROT  ( w_ci_HPROT [ci*4 +: 4]   ),  // [  4]
                .i_HADDR  ( w_ci_HADDR [ci*A +: A]   ),  // [  A]
                .i_HWDATA ( w_ci_HWDATA[ci*D +: D]   ),  // [  D]
                .i_HRDATA ( w_ci_HRDATA[ci*D +: D]   ),  // [  D]
                .i_HREADY ( w_ci_HREADY[ci]          ), .i_HRESP(1'b0),  // [  1]
                //-------------------------------// Data AHB port (→ D-bus arbiter)
                .d_HSEL   ( w_cd_HSEL  [ci]          ),  // [  1]
                .d_HWRITE ( w_cd_HWRITE[ci]          ),  // [  1]
                .d_HTRANS ( w_cd_HTRANS[ci*2 +: 2]   ),  // [  2]
                .d_HSIZE  ( w_cd_HSIZE [ci*3 +: 3]   ),  // [  3]
                .d_HPROT  ( w_cd_HPROT [ci*4 +: 4]   ),  // [  4]
                .d_HADDR  ( w_cd_HADDR [ci*A +: A]   ),  // [  A]
                .d_HWDATA ( w_cd_HWDATA[ci*D +: D]   ),  // [  D]
                .d_HRDATA ( w_cd_HRDATA[ci*D +: D]   ),  // [  D]
                .d_HREADY ( w_cd_HREADY[ci]          ), .d_HRESP(1'b0), // [  1]
                .nmi      ( nmi[ci]                  ), // [  1]  NMI (FEAT-051 step 4)
                .dint     ( dint[ci]                 ), // [  1]  EJTAG debug interrupt (FEAT-051 step 9)
                .soft_reset( soft_reset[ci]          ), // [  1]  Soft reset (FEAT-051 step 4)
                .eic_ss    ( 4'd0                    ), // [  4]  No EIC in this top
                .eic_local (                         ), // [  4]
                .eic_ack   (                         ), // [  1]
                .perf_ext ( 4'h0                     ), // [  4]  Performance-counter events 4-7: none (FEAT-026)
                .hw_irq   ( w_core_irq[ci]           ), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0), // [  6]  HW interrupt lines
                .i_cop2_rdat ( 32'h0 ), .i_cop2_busy ( 1'b0 ), .i_cop2_cond ( 8'h0 ), // No CP2 in this top (COP2_ENABLE = 0)
                .o_icache_invalidate ( w_icache_inv[ci] ), // [  1]  CACHE I-invalidate (SYSTEM_BUS)
                .o_dcache_invalidate ( w_dcache_inv[ci] ), // [  1]  CACHE D-invalidate (DCACHE_WRITE_THROUGH)
                .o_iline_req         (               ), // [  1]  No I-cache line port in this top
                .o_iline_addr        (               ),
                .o_iline_cacheable   (               ),
                .i_iline_hit         ( 1'b0          ),
                .i_iline_data        ( '0            ),
                .ej_tck ( ej_tck ), .ej_tms ( ej_tms ), .ej_tdi ( w_ej_chain[ci] ), .ej_trst_n ( ej_trst_n ),
                .ej_tdo ( w_ej_chain[ci+1] ), .ej_tdo_oe ( w_ej_oe[ci] ),
                .ej_prrst ( w_ej_prrst[ci] ), .ej_perrst ( w_ej_perrst[ci] )
            );
        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Instruction-bus arbiter — NUM_CORES core instruction ports → i_* master port
    //-----------------------------------------------------------------------------------
    ahb_arbiter #(
        .N  ( NUM_CORES ),
        .A  ( A ),
        .D  ( D )
    ) u_i_arb (
        //-------------------------------// Global
        .i_clk    ( cpu_clk        ),   // [  1] CPU clock
        .i_rst_n   ( cpu_rst_n       ),   // [  1] Active-low reset
        //-------------------------------// Masters (4 core instruction ports)
        .i_m_HSEL   ( w_ci_HSEL      ),   // [  4]
        .i_m_HWRITE ( w_ci_HWRITE    ),   // [  4]
        .i_m_HTRANS ( w_ci_HTRANS    ),   // [  8]
        .i_m_HSIZE  ( w_ci_HSIZE     ),   // [ 12]
        .i_m_HPROT  ( w_ci_HPROT     ),   // [ 16]
        .i_m_HADDR  ( w_ci_HADDR     ),   // [4*A]
        .i_m_HWDATA ( w_ci_HWDATA    ),   // [4*D]
        .o_m_HRDATA ( w_ci_HRDATA    ),   // [4*D]
        .o_m_HREADY ( w_ci_HREADY    ),   // [  4]
        //-------------------------------// Slave (→ I-cache)
        .o_s_HSEL   ( w_iarb_HSEL    ),   // [  1]
        .o_s_HWRITE ( w_iarb_HWRITE  ),   // [  1]
        .o_s_HTRANS ( w_iarb_HTRANS  ),   // [  2]
        .o_s_HSIZE  ( w_iarb_HSIZE   ),   // [  3]
        .o_s_HPROT  ( w_iarb_HPROT   ),   // [  4]
        .o_s_HADDR  ( w_iarb_HADDR   ),   // [  A]
        .o_s_HWDATA ( w_iarb_HWDATA  ),   // [  D]
        .i_s_HRDATA ( w_iarb_HRDATA  ),   // [  D]
        .i_s_HREADY ( w_iarb_HREADY  )    // [  1]
    );

    //-----------------------------------------------------------------------------------
    // Data-bus arbiter — NUM_CORES core data ports → AHB decoder
    //-----------------------------------------------------------------------------------
    ahb_arbiter #(
        .N  ( NUM_CORES ),
        .A  ( A ),
        .D  ( D )
    ) u_d_arb (
        //-------------------------------// Global
        .i_clk    ( cpu_clk        ),   // [  1] CPU clock
        .i_rst_n   ( cpu_rst_n       ),   // [  1] Active-low reset
        //-------------------------------// Masters (4 core data ports)
        .i_m_HSEL   ( w_cd_HSEL      ),   // [  4]
        .i_m_HWRITE ( w_cd_HWRITE    ),   // [  4]
        .i_m_HTRANS ( w_cd_HTRANS    ),   // [  8]
        .i_m_HSIZE  ( w_cd_HSIZE     ),   // [ 12]
        .i_m_HPROT  ( w_cd_HPROT     ),   // [ 16]
        .i_m_HADDR  ( w_cd_HADDR     ),   // [4*A]
        .i_m_HWDATA ( w_cd_HWDATA    ),   // [4*D]
        .o_m_HRDATA ( w_cd_HRDATA    ),   // [4*D]
        .o_m_HREADY ( w_cd_HREADY    ),   // [  4]
        //-------------------------------// Slave (to AHB decoder)
        .o_s_HSEL   ( w_darbo_HSEL   ),   // [  1]
        .o_s_HWRITE ( w_darbo_HWRITE ),   // [  1]
        .o_s_HTRANS ( w_darbo_HTRANS ),   // [  2]
        .o_s_HSIZE  ( w_darbo_HSIZE  ),   // [  3]
        .o_s_HPROT  ( w_darbo_HPROT  ),   // [  4]
        .o_s_HADDR  ( w_darbo_HADDR  ),   // [  A]
        .o_s_HWDATA ( w_darbo_HWDATA ),   // [  D]
        .i_s_HRDATA ( w_darbo_HRDATA ),   // [  D]
        .i_s_HREADY ( w_darbo_HREADY )    // [  1]
    );


    //-----------------------------------------------------------------------------------
    // Optional interrupt control, IPI and run-control registers (IRQ_CTRL), between the
    // data arbiter and everything after it
    //-----------------------------------------------------------------------------------
    generate if (IRQ_CTRL) begin : g_irq_ctrl
        mips32_1x4_irq_ctrl #(
            .NUM_CORES      ( NUM_CORES             ),
            .ADR_BITS       ( A                     ),
            .DATA_BITS      ( D                     ),
            .IPI_LINE       ( IPI_LINE              ),
            .CORE_RUN_RESET ( 8'(CORE_RUN_RESET)    )
        ) u_irq_ctrl (
            .i_clk      ( cpu_clk         ),  // [  1]
            .i_rst_n    ( cpu_rst_n       ),  // [  1]
            .i_m_HSEL   ( w_darbo_HSEL    ),  // [  1] From the data arbiter
            .i_m_HADDR  ( w_darbo_HADDR   ),  // [  A]
            .i_m_HWRITE ( w_darbo_HWRITE  ),  // [  1]
            .i_m_HSIZE  ( w_darbo_HSIZE   ),  // [  3]
            .i_m_HTRANS ( w_darbo_HTRANS  ),  // [  2]
            .i_m_HWDATA ( w_darbo_HWDATA  ),  // [  D]
            .o_m_HRDATA ( w_darbo_HRDATA  ),  // [  D]
            .o_m_HREADY ( w_darbo_HREADY  ),  // [  1]
            .o_s_HSEL   ( w_darb_HSEL     ),  // [  1] Low (and IDLE) in the window
            .o_s_HTRANS ( w_darb_HTRANS   ),  // [  2]
            .i_s_HRDATA ( w_darb_HRDATA   ),  // [  D]
            .i_s_HREADY ( w_darb_HREADY   ),  // [  1]
            .i_irq      ( hw_irq          ),  // [  6]
            .o_core_irq ( w_core_irq      ),  // [N*6]
            .o_core_run ( w_core_run      )   // [  N]
        );
    end else begin : g_no_irq_ctrl
        assign w_darb_HSEL    = w_darbo_HSEL;
        assign w_darb_HTRANS  = w_darbo_HTRANS;
        assign w_darbo_HRDATA = w_darb_HRDATA;
        assign w_darbo_HREADY = w_darb_HREADY;
        assign w_core_irq     = {NUM_CORES{hw_irq}};
        assign w_core_run     = '1;
    end endgenerate
    assign w_darb_HWRITE = w_darbo_HWRITE;
    assign w_darb_HSIZE  = w_darbo_HSIZE;
    assign w_darb_HPROT  = w_darbo_HPROT;
    assign w_darb_HADDR  = w_darbo_HADDR;
    assign w_darb_HWDATA = w_darbo_HWDATA;

    generate if (!SYSTEM_BUS) begin : g_soc_map
        //-----------------------------------------------------------------------------------
        // AHB address decoder
        //   s0 → Boot ROM  (internal boot_rom_ahb, 0x1FC0_0000..0x1FC0_FFFF)
        //   s1 → p_*       (peripheral port,       0x1000_0000..0x1000_FFFF)
        //   s2 → d_*       (DDR master port,       0x0000_0000..0x0FFF_FFFF)
        //-----------------------------------------------------------------------------------
        ahb_decoder #(
            .A  ( A ),
            .D  ( D )
        ) u_decoder (
            //-------------------------------// Global
            .clk      ( cpu_clk        ),   // [  1] CPU clock
            .rst_n     ( cpu_rst_n       ),   // [  1] Active-low reset
            //-------------------------------// Master (from D-bus arbiter)
            .m_HSEL   ( w_darb_HSEL    ),   // [  1]
            .m_HWRITE ( w_darb_HWRITE  ),   // [  1]
            .m_HTRANS ( w_darb_HTRANS  ),   // [  2]
            .m_HSIZE  ( w_darb_HSIZE   ),   // [  3]
            .m_HPROT  ( w_darb_HPROT   ),   // [  4]
            .m_HADDR  ( w_darb_HADDR   ),   // [  A]
            .m_HWDATA ( w_darb_HWDATA  ),   // [  D]
            .m_HRDATA ( w_darb_HRDATA  ),   // [  D]
            .m_HREADY ( w_darb_HREADY  ),   // [  1]
            //-------------------------------// Slave 0: Boot ROM (internal)
            .s0_HSEL  ( w_boot_HSEL    ),   // [  1]
            .s0_HWRITE( w_boot_HWRITE  ),   // [  1]
            .s0_HTRANS( w_boot_HTRANS  ),   // [  2]
            .s0_HSIZE ( w_boot_HSIZE   ),   // [  3]
            .s0_HADDR ( w_boot_HADDR   ),   // [  A]
            .s0_HWDATA( w_boot_HWDATA  ),   // [  D]
            .s0_HRDATA( w_boot_HRDATA  ),   // [  D]
            .s0_HREADY( w_boot_HREADY  ),   // [  1]
            //-------------------------------// Slave 1: Peripheral port (external)
            .s1_HSEL  ( p_HSEL         ),   // [  1]
            .s1_HWRITE( p_HWRITE       ),   // [  1]
            .s1_HTRANS( p_HTRANS       ),   // [  2]
            .s1_HSIZE ( p_HSIZE        ),   // [  3]
            .s1_HADDR ( p_HADDR        ),   // [  A]
            .s1_HWDATA( p_HWDATA       ),   // [  D]
            .s1_HRDATA( p_HRDATA       ),   // [  D]
            .s1_HREADY( p_HREADY       ),   // [  1]
            //-------------------------------// Slave 2: DDR (→ D-cache)
            .s2_HSEL  ( w_ddec_HSEL    ),   // [  1]
            .s2_HWRITE( w_ddec_HWRITE  ),   // [  1]
            .s2_HTRANS( w_ddec_HTRANS  ),   // [  2]
            .s2_HSIZE ( w_ddec_HSIZE   ),   // [  3]
            .s2_HADDR ( w_ddec_HADDR   ),   // [  A]
            .s2_HWDATA( w_ddec_HWDATA  ),   // [  D]
            .s2_HRDATA( w_ddec_HRDATA  ),   // [  D]
            .s2_HREADY( w_ddec_HREADY  )    // [  1]
        );

        //-----------------------------------------------------------------------------------
        // Instruction cache — between I-bus arbiter and i_* DDR port.
        // Instruction fetches are always reads so the cache never dirties a line;
        // the WRITEBACK state is unreachable for this instance.
        //-----------------------------------------------------------------------------------
        ahb_direct_mapped_cache #(
            .A  ( A ),
            .D  ( D ),
            .NUM_LINES ( CACHE_LINES )
        ) u_i_cache (
            .i_clk    ( cpu_clk        ),   // [  1]
            .i_rst_n   ( cpu_rst_n       ),   // [  1]
            .i_invalidate ( 1'b0       ),   // [  1] CACHE is a no-op in this map
            //-------------------------------// Slave (from I-bus arbiter)
            .i_s_HSEL   ( w_iarb_HSEL && !w_iboot_sel ), // [  1] Not for boot ROM fetches
            .i_s_HTRANS ( w_iarb_HTRANS ),   // [  2]
            .s_HWRITE ( w_iarb_HWRITE ),   // [  1]
            .s_HSIZE  ( w_iarb_HSIZE  ),   // [  3]
            .s_HADDR  ( w_iarb_HADDR  ),   // [  A]
            .s_HWDATA ( w_iarb_HWDATA ),   // [  D]
            .s_HRDATA ( w_icache_HRDATA ),   // [  D]
            .s_HREADY ( w_icache_HREADY ),   // [  1]
            //-------------------------------// Master (→ i_* external port)
            .m_HSEL   ( i_HSEL        ),   // [  1]
            .m_HTRANS ( i_HTRANS      ),   // [  2]
            .m_HWRITE ( i_HWRITE      ),   // [  1]
            .m_HSIZE  ( i_HSIZE       ),   // [  3]
            .m_HADDR  ( i_HADDR       ),   // [  A]
            .m_HWDATA ( i_HWDATA      ),   // [  D]
            .m_HRDATA ( i_HRDATA      ),   // [  D]
            .m_HREADY ( i_HREADY      )    // [  1]
        );
        // Cache-generated fills are instruction reads; drive HPROT accordingly.
        assign i_HPROT = 4'b0110;  // instruction, privileged
        assign d_HPROT = 4'b1011;  // the D-cache's own transfers: cacheable data, privileged

        //-----------------------------------------------------------------------------------
        // Instruction-side boot ROM split (BUG-072). The reset fetch at 0xBFC0_0000 is a
        // physical 0x1FC0_0000 read on the instruction bus; it is served by the boot ROM's
        // port B, so the complex boots without a boot ROM on the system's i_* bus. The data
        // phase is tracked as the data decoder does: the select is captured when HREADY ends
        // a data phase, and steers HRDATA/HREADY until the next one ends.
        //-----------------------------------------------------------------------------------
        assign w_iboot_sel = w_iarb_HSEL && w_iarb_HTRANS[1] &&
                             ((w_iarb_HADDR & IBOOT_MASK) == IBOOT_BASE);

        always_ff @(posedge cpu_clk, negedge cpu_rst_n) begin : IBOOT_DATA_PHASE
            if (!cpu_rst_n)          r_iboot_dp <= 1'b0;
            else if (w_iarb_HREADY)  r_iboot_dp <= w_iboot_sel;
        end

        assign w_iarb_HRDATA = r_iboot_dp ? w_iboot_HRDATA : w_icache_HRDATA;
        assign w_iarb_HREADY = r_iboot_dp ? 1'b1           : w_icache_HREADY;

        //-----------------------------------------------------------------------------------
        // Data cache — between AHB decoder DDR output and d_* DDR port.
        // Peripheral (p_*) and Boot ROM (s0) traffic passes through the decoder
        // directly and is never cached.
        //-----------------------------------------------------------------------------------
        ahb_direct_mapped_cache #(
            .A  ( A ),
            .D  ( D ),
            .NUM_LINES ( CACHE_LINES ),
            .WRITE_THROUGH ( DCACHE_WRITE_THROUGH )
        ) u_d_cache (
            .i_clk    ( cpu_clk        ),   // [  1]
            .i_rst_n   ( cpu_rst_n       ),   // [  1]
            .i_invalidate ( 1'b0       ),   // [  1] CACHE is a no-op in this map
            //-------------------------------// Slave (from AHB decoder DDR slave)
            .i_s_HSEL   ( w_ddec_HSEL   ),   // [  1]
            .i_s_HTRANS ( w_ddec_HTRANS ),   // [  2]
            .s_HWRITE ( w_ddec_HWRITE ),   // [  1]
            .s_HSIZE  ( w_ddec_HSIZE  ),   // [  3]
            .s_HADDR  ( w_ddec_HADDR  ),   // [  A]
            .s_HWDATA ( w_ddec_HWDATA ),   // [  D]
            .s_HRDATA ( w_ddec_HRDATA ),   // [  D]
            .s_HREADY ( w_ddec_HREADY ),   // [  1]
            //-------------------------------// Master (→ d_* external port)
            .m_HSEL   ( d_HSEL        ),   // [  1]
            .m_HTRANS ( d_HTRANS      ),   // [  2]
            .m_HWRITE ( d_HWRITE      ),   // [  1]
            .m_HSIZE  ( d_HSIZE       ),   // [  3]
            .m_HADDR  ( d_HADDR       ),   // [  A]
            .m_HWDATA ( d_HWDATA      ),   // [  D]
            .m_HRDATA ( d_HRDATA      ),   // [  D]
            .m_HREADY ( d_HREADY      )    // [  1]
        );

        //-----------------------------------------------------------------------------------
        // Boot ROM — AHB slave, 64 KB (16 K × 32-bit words).
        // Port A serves data-bus reads of 0x1FC0_0000..0x1FC0_FFFF; port B serves
        // instruction fetches of the same window (BUG-072).
        //-----------------------------------------------------------------------------------
        boot_rom_ahb #(
            .A        ( A              ),
            .D        ( D              ),
            .HEX_FILE ( BOOT_ROM_HEX_FILE )
        ) u_boot_rom (
            .clk    ( cpu_clk       ),
            .rst_n   ( cpu_rst_n      ),
            .HSEL   ( w_boot_HSEL   ),
            .HWRITE ( w_boot_HWRITE ),
            .HTRANS ( w_boot_HTRANS ),
            .HSIZE  ( w_boot_HSIZE  ),
            .HADDR  ( w_boot_HADDR  ),
            .HWDATA ( w_boot_HWDATA ),
            .HRDATA ( w_boot_HRDATA ),
            .HREADY ( w_boot_HREADY ),
            .B_HSEL   ( w_iboot_sel    ),
            .B_HTRANS ( w_iarb_HTRANS  ),
            .B_HADDR  ( w_iarb_HADDR   ),
            .B_HRDATA ( w_iboot_HRDATA )
        );

    end : g_soc_map else begin : g_system_bus
        //-------------------------------------------------------------------------------
        // SYSTEM_BUS: the arbiters' outputs go to the system through the shared caches,
        // or around them when the core marks a transfer uncached. No boot ROM, no decoder.
        //-------------------------------------------------------------------------------
        wire         w_ic_HSEL, w_ic_HWRITE, w_ic_HREADY;
        wire [  1:0] w_ic_HTRANS;
        wire [  2:0] w_ic_HSIZE;
        wire [A-1:0] w_ic_HADDR;
        wire [D-1:0] w_ic_HWDATA, w_ic_HRDATA;
        wire         w_icm_HSEL, w_icm_HWRITE, w_icm_HREADY;
        wire [  1:0] w_icm_HTRANS;
        wire [  2:0] w_icm_HSIZE;
        wire [A-1:0] w_icm_HADDR;
        wire [D-1:0] w_icm_HWDATA, w_icm_HRDATA;

        mips32_1x2_uncached_split #(.A(A), .D(D), .FILL_HPROT(4'b1010)) u_i_split (
            .clk      ( cpu_clk        ), .rst_n    ( cpu_rst_n      ),
            .u_HSEL   ( w_iarb_HSEL    ), .u_HWRITE ( w_iarb_HWRITE  ), .u_HTRANS ( w_iarb_HTRANS ),
            .u_HSIZE  ( w_iarb_HSIZE   ), .u_HPROT  ( w_iarb_HPROT   ), .u_HADDR  ( w_iarb_HADDR  ),
            .u_HWDATA ( w_iarb_HWDATA  ), .u_HRDATA ( w_iarb_HRDATA  ), .u_HREADY ( w_iarb_HREADY ),
            .c_HSEL   ( w_ic_HSEL      ), .c_HWRITE ( w_ic_HWRITE    ), .c_HTRANS ( w_ic_HTRANS   ),
            .c_HSIZE  ( w_ic_HSIZE     ), .c_HADDR  ( w_ic_HADDR     ), .c_HWDATA ( w_ic_HWDATA   ),
            .c_HRDATA ( w_ic_HRDATA    ), .c_HREADY ( w_ic_HREADY    ),
            .cm_HSEL  ( w_icm_HSEL     ), .cm_HWRITE( w_icm_HWRITE   ), .cm_HTRANS( w_icm_HTRANS  ),
            .cm_HSIZE ( w_icm_HSIZE    ), .cm_HADDR ( w_icm_HADDR    ), .cm_HWDATA( w_icm_HWDATA  ),
            .cm_HRDATA( w_icm_HRDATA   ), .cm_HREADY( w_icm_HREADY   ),
            .x_HSEL   ( i_HSEL         ), .x_HWRITE ( i_HWRITE       ), .x_HTRANS ( i_HTRANS      ),
            .x_HSIZE  ( i_HSIZE        ), .x_HPROT  ( i_HPROT        ), .x_HADDR  ( i_HADDR       ),
            .x_HWDATA ( i_HWDATA       ), .x_HRDATA ( i_HRDATA       ), .x_HREADY ( i_HREADY      ));

        ahb_direct_mapped_cache #(.A(A), .D(D), .NUM_LINES(CACHE_LINES)) u_i_cache (
            .i_clk    ( cpu_clk        ), .i_rst_n  ( cpu_rst_n      ), .i_invalidate ( w_icache_clear ),
            .i_s_HSEL ( w_ic_HSEL      ), .i_s_HTRANS( w_ic_HTRANS   ), .s_HWRITE ( w_ic_HWRITE   ),
            .s_HSIZE  ( w_ic_HSIZE     ), .s_HADDR  ( w_ic_HADDR     ), .s_HWDATA ( w_ic_HWDATA   ),
            .s_HRDATA ( w_ic_HRDATA    ), .s_HREADY ( w_ic_HREADY    ),
            .m_HSEL   ( w_icm_HSEL     ), .m_HTRANS ( w_icm_HTRANS   ), .m_HWRITE ( w_icm_HWRITE  ),
            .m_HSIZE  ( w_icm_HSIZE    ), .m_HADDR  ( w_icm_HADDR    ), .m_HWDATA ( w_icm_HWDATA  ),
            .m_HRDATA ( w_icm_HRDATA   ), .m_HREADY ( w_icm_HREADY   ));

        wire         w_dc_HSEL, w_dc_HWRITE, w_dc_HREADY;
        wire [  1:0] w_dc_HTRANS;
        wire [  2:0] w_dc_HSIZE;
        wire [A-1:0] w_dc_HADDR;
        wire [D-1:0] w_dc_HWDATA, w_dc_HRDATA;
        wire         w_dcm_HSEL, w_dcm_HWRITE, w_dcm_HREADY;
        wire [  1:0] w_dcm_HTRANS;
        wire [  2:0] w_dcm_HSIZE;
        wire [A-1:0] w_dcm_HADDR;
        wire [D-1:0] w_dcm_HWDATA, w_dcm_HRDATA;

        mips32_1x2_uncached_split #(.A(A), .D(D), .FILL_HPROT(4'b1011)) u_d_split (
            .clk      ( cpu_clk        ), .rst_n    ( cpu_rst_n      ),
            .u_HSEL   ( w_darb_HSEL    ), .u_HWRITE ( w_darb_HWRITE  ), .u_HTRANS ( w_darb_HTRANS ),
            .u_HSIZE  ( w_darb_HSIZE   ), .u_HPROT  ( w_darb_HPROT   ), .u_HADDR  ( w_darb_HADDR  ),
            .u_HWDATA ( w_darb_HWDATA  ), .u_HRDATA ( w_darb_HRDATA  ), .u_HREADY ( w_darb_HREADY ),
            .c_HSEL   ( w_dc_HSEL      ), .c_HWRITE ( w_dc_HWRITE    ), .c_HTRANS ( w_dc_HTRANS   ),
            .c_HSIZE  ( w_dc_HSIZE     ), .c_HADDR  ( w_dc_HADDR     ), .c_HWDATA ( w_dc_HWDATA   ),
            .c_HRDATA ( w_dc_HRDATA    ), .c_HREADY ( w_dc_HREADY    ),
            .cm_HSEL  ( w_dcm_HSEL     ), .cm_HWRITE( w_dcm_HWRITE   ), .cm_HTRANS( w_dcm_HTRANS  ),
            .cm_HSIZE ( w_dcm_HSIZE    ), .cm_HADDR ( w_dcm_HADDR    ), .cm_HWDATA( w_dcm_HWDATA  ),
            .cm_HRDATA( w_dcm_HRDATA   ), .cm_HREADY( w_dcm_HREADY   ),
            .x_HSEL   ( d_HSEL         ), .x_HWRITE ( d_HWRITE       ), .x_HTRANS ( d_HTRANS      ),
            .x_HSIZE  ( d_HSIZE        ), .x_HPROT  ( d_HPROT        ), .x_HADDR  ( d_HADDR       ),
            .x_HWDATA ( d_HWDATA       ), .x_HRDATA ( d_HRDATA       ), .x_HREADY ( d_HREADY      ));

        ahb_direct_mapped_cache #(.A(A), .D(D), .NUM_LINES(CACHE_LINES),
                                  .WRITE_THROUGH(DCACHE_WRITE_THROUGH)) u_d_cache (
            .i_clk    ( cpu_clk        ), .i_rst_n  ( cpu_rst_n      ), .i_invalidate ( w_dcache_clear ),
            .i_s_HSEL ( w_dc_HSEL      ), .i_s_HTRANS( w_dc_HTRANS   ), .s_HWRITE ( w_dc_HWRITE   ),
            .s_HSIZE  ( w_dc_HSIZE     ), .s_HADDR  ( w_dc_HADDR     ), .s_HWDATA ( w_dc_HWDATA   ),
            .s_HRDATA ( w_dc_HRDATA    ), .s_HREADY ( w_dc_HREADY    ),
            .m_HSEL   ( w_dcm_HSEL     ), .m_HTRANS ( w_dcm_HTRANS   ), .m_HWRITE ( w_dcm_HWRITE  ),
            .m_HSIZE  ( w_dcm_HSIZE    ), .m_HADDR  ( w_dcm_HADDR    ), .m_HWDATA ( w_dcm_HWDATA  ),
            .m_HRDATA ( w_dcm_HRDATA   ), .m_HREADY ( w_dcm_HREADY   ));

        // The peripheral port is not used: d_* carries every data access
        assign p_HSEL   = 1'b0;
        assign p_HWRITE = 1'b0;
        assign p_HTRANS = 2'b00;
        assign p_HSIZE  = 3'b010;
        assign p_HADDR  = '0;
        assign p_HWDATA = '0;
    end : g_system_bus
    endgenerate

endmodule
