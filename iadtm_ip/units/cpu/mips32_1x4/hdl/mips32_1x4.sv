// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Module:  mips32_1x4
//  Description: Quad-Core (4×) MIPS32 CPU Complex
//
//  Architecture:
//    - 4× mips32_1 cores, each with AHB instruction and data ports
//    - Instruction-bus AHB arbiter (4 cores → single i_* master port)
//    - Data-bus AHB arbiter (4 cores → single d_* master port)
//    - Private 4KB I-cache per core (reduces SDRAM contention)
//    - Private CP1 (FPU) per core, selected by FPU_ENABLE; never shared or arbitrated
//    - Shared boot ROM (64 KB @ 0x1FC0_0000)
//    - Shared SDRAM controller window
//    - Priority: CPU0 > CPU1 > CPU2 > CPU3 (staggered boot)
//
//  Boot Sequence:
//    - All CPUs fetch from 0x1FC0_0000 (boot ROM)
//    - CPU0 runs bootloader. With CORE_RUN_RESET = 4'b0001, CPU1-3 stay in reset until
//      CPU0 writes their START_PC and sets their CORE_RUN bit (mips32_1x4_irq_ctrl);
//      with the default 4'b1111 every CPU runs from reset
//
//  Memory Map (as seen by each CPU):
//    0x0000_0000 .. 0x0FFF_FFFF   256 MB SDRAM (cacheable)
//    0x1000_0000 .. 0x1000_00FF   Peripherals (64 bytes/core window)
//    0x1FC0_0000 .. 0x1FCF_FFFF   Boot ROM (64 KB)
//    0x1FFE_0000 .. 0x1FFE_00FF   Interrupt control, IPI and run-control registers
//                                 (mips32_1x4_irq_ctrl; served here, not on d_*)
//
//  JTAG debug (HW-017, DEBUG_ENABLE = 1):
//    - mips32_1x4_debug is a fifth master on the data bus (after the cores) driven from a
//      virtual JTAG node on the dbg_* ports: memory and register reads and writes, a
//      per-core debug hold (core 0 included) and each core's last fetch address
//    - With DEBUG_ENABLE = 0 the dbg_* inputs are unused and dbg_tdo is 0
//
//  Date: 2026-07-03
//---------------------------------------------------------------------------------------

`timescale 1 ps / 1 ps
`default_nettype none

