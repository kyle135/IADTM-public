//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2.sv
//  Module:      hit_sh2
//  Description:
//      Hitachi SH-2 (SH7604): the CPU core (hit_sh2_core) and its on-chip modules,
//      built up at Saturn Gate 2 (units/cpu/hit_sh2/doc/HIT_SH2_GATE2.md). So far: the
//      interrupt controller (hit_sh2_intc), the division unit (hit_sh2_divu), the
//      free-running timer (hit_sh2_frt), the watchdog timer (hit_sh2_wdt), the bus
//      state controller's registers (hit_sh2_bsc), SBYCR with the UBC and SCI stubs
//      (hit_sh2_stubs), the cache with CCR (hit_sh2_cache) and the DMA controller
//      (hit_sh2_dmac). With SCI = 1 the serial port is hit_sh2_sci in place of the
//      stub's SCI registers (the 32X links its two SH-2s by it; the Saturn wires none).
//
//      Internal bus: the CPU (its cache misses and uncached accesses, and its on-chip
//      register accesses) and the DMAC share it (HM 7.11.2). An access in progress
//      keeps it, a line fill for all four reads; the DMAC keeps it for a whole unit,
//      and in burst mode for the whole transfer. After a cycle-steal unit a waiting
//      CPU access goes first. Cache hits and the cache's own areas need no bus, so the
//      CPU runs on during DMA while it hits.
//
//      The core's on-chip register accesses (H'FFFFFE00-FFFFFFFF) come out on its
//      peripheral port; every module decodes its own addresses, drives 0 on the read
//      data when not addressed, and may hold ready low while it is busy.
//
//      External bus: one cycle at a time on the req/ready handshake used across the
//      Saturn core (hold req and the address, write and byte enables until ready;
//      read data valid with ready; ready may come in the clock req is raised, as a
//      cache hit does). The core's accesses pass through the cache, which decodes
//      A31-A29 (HM table 8.2); o_bus_burst marks the four longword reads of a line
//      fill. A26-A0 only.
//
//      Write buffer (WBUF = 1; HM 7.11.2): an external write, the CPU's or the DMAC's, ends
//      at once and goes out from a register. The next external access waits until it is
//      done, an on-chip one or a cache hit does not. So a program that must know that a
//      write has arrived reads the address back, as the HM says.
//
//      Clock: i_clk may run faster than the SH-2; i_ce marks the SH-2's clocks. Every
//      register moves only on i_ce, except the synchronous reset and o_retire's
//      one-clock pulse, and every input is sampled only on i_ce: the system holds
//      ready, read data and the vector until an i_ce clock takes them, and a pin
//      (NMI, FTI, DREQ) is seen as the chip sees it, once per SH-2 clock.
//
//      Interrupts: i_irl is the level on IRL3-IRL0 (0 = none). When the CPU takes an
//      external interrupt with ICR.VECMD = 1 it raises o_iack with the level; the
//      system answers with i_ivec_ready and the vector number on i_ivec.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter bit         MASTER = 1'b1,        // Reset as master (MD5 pin): 1 master
    parameter bit         SH1    = 1'b0,        // 1: SH-1 instruction set and timing
    parameter bit         SCI    = 1'b0,        // 1: the serial port (hit_sh2_sci); 0: its registers only
    parameter bit         FAST   = 1'b0,        // 1: shorter paths, not quite the SH7604's states (hit_sh2_core)
    parameter bit         DSHIFT = 1'b0,        // 1: SHAD and SHLD of the SH-3 too (hit_sh2_core)
    parameter bit         PAIR   = 1'b0,        // 1: a cache line comes in two reads of 8 bytes (hit_sh2_cache)
    parameter bit         DMAC   = 1'b1,        // 0: no DMA controller; its registers read 0 and ignore writes
    parameter bit         WBUF   = 1'b0         // 1: the bus state controller's write buffer, as in the SH7604
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // CPU clock enable (one per SH-2 clock)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // External bus                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_bus_req,            // Cycle request
    output logic [26:0]   o_bus_adr,            // Byte address, A26-A0
    output logic          o_bus_we,             // Write
    output logic [3:0]    o_bus_be,             // Byte enables, bit 3 = D31-D24
    output logic [31:0]   o_bus_wdat,           // Write data
    output logic          o_bus_burst,          // Part of a cache line fill
    input  wire           i_bus_ready,          // Cycle done
    input  wire  [31:0]   i_bus_rdat,           // Read data
    input  wire  [31:0]   i_bus_rdat_mate,      // With PAIR, in a line fill: the other word of its 8 bytes
    //------------------------------------------//---------------------------------------
    // Interrupts and pins                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_irl,                // Interrupt level on IRL3-0 (0 none)
    output logic          o_iack,               // External vector fetch request
    output logic [3:0]    o_iack_lvl,           // Level being acknowledged
    input  wire           i_ivec_ready,         // Vector valid
    input  wire  [7:0]    i_ivec,               // Vector number
    input  wire           i_nmi,                // NMI pin (edge set by ICR.NMIE)
    input  wire           i_fti,                // FRT input capture pin (MINIT/SINIT)
    input  wire  [1:0]    i_dreq,               // DMAC request pins DREQ1, DREQ0
    input  wire           i_rxd,                // SCI: RxD (with SCI = 1)
    input  wire           i_sck,                // SCI: SCK, as the pin reads
    output logic          o_txd,                // SCI: TxD (1 with SCI = 0)
    output logic          o_sck,                // SCI: SCK out
    output logic          o_sck_oe,             // SCI: SCK driven (0 with SCI = 0)
    //------------------------------------------//---------------------------------------
    // Debug                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_pc,                 // Program counter of the last executed
    output logic          o_retire              // One clock per executed instruction
);
    //-----------------------------------------------------------------------------------
    // Peripheral bus
    //-----------------------------------------------------------------------------------
    // The modules see pb_*; the core's port is cpb_*, the DMAC's dm_* (arbitrated)
    logic         pb_req, pb_we, pb_ready;
    logic [8:0]   pb_adr;
    logic [3:0]   pb_be;
    logic [31:0]  pb_wdat, pb_rdat;
    logic         cpb_req, cpb_we, cpb_ready;
    logic [8:0]   cpb_adr;
    logic [3:0]   cpb_be;
    logic [31:0]  cpb_wdat;
    logic [31:0]  intc_rdat, divu_rdat, frt_rdat, wdt_rdat, bsc_rdat, stub_rdat, ccr_rdat, sci_rdat;
    logic [31:0]  dmac_rdat;
    logic         divu_ready;

    assign pb_rdat  = intc_rdat | divu_rdat | frt_rdat | wdt_rdat | bsc_rdat | stub_rdat |
                      ccr_rdat | dmac_rdat | sci_rdat;

    // The core's bus port, before the cache; the cache's bus side, before the arbiter
    logic         c_req, c_we, c_ifetch, c_tas, c_ready;
    logic [31:0]  c_adr, c_wdat, c_rdat;
    logic         c_ahead, c_ahead_hit;
    logic [31:0]  c_ahead_rdat;
    logic [3:0]   c_be;
    logic         x_req, x_we, x_burst, x_more, x_ready;
    logic [26:0]  x_adr;
    logic [3:0]   x_be;
    logic [31:0]  x_wdat;

    // DMAC master port
    logic         dm_req, dm_onc, dm_we, dm_own, dm_yield, dm_ready, dmae, nmi_ev;
    logic [31:0]  dm_adr, dm_wdat, dm_rdat;
    logic [3:0]   dm_be;
    logic [1:0]   dei;
    /* verilator lint_off UNUSEDSIGNAL */      // the trace bench reads these
    logic         dm_busy, trd, trd_ch;
    logic [31:0]  trd_adr, trd_val;
    logic [1:0]   trd_sz;
    /* verilator lint_on UNUSEDSIGNAL */

    //-----------------------------------------------------------------------------------
    // Internal bus arbiter: the CPU or the DMAC
    //-----------------------------------------------------------------------------------
    logic         r_lock_cpu;                   // a CPU access (or line fill) in progress
    logic         r_yield;                      // a cycle-steal unit ended: CPU first
    wire          cpu_req   = x_req || cpb_req;
    wire          grant_dma = !r_lock_cpu && dm_own && !(r_yield && cpu_req);
    logic         bus_rdy;                      // the external access ends, for the one who asked
    wire          cpu_done  = !grant_dma && ((x_req && bus_rdy) || (cpb_req && pb_ready));
    wire          dm_done   = grant_dma && dm_req && (dm_onc ? pb_ready : bus_rdy);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_lock_cpu <= 1'b0;
            r_yield    <= 1'b0;
        end else if (i_ce) begin
            r_lock_cpu <= !grant_dma && cpu_req && (!cpu_done || (x_req && x_more));
            // Gone when the DMAC's access starts: a CPU request then waits for its end
            if (cpu_done || (grant_dma && dm_req)) r_yield <= 1'b0;
            if (dm_yield)            r_yield <= 1'b1;
        end
    end

    // External bus: what the CPU or the DMAC asks for
    logic         e_req, e_we, e_burst;
    logic [26:0]  e_adr;
    logic [3:0]   e_be;
    logic [31:0]  e_wdat;
    always_comb begin
        if (grant_dma) begin
            e_req   = dm_req && !dm_onc;
            e_adr   = dm_adr[26:0];
            e_we    = dm_we;
            e_be    = dm_be;
            e_wdat  = dm_wdat;
            e_burst = 1'b0;
        end else begin
            e_req   = x_req;
            e_adr   = x_adr;
            e_we    = x_we;
            e_be    = x_be;
            e_wdat  = x_wdat;
            e_burst = x_burst;
        end
    end
    assign x_ready = !grant_dma && bus_rdy;

    // The write buffer, or the pins
    generate if (WBUF) begin : g_wbuf
        logic         r_full;                   // a write is on its way
        logic [26:0]  r_adr;
        logic [3:0]   r_be;
        logic [31:0]  r_wdat;
        // A write may come in as the one before it ends
        assign bus_rdy = e_we ? !r_full || i_bus_ready : !r_full && i_bus_ready;
        always_ff @(posedge i_clk) begin
            if (!i_rst_n) r_full <= 1'b0;
            else if (i_ce) begin
                if (e_req && e_we && bus_rdy) begin
                    r_full <= 1'b1;
                    r_adr  <= e_adr; r_be <= e_be; r_wdat <= e_wdat;
                end else if (i_bus_ready) r_full <= 1'b0;
            end
        end
        assign o_bus_req   = r_full || (e_req && !e_we);
        assign o_bus_we    = r_full;
        assign o_bus_adr   = r_full ? r_adr : e_adr;
        assign o_bus_be    = r_full ? r_be  : e_be;
        assign o_bus_wdat  = r_wdat;
        assign o_bus_burst = !r_full && e_burst;
    end else begin : g_no_wbuf
        assign bus_rdy     = i_bus_ready;
        assign o_bus_req   = e_req;
        assign o_bus_we    = e_we;
        assign o_bus_adr   = e_adr;
        assign o_bus_be    = e_be;
        assign o_bus_wdat  = e_wdat;
        assign o_bus_burst = e_burst;
    end endgenerate

    // Peripheral bus. Its address, write, enables and data are picked by pb_dma, which is
    // grant_dma without x_req: the cache's hit decides x_req late, and it cannot matter
    // here. While the CPU asks for a register (cpb_req) the two are equal; while it
    // does not, they differ only when the CPU takes the external bus, and then pb_req
    // is 0. So the modules give read data (and the DIVU its ready) by address alone,
    // for a requester to take only with its request up; what has an effect (writes,
    // flags cleared by a read) needs pb_req.
    wire          pb_dma = !r_lock_cpu && dm_own && !(r_yield && cpb_req);
    assign        pb_req = grant_dma ? (dm_req && dm_onc) : cpb_req;
    always_comb begin
        if (pb_dma) begin
            pb_adr  = dm_adr[8:0];
            pb_we   = dm_we;
            pb_be   = dm_be;
            pb_wdat = dm_wdat;
        end else begin
            pb_adr  = cpb_adr;
            pb_we   = cpb_we;
            pb_be   = cpb_be;
            pb_wdat = cpb_wdat;
        end
    end
    assign cpb_ready = !pb_dma && pb_ready;      // read with cpb_req only
    assign dm_ready  = dm_done;
    assign dm_rdat   = dm_onc ? pb_rdat : i_bus_rdat;
    assign pb_ready = divu_ready;