module mips32_1x4 #(
    parameter ADDR_BITS = 32,
    parameter DATA_BITS = 32,
    parameter NUM_CORES = 4,
    // Per-core write-through D-caches (FEAT-015 steps 4-5), kept coherent by snooping the
    // shared data bus. On by default since the EP4CGX150 board test (2026-11-21); with 0
    // each dcache_4kb is wires.
    parameter bit DCACHE_ENABLE = 1'b1,
    // CORE_RUN after reset: bit n = 1 lets core n run from reset; a 0 holds it in reset until
    // core 0 releases it through mips32_1x4_irq_ctrl. Bit 0 is always 1.
    parameter logic [3:0] CORE_RUN_RESET = 4'b1111,
    // Per-core FPU (cpu/fpu_integration): bit n = 1 gives core n its own CP1 (FPRs, FCSR
    // and FP datapath); 0 builds core n with mips32_1 FPU_ENABLE = 0 (Config1.FP = 0, every
    // CP1 encoding raises Coprocessor Unusable, CE = 1). CP1 is never shared between
    // cores, so there is no FPU arbitration; software saves FP state per thread.
    parameter logic [3:0] FPU_ENABLE = 4'b1111,
    // JTAG debug block (HW-017): 1 builds mips32_1x4_debug as a data-bus master behind the
    // dbg_* virtual JTAG node ports; 0 leaves it out (and the data arbiter at NUM_CORES)
    parameter bit DEBUG_ENABLE = 1'b0,
    // mips32_1 options for every core (FEAT-051; the core README describes each). EIC is
    // not offered: mips32_1x4_irq_ctrl routes hw_irq to the cores.
    parameter int SHADOW_SETS = 1,       // GPR shadow sets: 1, 2 or 4
    parameter bit BIG_ENDIAN  = 1'b0,    // big-endian data (BE-32)
    parameter bit EJTAG       = 1'b0,    // EJTAG debug mode, the processor side
    parameter bit MIPS16      = 1'b0,    // the MIPS16e ASE
    parameter bit SMALL_PAGES = 1'b0,    // 1 KB TLB pages (PageGrain)
    parameter bit MULTIPLY_PIPE = 1'b0,  // multiplies take four clocks, not one, for a faster clock
    parameter bit ADDRESS_PIPE = 1'b0,   // loads and stores register their translation, one clock more
    parameter bit FAST_ADD    = 1'b0,    // prefix adders on the cores' slow carry chains (ASIC)
    parameter bit ICACHE_HIT_PIPE = 1'b0,// I-cache bursts register their tag compare, one clock more
    parameter bit DCACHE_HIT_PIPE = 1'b0,// D-cache loads register their tag compare, one clock more
    parameter bit TLB_WRITE_PIPE = 1'b0, // TLB writes register their duplicate check, one clock more
    parameter int TLB_ENTRIES = 16       // Dual TLB entries: 16 or 32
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

    // Data AHB master (to shared data bus / SDRAM)
    output wire                   d_HSEL,
    output wire [ADDR_BITS-1:0]   d_HADDR,
    output wire                   d_HWRITE,
    output wire [2:0]             d_HSIZE,
    output wire [1:0]             d_HTRANS,
    output wire [3:0]             d_HPROT,
    output wire [DATA_BITS-1:0]   d_HWDATA,
    input  wire [DATA_BITS-1:0]   d_HRDATA,
    input  wire                   d_HREADY,

    // External interrupt lines, routed to each core by mips32_1x4_irq_ctrl
    input  wire [5:0]             hw_irq,

    // Per-core NMI, soft reset and EJTAG debug interrupt (FEAT-051): a rising edge
    // requests one. Tie to 0 if unused; dint needs EJTAG.
    input  wire [NUM_CORES-1:0]   nmi,
    input  wire [NUM_CORES-1:0]   soft_reset,
    input  wire [NUM_CORES-1:0]   dint,

    // JTAG debug: a virtual JTAG node's signals (sld_virtual_jtag tck, tdi, tdo and
    // virtual_state_cdr/sdr/udr); used only when DEBUG_ENABLE = 1, else tie to 0
    input  wire                   dbg_tck,
    input  wire                   dbg_tdi,
    output wire                   dbg_tdo,
    input  wire                   dbg_cdr,
    input  wire                   dbg_sdr,
    input  wire                   dbg_udr,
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
    // Local nets: Per-core AHB signals (before I-cache)
    //-----------------------------------------------------------------------------------

    // Instruction ports (cores → I-caches)
    wire                   w_cpu_i_HSEL  [NUM_CORES-1:0];
    wire [ADDR_BITS-1:0]   w_cpu_i_HADDR [NUM_CORES-1:0];
    wire                   w_cpu_i_HWRITE[NUM_CORES-1:0];
    wire [2:0]             w_cpu_i_HSIZE [NUM_CORES-1:0];
    wire [1:0]             w_cpu_i_HTRANS[NUM_CORES-1:0];
    wire [3:0]             w_cpu_i_HPROT [NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_cpu_i_HWDATA[NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_cpu_i_HRDATA[NUM_CORES-1:0];
    wire                   w_cpu_i_HREADY[NUM_CORES-1:0];

    // Data ports (cores → arbiter)
    wire                   w_cpu_d_HSEL  [NUM_CORES-1:0];
    wire [ADDR_BITS-1:0]   w_cpu_d_HADDR [NUM_CORES-1:0];
    wire                   w_cpu_d_HWRITE[NUM_CORES-1:0];
    wire [2:0]             w_cpu_d_HSIZE [NUM_CORES-1:0];
    wire [1:0]             w_cpu_d_HTRANS[NUM_CORES-1:0];
    wire [3:0]             w_cpu_d_HPROT [NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_cpu_d_HWDATA[NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_cpu_d_HRDATA[NUM_CORES-1:0];
    wire                   w_cpu_d_HREADY[NUM_CORES-1:0];

    // D-cache outputs (to data arbiter)
    wire [ADDR_BITS-1:0]   w_dc_HADDR [NUM_CORES-1:0];
    wire                   w_dc_HWRITE[NUM_CORES-1:0];
    wire [2:0]             w_dc_HSIZE [NUM_CORES-1:0];
    wire [1:0]             w_dc_HTRANS[NUM_CORES-1:0];
    wire [3:0]             w_dc_HPROT [NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_dc_HWDATA[NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_dc_HRDATA[NUM_CORES-1:0];
    wire                   w_dc_HREADY[NUM_CORES-1:0];
    wire [NUM_CORES-1:0]   w_dcache_invalidate;  // Core CACHE D-invalidate → its own D-cache
    wire [NUM_CORES-1:0]   w_ic_fill;            // FEAT-026 events: I-cache line fill starts
    wire [NUM_CORES-1:0]   w_dc_load_hit;        //   D-cache load hit
    wire [NUM_CORES-1:0]   w_dc_load_miss;       //   D-cache load miss

    // Line port between each core's fetch unit and its I-cache (FEAT-039)
    wire [NUM_CORES-1:0]   w_iline_req, w_iline_cacheable, w_iline_hit;
    wire [ADDR_BITS-1:0]   w_iline_addr [NUM_CORES-1:0];
    wire [4*DATA_BITS-1:0] w_iline_data [NUM_CORES-1:0];

    // Data-bus masters: the cores, then the debug master when DEBUG_ENABLE = 1
    localparam int D_MASTERS = NUM_CORES + (DEBUG_ENABLE ? 1 : 0);
    localparam int D_GW      = (D_MASTERS > 4) ? 3 : (D_MASTERS > 2) ? 2 : 1;

    // Snoop (FEAT-015 step 5): a store accepted on the shared data bus, the same event that
    // clears LL reservations. Every I-cache takes it; a D-cache skips its own core's
    // stores, which have already updated its line. The debug master's stores (master
    // NUM_CORES) are snooped by every D-cache.
    wire [D_GW-1:0]        w_d_master;           // Arbiter grant: whose address phase is on d_*
    wire                   w_snoop = d_HSEL && d_HWRITE && d_HTRANS[1] && d_HREADY;

    // I-cache outputs (to instruction arbiter)
    wire [ADDR_BITS-1:0]   w_ic_HADDR [NUM_CORES-1:0];
    wire                   w_ic_HWRITE[NUM_CORES-1:0];
    wire [2:0]             w_ic_HSIZE [NUM_CORES-1:0];
    wire [1:0]             w_ic_HTRANS[NUM_CORES-1:0];
    wire [3:0]             w_ic_HPROT [NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_ic_HWDATA[NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_ic_HRDATA[NUM_CORES-1:0];
    wire                   w_ic_HREADY[NUM_CORES-1:0];

    // Data arbiter's slave port (to mips32_1x4_irq_ctrl and d_*)
    wire                   w_arb_d_HSEL;
    wire [1:0]             w_arb_d_HTRANS;
    wire [DATA_BITS-1:0]   w_arb_d_HRDATA;
    wire                   w_arb_d_HREADY;

    // Interrupt lines after per-core routing and IPI merge
    wire [NUM_CORES-1:0][5:0] w_core_irq;
    wire [NUM_CORES-1:0]      w_core_run;                // mips32_1x4_irq_ctrl CORE_RUN: low holds a core in reset
    wire [NUM_CORES-1:0]      w_icache_invalidate;  // Core CACHE/SYNCI → its own I-cache

    // JTAG debug (HW-017)
    wire [NUM_CORES-1:0]      w_dbg_hold;           // Debug hold: low holds that core in reset
    wire [NUM_CORES-1:0]      w_core_rst_n;         // Each core's reset: system, CORE_RUN, debug hold
    wire [NUM_CORES-1:0][ADDR_BITS-1:0] w_fetch_addr; // Each core's last fetch address

    // Data arbiter master ports (index = master: cores, then the debug master)
    wire [D_MASTERS-1:0][ADDR_BITS-1:0] w_dm_HADDR;
    wire [D_MASTERS-1:0]                w_dm_HWRITE;
    wire [D_MASTERS-1:0][2:0]           w_dm_HSIZE;
    wire [D_MASTERS-1:0][1:0]           w_dm_HTRANS;
    wire [D_MASTERS-1:0][3:0]           w_dm_HPROT;
    wire [D_MASTERS-1:0][DATA_BITS-1:0] w_dm_HWDATA;
    wire [D_MASTERS-1:0][DATA_BITS-1:0] w_dm_HRDATA;
    wire [D_MASTERS-1:0]                w_dm_HREADY;

    //-----------------------------------------------------------------------------------
    // CPU Core Instantiation Loop
    //-----------------------------------------------------------------------------------

    // Config1 cache fields for each core (FEAT-044): both L1 caches are 4 KB, direct
    // mapped, with 16-byte lines (256 lines): IS/DS = 2 (64 << 2 = 256 sets),
    // IL/DL = 3 (2 << 3 = 16 bytes), IA/DA = 0 (one way). No D-cache when DCACHE_ENABLE = 0.
    localparam logic [8:0] L1_CONFIG1 = {3'd2, 3'd3, 3'd0};


    // EJTAG (FEAT-086): one TAP chain through the cores, core 0 nearest TDI
    wire [NUM_CORES:0]   w_ej_chain;
    wire [NUM_CORES-1:0] w_ej_oe, w_ej_prrst, w_ej_perrst;
    assign w_ej_chain[0] = ej_tdi;
    assign ej_tdo        = w_ej_chain[NUM_CORES];
    assign ej_tdo_oe     = |w_ej_oe;
    assign ej_prrst      = |w_ej_prrst;
    assign ej_perrst     = |w_ej_perrst;

    genvar core_id;
    
    generate
        for (core_id = 0; core_id < NUM_CORES; core_id++) begin : CPU_CORES

            // Instantiate mips32_1 core
            mips32_1 #(
                .A(ADDR_BITS),
                .D(DATA_BITS),
                .CORE_ID(core_id),
                .FPU_ENABLE(FPU_ENABLE[core_id]),
                .LINE_PORT(1'b1),
                .ICACHE_CFG(L1_CONFIG1),
                .DCACHE_CFG(DCACHE_ENABLE ? L1_CONFIG1 : 9'd0),
                .SHADOW_SETS(SHADOW_SETS),
                .BIG_ENDIAN(BIG_ENDIAN),
                .EJTAG(EJTAG),
                .MIPS16(MIPS16),
                .SMALL_PAGES(SMALL_PAGES),
                .MULTIPLY_PIPE(MULTIPLY_PIPE),
                .ADDRESS_PIPE(ADDRESS_PIPE),
                .FAST_ADD(FAST_ADD),
                .TLB_WRITE_PIPE(TLB_WRITE_PIPE),
                .N(TLB_ENTRIES)
            ) u_cpu (
                .i_clk          (clk),
                .i_rst_n         (w_core_rst_n[core_id]),
                .ll_invalidate  (w_snoop),
                
                // Instruction port (to I-cache)
                .i_HSEL         (w_cpu_i_HSEL[core_id]),
                .i_HWRITE       (w_cpu_i_HWRITE[core_id]),
                .i_HTRANS       (w_cpu_i_HTRANS[core_id]),
                .i_HSIZE        (w_cpu_i_HSIZE[core_id]),
                .i_HPROT        (w_cpu_i_HPROT[core_id]),
                .i_HADDR        (w_cpu_i_HADDR[core_id]),
                .i_HWDATA       (w_cpu_i_HWDATA[core_id]),
                .i_HRDATA       (w_cpu_i_HRDATA[core_id]),
                .i_HREADY       (w_cpu_i_HREADY[core_id]), .i_HRESP(1'b0),
                
                // Data port (to arbiter/bus)
                .d_HSEL         (w_cpu_d_HSEL[core_id]),
                .d_HWRITE       (w_cpu_d_HWRITE[core_id]),
                .d_HTRANS       (w_cpu_d_HTRANS[core_id]),
                .d_HSIZE        (w_cpu_d_HSIZE[core_id]),
                .d_HPROT        (w_cpu_d_HPROT[core_id]),
                .d_HADDR        (w_cpu_d_HADDR[core_id]),
                .d_HWDATA       (w_cpu_d_HWDATA[core_id]),
                .d_HRDATA       (w_cpu_d_HRDATA[core_id]),
                .d_HREADY       (w_cpu_d_HREADY[core_id]), .d_HRESP(1'b0),
                
                // Interrupts
                .hw_irq         (w_core_irq[core_id]), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
                .i_cop2_rdat ( 32'h0 ), .i_cop2_busy ( 1'b0 ), .i_cop2_cond ( 8'h0 ), // No CP2 in this top (COP2_ENABLE = 0)

                // Performance-counter events 4-7 (FEAT-026): I-cache fills, D-cache load
                // misses, D-cache load hits, other cores' stores on the shared data bus
                .nmi            ( nmi[core_id] ),        // NMI (FEAT-051 step 4)
                .dint           ( dint[core_id] ),       // EJTAG debug interrupt (FEAT-051 step 9)
                .soft_reset     ( soft_reset[core_id] ), // Soft reset (FEAT-051 step 4)
                .eic_ss         ( 4'd0 ),                // No EIC in this top
                .eic_local      (      ),
                .eic_ack        (      ),
                .perf_ext       ({w_snoop && (w_d_master != D_GW'(core_id)), w_dc_load_hit[core_id],
                                  w_dc_load_miss[core_id], w_ic_fill[core_id]}),

                // Cache maintenance (CACHE I-invalidate / SYNCI)
                .o_store_pending     (    ),  // POSTED_STORES = 0
                .o_icache_invalidate (w_icache_invalidate[core_id]),
                .o_dcache_invalidate (w_dcache_invalidate[core_id]),

                // Line port to its I-cache (FEAT-039)
                .o_iline_req         (w_iline_req[core_id]),
                .o_iline_addr        (w_iline_addr[core_id]),
                .o_iline_cacheable   (w_iline_cacheable[core_id]),
                .i_iline_hit         (w_iline_hit[core_id]),
                .i_iline_data        (w_iline_data[core_id]),

                // EJTAG TAP chain (FEAT-086)
                .ej_tck ( ej_tck ), .ej_tms ( ej_tms ), .ej_tdi ( w_ej_chain[core_id] ), .ej_trst_n ( ej_trst_n ),
                .ej_tdo ( w_ej_chain[core_id+1] ), .ej_tdo_oe ( w_ej_oe[core_id] ),
                .ej_prrst ( w_ej_prrst[core_id] ), .ej_perrst ( w_ej_perrst[core_id] )
            );

            // Private 4KB D-cache per core (wires if DCACHE_ENABLE = 0)
            dcache_4kb #(
                .ENABLE(DCACHE_ENABLE),
                .ADDR_BITS(ADDR_BITS),
                .DATA_BITS(DATA_BITS),
                .LINE_BYTES(16),
                .NUM_LINES(256),
                .HIT_PIPE(DCACHE_HIT_PIPE)
            ) u_dcache (
                .clk            (clk),
                .rst_n          (rst_n),
                .i_invalidate   (w_dcache_invalidate[core_id]),
                .i_snoop        (w_snoop && (w_d_master != D_GW'(core_id))),
                .i_snoop_addr   (d_HADDR),

                // From CPU
                .i_HSEL         (w_cpu_d_HSEL[core_id]),
                .i_HADDR        (w_cpu_d_HADDR[core_id]),
                .i_HWRITE       (w_cpu_d_HWRITE[core_id]),
                .i_HSIZE        (w_cpu_d_HSIZE[core_id]),
                .i_HTRANS       (w_cpu_d_HTRANS[core_id]),
                .i_HPROT        (w_cpu_d_HPROT[core_id]),
                .i_HWDATA       (w_cpu_d_HWDATA[core_id]),
                .i_HRDATA       (w_cpu_d_HRDATA[core_id]),
                .i_HREADY       (w_cpu_d_HREADY[core_id]),

                // To data arbiter
                .o_HADDR        (w_dc_HADDR[core_id]),
                .o_HWRITE       (w_dc_HWRITE[core_id]),
                .o_HSIZE        (w_dc_HSIZE[core_id]),
                .o_HTRANS       (w_dc_HTRANS[core_id]),
                .o_HPROT        (w_dc_HPROT[core_id]),
                .o_HWDATA       (w_dc_HWDATA[core_id]),
                .o_HRDATA       (w_dc_HRDATA[core_id]),
                .o_HREADY       (w_dc_HREADY[core_id]),
                .o_load_hit     (w_dc_load_hit[core_id]),
                .o_load_miss    (w_dc_load_miss[core_id])
            );

            // Private 4KB I-cache per core
            icache_4kb #(
                .ADDR_BITS(ADDR_BITS),
                .DATA_BITS(DATA_BITS),
                .LINE_BYTES(16),
                .NUM_LINES(256),
                .HIT_PIPE(ICACHE_HIT_PIPE)
            ) u_icache (
                .clk            (clk),
                .rst_n           (rst_n),
                .i_invalidate   (w_icache_invalidate[core_id]),
                .i_snoop        (w_snoop),
                .i_snoop_addr   (d_HADDR),
                .i_line_req     (w_iline_req[core_id]),
                .i_line_addr    (w_iline_addr[core_id]),
                .i_line_cacheable(w_iline_cacheable[core_id]),
                .o_line_hit     (w_iline_hit[core_id]),
                .o_line_data    (w_iline_data[core_id]),
                
                // From CPU
                .i_HADDR        (w_cpu_i_HADDR[core_id]),
                .i_HWRITE       (w_cpu_i_HWRITE[core_id]),
                .i_HSIZE        (w_cpu_i_HSIZE[core_id]),
                .i_HTRANS       (w_cpu_i_HTRANS[core_id]),
                .i_HPROT        (w_cpu_i_HPROT[core_id]),
                .i_HWDATA       (w_cpu_i_HWDATA[core_id]),
                .i_HRDATA       (w_cpu_i_HRDATA[core_id]),
                .i_HREADY       (w_cpu_i_HREADY[core_id]),
                
                // To instruction arbiter
                .o_HADDR        (w_ic_HADDR[core_id]),
                .o_HWRITE       (w_ic_HWRITE[core_id]),
                .o_HSIZE        (w_ic_HSIZE[core_id]),
                .o_HTRANS       (w_ic_HTRANS[core_id]),
                .o_HPROT        (w_ic_HPROT[core_id]),
                .o_HWDATA       (w_ic_HWDATA[core_id]),
                .o_HRDATA       (w_ic_HRDATA[core_id]),
                .o_HREADY       (w_ic_HREADY[core_id]),
                .o_fill_start   (w_ic_fill[core_id])
            );

            // Reset: system reset, CORE_RUN (mips32_1x4_irq_ctrl) and the debug hold
            assign w_core_rst_n[core_id] = rst_n & w_core_run[core_id] & ~w_dbg_hold[core_id];

            // Data arbiter master port of this core
            assign w_dm_HADDR [core_id] = w_dc_HADDR [core_id];
            assign w_dm_HWRITE[core_id] = w_dc_HWRITE[core_id];
            assign w_dm_HSIZE [core_id] = w_dc_HSIZE [core_id];
            assign w_dm_HTRANS[core_id] = w_dc_HTRANS[core_id];
            assign w_dm_HPROT [core_id] = w_dc_HPROT [core_id];
            assign w_dm_HWDATA[core_id] = w_dc_HWDATA[core_id];
            assign w_dc_HRDATA[core_id] = w_dm_HRDATA[core_id];
            assign w_dc_HREADY[core_id] = w_dm_HREADY[core_id];

        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Instruction Bus Arbiter (4 I-caches → 1 instruction port)
    //-----------------------------------------------------------------------------------

    ahb_4_to_1_arbiter #(
        .ADDR_BITS(ADDR_BITS),
        .DATA_BITS(DATA_BITS)
    ) u_i_arbiter (
        .clk        (clk),
        .rst_n       (rst_n),
        
        // Slave port (to external instruction bus)
        .s_HSEL     (i_HSEL),
        .s_HADDR    (i_HADDR),
        .s_HWRITE   (i_HWRITE),
        .s_HSIZE    (i_HSIZE),
        .s_HTRANS   (i_HTRANS),
        .s_HPROT    (i_HPROT),
        .s_HWDATA   (i_HWDATA),
        .s_HRDATA   (i_HRDATA),
        .s_HREADY   (i_HREADY),
        .s_master   (),
        
        // Master ports (from cores 0-3)
        .m0_HADDR   (w_ic_HADDR[0]),
        .m0_HWRITE  (w_ic_HWRITE[0]),
        .m0_HSIZE   (w_ic_HSIZE[0]),
        .m0_HTRANS  (w_ic_HTRANS[0]),
        .m0_HPROT   (w_ic_HPROT[0]),
        .m0_HWDATA  (w_ic_HWDATA[0]),
        .m0_HRDATA  (w_ic_HRDATA[0]),
        .m0_HREADY  (w_ic_HREADY[0]),
        
        .m1_HADDR   (w_ic_HADDR[1]),
        .m1_HWRITE  (w_ic_HWRITE[1]),
        .m1_HSIZE   (w_ic_HSIZE[1]),
        .m1_HTRANS  (w_ic_HTRANS[1]),
        .m1_HPROT   (w_ic_HPROT[1]),
        .m1_HWDATA  (w_ic_HWDATA[1]),
        .m1_HRDATA  (w_ic_HRDATA[1]),
        .m1_HREADY  (w_ic_HREADY[1]),
        
        .m2_HADDR   (w_ic_HADDR[2]),
        .m2_HWRITE  (w_ic_HWRITE[2]),
        .m2_HSIZE   (w_ic_HSIZE[2]),
        .m2_HTRANS  (w_ic_HTRANS[2]),
        .m2_HPROT   (w_ic_HPROT[2]),
        .m2_HWDATA  (w_ic_HWDATA[2]),
        .m2_HRDATA  (w_ic_HRDATA[2]),
        .m2_HREADY  (w_ic_HREADY[2]),
        
        .m3_HADDR   (w_ic_HADDR[3]),
        .m3_HWRITE  (w_ic_HWRITE[3]),
        .m3_HSIZE   (w_ic_HSIZE[3]),
        .m3_HTRANS  (w_ic_HTRANS[3]),
        .m3_HPROT   (w_ic_HPROT[3]),
        .m3_HWDATA  (w_ic_HWDATA[3]),
        .m3_HRDATA  (w_ic_HRDATA[3]),
        .m3_HREADY  (w_ic_HREADY[3])
    );

    //-----------------------------------------------------------------------------------
    // Data Bus Arbiter (cores, then the debug master → 1 data port)
    //-----------------------------------------------------------------------------------

    ahb_n_to_1_arbiter #(
        .NUM_MASTERS(D_MASTERS),
        .ADDR_BITS(ADDR_BITS),
        .DATA_BITS(DATA_BITS),
        .GW(D_GW)
    ) u_d_arbiter (
        .clk        (clk),
        .rst_n      (rst_n),

        // Slave port (to mips32_1x4_irq_ctrl and the external data bus)
        .s_HSEL     (w_arb_d_HSEL),
        .s_HADDR    (d_HADDR),
        .s_HWRITE   (d_HWRITE),
        .s_HSIZE    (d_HSIZE),
        .s_HTRANS   (w_arb_d_HTRANS),
        .s_HPROT    (d_HPROT),
        .s_HWDATA   (d_HWDATA),
        .s_HRDATA   (w_arb_d_HRDATA),
        .s_HREADY   (w_arb_d_HREADY),
        .s_master   (w_d_master),

        // Master ports
        .m_HADDR    (w_dm_HADDR),
        .m_HWRITE   (w_dm_HWRITE),
        .m_HSIZE    (w_dm_HSIZE),
        .m_HTRANS   (w_dm_HTRANS),
        .m_HPROT    (w_dm_HPROT),
        .m_HWDATA   (w_dm_HWDATA),
        .m_HRDATA   (w_dm_HRDATA),
        .m_HREADY   (w_dm_HREADY)
    );

    //-----------------------------------------------------------------------------------
    // JTAG debug (HW-017): data-bus master NUM_CORES, debug hold, fetch-address samples
    //-----------------------------------------------------------------------------------

    generate
        if (DEBUG_ENABLE) begin : DEBUG

            // Each core's last instruction-fetch address: an I-cache line lookup or an
            // address phase accepted on its instruction port
            logic [NUM_CORES-1:0][ADDR_BITS-1:0] r_fetch_addr;

            always_ff @(posedge clk) begin
                if (!rst_n)
                    r_fetch_addr <= '0;
                else
                    for (int c = 0; c < NUM_CORES; c++) begin
                        if (w_iline_req[c])
                            r_fetch_addr[c] <= w_iline_addr[c];
                        else if (w_cpu_i_HTRANS[c][1] && w_cpu_i_HREADY[c])
                            r_fetch_addr[c] <= w_cpu_i_HADDR[c];
                    end
            end

            assign w_fetch_addr = r_fetch_addr;

            mips32_1x4_debug
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .NUM_CORES      ( NUM_CORES     ), // Cores
                .ADDR_BITS      ( ADDR_BITS     ), // Address bus width
                .DATA_BITS      ( DATA_BITS     )) // Data bus width
            u_debug                                //------------------------------------
            (   //---------------------------------//------------------------------------
                // JTAG node (TCK domain)          // Direction, width, description
                //---------------------------------//------------------------------------
                .i_tck          ( dbg_tck       ), // [I][1]   TCK
                .i_tdi          ( dbg_tdi       ), // [I][1]   TDI
                .o_tdo          ( dbg_tdo       ), // [O][1]   TDO
                .i_cdr          ( dbg_cdr       ), // [I][1]   Capture-DR
                .i_sdr          ( dbg_sdr       ), // [I][1]   Shift-DR
                .i_udr          ( dbg_udr       ), // [I][1]   Update-DR
                //---------------------------------//------------------------------------
                // Clocks and resets               // Direction, width, description
                //---------------------------------//------------------------------------
                .i_clk          ( clk           ), // [I][1]   System clock
                .i_rst_n        ( rst_n         ), // [I][1]   Reset active-low
                //---------------------------------//------------------------------------
                // AHB master (data arbiter port)  // Direction, width, description
                //---------------------------------//------------------------------------
                .o_HADDR        ( w_dm_HADDR [NUM_CORES] ), // [O][A] Address
                .o_HWRITE       ( w_dm_HWRITE[NUM_CORES] ), // [O][1] Write enable
                .o_HSIZE        ( w_dm_HSIZE [NUM_CORES] ), // [O][3] Transfer size
                .o_HTRANS       ( w_dm_HTRANS[NUM_CORES] ), // [O][2] Transfer type
                .o_HPROT        ( w_dm_HPROT [NUM_CORES] ), // [O][4] Protection
                .o_HWDATA       ( w_dm_HWDATA[NUM_CORES] ), // [O][D] Write data
                .i_HRDATA       ( w_dm_HRDATA[NUM_CORES] ), // [I][D] Read data
                .i_HREADY       ( w_dm_HREADY[NUM_CORES] ), // [I][1] Transfer ready
                //---------------------------------//------------------------------------
                // Cores                           // Direction, width, description
                //---------------------------------//------------------------------------
                .o_hold         ( w_dbg_hold    ), // [O][N]   Debug hold
                .i_running      ( w_core_rst_n  ), // [I][N]   Out of reset
                .i_fetch_addr   ( w_fetch_addr  )); // [I][NxA] Last fetch addresses

        end
        else begin : NO_DEBUG
            assign w_dbg_hold   = '0;
            assign w_fetch_addr = '0;
            assign dbg_tdo      = 1'b0;
        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Interrupt control and IPI registers (between the data arbiter and d_*)
    //-----------------------------------------------------------------------------------

    mips32_1x4_irq_ctrl
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .NUM_CORES          ( NUM_CORES         ), // Number of cores
        .ADR_BITS           ( ADDR_BITS         ), // Address bus width in bits
        .DATA_BITS          ( DATA_BITS         ), // Data bus width in bits
        .CORE_RUN_RESET     ( 8'(CORE_RUN_RESET)  )) // CORE_RUN after reset
    u_irq_ctrl                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( clk               ), // [I][1]   System clock
        .i_rst_n            ( rst_n             ), // [I][1]   Reset active-low
        //-----------------------------------------//------------------------------------
        // AHB from the data arbiter               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_m_HSEL           ( w_arb_d_HSEL      ), // [I][1]   Slave select
        .i_m_HADDR          ( d_HADDR           ), // [I][A]   Address
        .i_m_HWRITE         ( d_HWRITE          ), // [I][1]   Write enable
        .i_m_HSIZE          ( d_HSIZE           ), // [I][3]   Transfer size
        .i_m_HTRANS         ( w_arb_d_HTRANS    ), // [I][2]   Transfer type
        .i_m_HWDATA         ( d_HWDATA          ), // [I][D]   Write data
        .o_m_HRDATA         ( w_arb_d_HRDATA    ), // [O][D]   Read data
        .o_m_HREADY         ( w_arb_d_HREADY    ), // [O][1]   Transfer ready
        //-----------------------------------------//------------------------------------
        // AHB to the external data port           // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_s_HSEL           ( d_HSEL            ), // [O][1]   Slave select
        .o_s_HTRANS         ( d_HTRANS          ), // [O][2]   Transfer type
        .i_s_HRDATA         ( d_HRDATA          ), // [I][D]   Read data
        .i_s_HREADY         ( d_HREADY          ), // [I][1]   Transfer ready
        //-----------------------------------------//------------------------------------
        // Interrupts                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_irq              ( hw_irq            ), // [I][6]   External interrupt lines
        .o_core_irq         ( w_core_irq        ), // [O][Nx6] Lines for each core
        //-----------------------------------------//------------------------------------
        // Run control                             // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_core_run         ( w_core_run        )); // [O][N]   Low holds that core in reset

endmodule : mips32_1x4
`default_nettype wire