`ifndef SYNTHESIS
    always_ff @(posedge i_clk)
        if (i_rst_n && (cpb_req || pb_req) && pb_dma != grant_dma)
            $fatal(1, "hit_sh2: the peripheral bus and the arbiter picked different masters");

    // Outside, a cycle's outputs hold until it is answered, whoever asks inside
    logic        r_wait;
    logic [64:0] r_held;
    wire  [64:0] w_held = {o_bus_adr, o_bus_we, o_bus_be, o_bus_burst, o_bus_wdat & {32{o_bus_we}}};
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) r_wait <= 1'b0;
        else if (i_ce) begin
            r_wait <= o_bus_req && !i_bus_ready;
            r_held <= w_held;
            if (r_wait && (!o_bus_req || w_held != r_held))
                $fatal(1, "hit_sh2: the outputs changed during a bus cycle: %b %h, was %h", o_bus_req, w_held, r_held);
        end
    end
`endif

    // Interrupts
    logic         nmie, vecmd, mreq;
    logic [3:0]   mlvl, msrc;
    logic [7:0]   mvec;
    logic [11:0]  mod_req;
    logic         divu_req, frt_ici, frt_oci, frt_ovi, wdt_iti, bsc_cmi;
    logic         sci_eri, sci_rxi, sci_txi, sci_tei;
    logic [6:0]   divu_vec;
    // by hit_sh2_intc's source number (SCI ERI, RXI, TXI, TEI: 0 with SCI = 0)
    assign mod_req = {frt_ovi, frt_oci, frt_ici, sci_tei, sci_txi, sci_rxi, sci_eri, bsc_cmi,
                      wdt_iti, dei, divu_req};

    //-----------------------------------------------------------------------------------
    // CPU core
    //-----------------------------------------------------------------------------------
    hit_sh2_core #(
        .SH1            ( SH1           ),
        .FAST           ( FAST          ),
        .DSHIFT         ( DSHIFT        )
    ) u_core (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .o_bus_req      ( c_req         ),
        .o_bus_adr      ( c_adr         ),
        .o_bus_we       ( c_we          ),
        .o_bus_be       ( c_be          ),
        .o_bus_wdat     ( c_wdat        ),
        .o_bus_ifetch   ( c_ifetch      ),
        .o_bus_tas      ( c_tas         ),
        .o_bus_ahead    ( c_ahead       ),
        .i_ahead_hit    ( c_ahead_hit   ),
        .i_ahead_rdat   ( c_ahead_rdat  ),
        .i_bus_ready    ( c_ready       ),
        .i_bus_rdat     ( c_rdat        ),
        .o_pb_req       ( cpb_req       ),
        .o_pb_adr       ( cpb_adr       ),
        .o_pb_we        ( cpb_we        ),
        .o_pb_be        ( cpb_be        ),
        .o_pb_wdat      ( cpb_wdat      ),
        .i_pb_ready     ( cpb_ready     ),
        .i_pb_rdat      ( pb_rdat       ),
        .i_nmie         ( nmie          ),
        .i_vecmd        ( vecmd         ),
        .i_mreq         ( mreq          ),
        .i_mlvl         ( mlvl          ),
        .i_mvec         ( mvec          ),
        .i_msrc         ( msrc          ),
        .i_dmae         ( dmae          ),
        .o_nmi_ev       ( nmi_ev        ),
        .i_irl          ( i_irl         ),
        .o_iack         ( o_iack        ),
        .o_iack_lvl     ( o_iack_lvl    ),
        .i_ivec_ready   ( i_ivec_ready  ),
        .i_ivec         ( i_ivec        ),
        .i_nmi          ( i_nmi         ),
        .o_pc           ( o_pc          ),
        .o_retire       ( o_retire      )
    );

    //-----------------------------------------------------------------------------------
    // Cache (the SH-1 has none)
    //-----------------------------------------------------------------------------------
    hit_sh2_cache #(
        .ENABLE         ( !SH1          ),
        .PAIR           ( PAIR          )
    ) u_cache (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .i_req          ( c_req         ),
        .i_adr          ( c_adr         ),
        .i_we           ( c_we          ),
        .i_be           ( c_be          ),
        .i_wdat         ( c_wdat        ),
        .i_ifetch       ( c_ifetch      ),
        .i_tas          ( c_tas         ),
        .i_ahead        ( c_ahead       ),
        .o_ahead_hit    ( c_ahead_hit   ),
        .o_ahead_rdat   ( c_ahead_rdat  ),
        .o_ready        ( c_ready       ),
        .o_rdat         ( c_rdat        ),
        .o_bus_req      ( x_req         ),
        .o_bus_adr      ( x_adr         ),
        .o_bus_we       ( x_we          ),
        .o_bus_be       ( x_be          ),
        .o_bus_wdat     ( x_wdat        ),
        .o_bus_burst    ( x_burst       ),
        .o_bus_more     ( x_more        ),
        .i_bus_ready    ( x_ready       ),
        .i_bus_rdat     ( i_bus_rdat    ),
        .i_bus_rdat_mate ( i_bus_rdat_mate ),
        .i_pb_req       ( pb_req        ),
        .i_pb_adr       ( pb_adr        ),
        .i_pb_we        ( pb_we         ),
        .i_pb_be        ( pb_be         ),
        .i_pb_wdat      ( pb_wdat       ),
        .o_pb_rdat      ( ccr_rdat      )
    );

    //-----------------------------------------------------------------------------------
    // DMA controller
    //-----------------------------------------------------------------------------------
    if (DMAC) begin : g_dmac
        hit_sh2_dmac u_dmac (
            .i_clk          ( i_clk         ),
            .i_ce           ( i_ce          ),
            .i_rst_n        ( i_rst_n       ),
            .i_pb_req       ( pb_req        ),
            .i_pb_adr       ( pb_adr        ),
            .i_pb_we        ( pb_we         ),
            .i_pb_be        ( pb_be         ),
            .i_pb_wdat      ( pb_wdat       ),
            .o_pb_rdat      ( dmac_rdat     ),
            .o_req          ( dm_req        ),
            .o_adr          ( dm_adr        ),
            .o_onc          ( dm_onc        ),
            .o_we           ( dm_we         ),
            .o_be           ( dm_be         ),
            .o_wdat         ( dm_wdat       ),
            .o_own          ( dm_own        ),
            .o_yield        ( dm_yield      ),
            .i_ready        ( dm_ready      ),
            .i_rdat         ( dm_rdat       ),
            .i_dreq         ( i_dreq        ),
            .i_sci_rxi      ( sci_rxi       ),
            .i_sci_txi      ( sci_txi       ),
            .i_nmi_ev       ( nmi_ev        ),
            .o_dei          ( dei           ),
            .o_dmae         ( dmae          ),
            .o_busy         ( dm_busy       ),
            .o_trd          ( trd           ),
            .o_trd_ch       ( trd_ch        ),
            .o_trd_adr      ( trd_adr       ),
            .o_trd_sz       ( trd_sz        ),
            .o_trd_val      ( trd_val       )
        );
    end else begin : g_no_dmac
        assign dmac_rdat = 32'h0;
        assign {dm_req, dm_onc, dm_we, dm_own, dm_yield, dmae, dm_busy, trd, trd_ch} = 9'h0;
        assign {dm_adr, dm_wdat, trd_adr, trd_val} = 128'h0;
        assign dm_be  = 4'h0;
        assign dei    = 2'b00;
        assign trd_sz = 2'd0;
        wire unused_dmac = &{1'b0, i_dreq, nmi_ev, dm_ready, dm_rdat};
    end

    //-----------------------------------------------------------------------------------
    // Interrupt controller
    //-----------------------------------------------------------------------------------
    hit_sh2_intc u_intc (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .i_pb_req       ( pb_req        ),
        .i_pb_adr       ( pb_adr        ),
        .i_pb_we        ( pb_we         ),
        .i_pb_be        ( pb_be         ),
        .i_pb_wdat      ( pb_wdat       ),
        .o_pb_rdat      ( intc_rdat     ),
        .i_nmi          ( i_nmi         ),
        .o_nmie         ( nmie          ),
        .o_vecmd        ( vecmd         ),
        .i_req          ( mod_req       ),
        .i_vec_divu     ( divu_vec      ),
        .o_mreq         ( mreq          ),
        .o_mlvl         ( mlvl          ),
        .o_mvec         ( mvec          ),
        .o_msrc         ( msrc          )
    );

    //-----------------------------------------------------------------------------------
    // Division unit
    //-----------------------------------------------------------------------------------
    hit_sh2_divu u_divu (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .i_pb_req       ( pb_req        ),
        .i_pb_adr       ( pb_adr        ),
        .i_pb_we        ( pb_we         ),
        .i_pb_be        ( pb_be         ),
        .i_pb_wdat      ( pb_wdat       ),
        .o_pb_rdat      ( divu_rdat     ),
        .o_pb_ready     ( divu_ready    ),
        .o_req          ( divu_req      ),
        .o_vec          ( divu_vec      )
    );

    //-----------------------------------------------------------------------------------
    // Free-running timer, watchdog timer, bus state controller, stubs
    //-----------------------------------------------------------------------------------
    hit_sh2_frt u_frt (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .i_pb_req       ( pb_req        ),
        .i_pb_adr       ( pb_adr        ),
        .i_pb_we        ( pb_we         ),
        .i_pb_be        ( pb_be         ),
        .i_pb_wdat      ( pb_wdat       ),
        .o_pb_rdat      ( frt_rdat      ),
        .i_fti          ( i_fti         ),
        .o_ici          ( frt_ici       ),
        .o_oci          ( frt_oci       ),
        .o_ovi          ( frt_ovi       )
    );

    hit_sh2_wdt u_wdt (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .i_pb_req       ( pb_req        ),
        .i_pb_adr       ( pb_adr        ),
        .i_pb_we        ( pb_we         ),
        .i_pb_be        ( pb_be         ),
        .i_pb_wdat      ( pb_wdat       ),
        .o_pb_rdat      ( wdt_rdat      ),
        .o_iti          ( wdt_iti       )
    );

    hit_sh2_bsc #(
        .MASTER         ( MASTER        )
    ) u_bsc (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .i_pb_req       ( pb_req        ),
        .i_pb_adr       ( pb_adr        ),
        .i_pb_we        ( pb_we         ),
        .i_pb_be        ( pb_be         ),
        .i_pb_wdat      ( pb_wdat       ),
        .o_pb_rdat      ( bsc_rdat      ),
        .o_cmi          ( bsc_cmi       )
    );

    hit_sh2_stubs #( .SCI_REGS ( !SCI ) ) u_stubs (
        .i_clk          ( i_clk         ),
        .i_ce           ( i_ce          ),
        .i_rst_n        ( i_rst_n       ),
        .i_pb_req       ( pb_req        ),
        .i_pb_adr       ( pb_adr        ),
        .i_pb_we        ( pb_we         ),
        .i_pb_be        ( pb_be         ),
        .i_pb_wdat      ( pb_wdat       ),
        .o_pb_rdat      ( stub_rdat     )
    );

    // Serial communication interface: the module, or (SCI = 0) the stub's registers alone
    if (SCI) begin : g_sci
        hit_sh2_sci u_sci (
            .i_clk          ( i_clk         ),
            .i_ce           ( i_ce          ),
            .i_rst_n        ( i_rst_n       ),
            .i_pb_req       ( pb_req        ),
            .i_pb_adr       ( pb_adr        ),
            .i_pb_we        ( pb_we         ),
            .i_pb_be        ( pb_be         ),
            .i_pb_wdat      ( pb_wdat       ),
            .i_pb_dma       ( grant_dma     ),
            .o_pb_rdat      ( sci_rdat      ),
            .i_rxd          ( i_rxd         ),
            .i_sck          ( i_sck         ),
            .o_txd          ( o_txd         ),
            .o_sck          ( o_sck         ),
            .o_sck_oe       ( o_sck_oe      ),
            .o_eri          ( sci_eri       ),
            .o_rxi          ( sci_rxi       ),
            .o_txi          ( sci_txi       ),
            .o_tei          ( sci_tei       )
        );
    end else begin : g_no_sci
        assign sci_rdat = 32'h0;
        assign {sci_eri, sci_rxi, sci_txi, sci_tei} = 4'h0;
        assign o_txd    = 1'b1;
        assign o_sck    = 1'b1;
        assign o_sck_oe = 1'b0;
        wire unused_sci = &{1'b0, i_rxd, i_sck};
    end

    wire unused = &{1'b0, dm_adr[31:27]};
endmodule
`default_nettype wire
