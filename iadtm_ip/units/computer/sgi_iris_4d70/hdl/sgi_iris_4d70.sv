//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_iris_4d70.sv
//  Module:      sgi_iris_4d70
//  Description:
//      The SGI Professional IRIS 4D/70's IP4 CPU board (FEAT-088, Gate 6): mips32_1 as an
//      R2000 with an R2010 FPA, 64 KB and 32 KB caches, the local I/O registers, NVRAM and
//      clock, three DUARTs, the 8254 timer, the WD33C93 with emulated disks, memory with
//      byte parity, and VME space with no cards. The SAA1099 sound chip is only a write
//      port (o_snd_*).
//
//      Everything runs on i_clk. The 3.6864 MHz crystal of the DUARTs and the timer and the
//      clock chip's 100 Hz are clock enables made from CLK_HZ.
//
//      The board reset (CPU config bit 9, SIN, which the PROM writes once after power-on)
//      waits for the bus to finish its transfer, then resets the CPU, the timer, the CPU
//      config and the interrupt latches. Memory, caches, NVRAM, SCSI and DUARTs keep their
//      state, as in the reference model, tools/ip4sim.py.
//
//      The board's top level brings the memory (36-bit words: see ip4_mem), the PROM, and
//      the disks' block port (see ip4_scsi_disk).
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module sgi_iris_4d70
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int           CLK_HZ     = 25_000_000, // i_clk's frequency, above 7.4 MHz
    parameter int           RAM_BYTES  = 8 << 20,    // RAM size, a power of two up to 128 MB
    parameter logic [255:0] SYSID_PROM = '0,    // SYSTEM ID PROM, bit n = byte n/8 bit n%8
    parameter logic [255:0] ID_PROM    = '0,    // ID PROM, byte k in bits [255-8k -: 8]
    parameter               NVRAM_FILE = "",    // $readmemh image of the NVRAM, or none (zeros)
    parameter int           MA         = $clog2(RAM_BYTES) // RAM byte address width
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Power-on reset, active low, synchronous
    //------------------------------------------//---------------------------------------
    // Board inputs                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [15:0]   i_switches,           // Front panel switches
    input  wire           i_acfail_n,           // VME ACFAIL
    output logic [5:0]    o_leds,               // CPU config bits 5-0
    //------------------------------------------//---------------------------------------
    // Serial: channel 2d is DUART d's A,       // Descriptions
    // 2d+1 its B. The console is channel 2     //
    //------------------------------------------//---------------------------------------
    input  wire  [5:0]    i_rxd,
    output logic [5:0]    o_txd,
    /* verilator lint_off UNUSEDSIGNAL */       // IP5 and IP6 of DUARTs 1 and 2: see u_duart
    input  wire  [20:0]   i_duart_ip,           // DUART d's input port, bits 7d+6:7d
    /* verilator lint_on UNUSEDSIGNAL */
    output logic [23:0]   o_duart_op,           // DUART d's output port, bits 8d+7:8d
    //------------------------------------------//---------------------------------------
    // Sound (SAA1099)                          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_snd_wr,             // A write (one clock)
    output logic          o_snd_a0,             // 0 data, 1 control
    output logic [7:0]    o_snd_dat,
    //------------------------------------------//---------------------------------------
    // PROM                                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_rom_req,            // Held until i_rom_ack
    output logic [17:2]   o_rom_adr,
    input  wire           i_rom_ack,
    input  wire  [31:0]   i_rom_dat,
    //------------------------------------------//---------------------------------------
    // Memory (see ip4_mem)                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,
    output logic          o_mem_we,
    output logic [MA-1:2] o_mem_adr,
    output logic [3:0]    o_mem_be,
    output logic [31:0]   o_mem_wdat,
    output logic [3:0]    o_mem_wbad,
    input  wire           i_mem_ack,
    input  wire  [31:0]   i_mem_rdat,
    input  wire  [3:0]    i_mem_rbad,
    //------------------------------------------//---------------------------------------
    // Disks (see ip4_scsi)                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]    i_present,
    input  wire  [7:0]    i_cdrom,
    input  wire  [255:0]  i_blocks,
    output logic          o_blk_req,
    output logic          o_blk_we,
    output logic [2:0]    o_blk_id,
    output logic [31:0]   o_blk_lba,
    input  wire           i_blk_ack,
    input  wire           i_blk_rvalid,
    input  wire  [7:0]    i_blk_rdata,
    output logic          o_blk_rready,
    output logic          o_blk_wvalid,
    output logic [7:0]    o_blk_wdata,
    input  wire           i_blk_wready
);

    //-----------------------------------------------------------------------------------
    // Clock enables: 3.6864 MHz (with a clock's jitter) and 100 Hz
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] X1_HZ   = 32'd3_686_400;
    localparam logic [31:0] CLK_F   = CLK_HZ;
    localparam logic [31:0] TICK_N  = CLK_HZ / 100;
    logic [31:0] r_x1_acc, r_tick_cnt;
    logic        r_x1_en, r_tick;

    always_ff @(posedge i_clk) begin : p_enables
        if (!i_rst_n) begin
            r_x1_acc   <= '0;
            r_x1_en    <= 1'b0;
            r_tick_cnt <= '0;
            r_tick     <= 1'b0;
        end else begin
            r_x1_en    <= (r_x1_acc + X1_HZ >= CLK_F);
            r_x1_acc   <= (r_x1_acc + X1_HZ >= CLK_F) ? r_x1_acc + X1_HZ - CLK_F : r_x1_acc + X1_HZ;
            r_tick     <= (r_tick_cnt == TICK_N - 32'd1);
            r_tick_cnt <= (r_tick_cnt == TICK_N - 32'd1) ? 32'd0 : r_tick_cnt + 32'd1;
        end
    end : p_enables

    //-----------------------------------------------------------------------------------
    // The board reset: stop the bus, wait until it is idle, hold the reset 16 clocks
    //-----------------------------------------------------------------------------------
    logic       w_sysreset, w_bus_idle;
    logic       r_halt;
    logic [3:0] r_rst_cnt;
    logic       r_brd_rst_n;
    /* verilator lint_off SYNCASYNCNET */       // mips32_1 uses its reset both ways inside
    logic       r_cpu_rst_n;                    // The same for the CPU and caches: a flop of its own
    /* verilator lint_on SYNCASYNCNET */

    always_ff @(posedge i_clk) begin : p_board_reset
        if (!i_rst_n) begin
            r_halt      <= 1'b1;
            r_rst_cnt   <= 4'd0;
            r_brd_rst_n <= 1'b0;
        end else if (!r_brd_rst_n) begin
            r_rst_cnt <= r_rst_cnt + 4'd1;
            if (r_rst_cnt == 4'd15) begin
                r_halt      <= 1'b0;
                r_brd_rst_n <= 1'b1;
            end
        end else begin
            if (w_sysreset) r_halt <= 1'b1;
            if (r_halt && w_bus_idle) r_brd_rst_n <= 1'b0;
        end
    end : p_board_reset

    always_ff @(posedge i_clk) r_cpu_rst_n <= i_rst_n && r_brd_rst_n;

    //-----------------------------------------------------------------------------------
    // CPU and caches
    //-----------------------------------------------------------------------------------
    logic         w_ci_hsel, w_ci_hready, w_ci_hresp;
    logic [1:0]   w_ci_htrans;
    logic [3:0]   w_ci_hprot;
    logic [31:0]  w_ci_haddr, w_ci_hrdata;
    logic         w_cd_hsel, w_cd_hwrite, w_cd_hready, w_cd_hresp;
    logic [1:0]   w_cd_htrans;
    logic [2:0]   w_cd_hsize;
    logic [3:0]   w_cd_hprot, w_cd_hwstrb;
    logic [31:0]  w_cd_haddr, w_cd_hwdata, w_cd_hrdata;
    logic         w_iline_req, w_iline_cacheable, w_iline_hit;
    logic [31:0]  w_iline_addr;
    logic [127:0] w_iline_data;
    logic         w_isolate, w_swap, w_pz, w_cm_we, w_cm, w_perr;
    logic         w_mi_hsel, w_mi_hready, w_mi_hresp;
    logic [1:0]   w_mi_htrans;
    logic [31:0]  w_mi_haddr, w_mi_hrdata;
    logic         w_md_hsel, w_md_hwrite, w_md_hready, w_md_hresp;
    logic [1:0]   w_md_htrans;
    logic [2:0]   w_md_hsize;
    logic [3:0]   w_md_hwstrb;
    logic [31:0]  w_md_haddr, w_md_hwdata, w_md_hrdata;
    logic [5:0]   w_hw_irq;

    /* verilator lint_off PINCONNECTEMPTY */
    mips32_1 #(
        .R3000A       ( 1'b1          ),
        .R3000A_PRID  ( 32'h0000_0100 ),        // R2000, as the reference model
        .TLB_ENABLE   ( 1'b1          ),
        .FPU_ENABLE   ( 1'b1          ),
        .FPA_R2010    ( 1'b1          ),
        .FP_CMP_STAGE ( 1'b1          ),
        .BC0_ENABLE   ( 1'b1          ),        // CpCond0: write buffer empty
        .BIG_ENDIAN   ( 1'b1          ),
        .LINE_PORT    ( 1'b1          ),
        .WRITE_STROBES( 1'b1          ),
        .R3K_CACHES   ( 1'b1          )
    ) u_cpu (
        .i_clk(i_clk), .i_rst_n(r_cpu_rst_n), .ll_invalidate(1'b0),
        .i_HSEL(w_ci_hsel), .i_HWRITE(), .i_HTRANS(w_ci_htrans), .i_HSIZE(), .i_HPROT(w_ci_hprot),
        .i_HADDR(w_ci_haddr), .i_HWDATA(), .i_HRDATA(w_ci_hrdata), .i_HREADY(w_ci_hready), .i_HRESP(w_ci_hresp),
        .d_HSEL(w_cd_hsel), .d_HWRITE(w_cd_hwrite), .d_HTRANS(w_cd_htrans), .d_HSIZE(w_cd_hsize),
        .d_HPROT(w_cd_hprot), .d_HADDR(w_cd_haddr), .d_HWDATA(w_cd_hwdata), .d_HWSTRB(w_cd_hwstrb),
        .d_HRDATA(w_cd_hrdata), .d_HREADY(w_cd_hready), .d_HRESP(w_cd_hresp),
        .hw_irq(w_hw_irq), .perf_ext(4'd0), .nmi(1'b0), .soft_reset(1'b0), .dint(1'b0), .eic_ss(4'd0),
        .eic_local(), .eic_ack(), .o_store_pending(), .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(w_iline_req), .o_iline_addr(w_iline_addr), .o_iline_cacheable(w_iline_cacheable),
        .i_iline_hit(w_iline_hit), .i_iline_data(w_iline_data),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(), .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'd0),
        .o_cop2_cmd(), .o_cop2_cmd_valid(), .i_cop2_busy(1'b0), .i_cop2_cond(8'd0),
        .o_isc_store(), .o_isc_addr(),
        .o_cache_isolate(w_isolate), .o_cache_swap(w_swap), .o_cache_pz(w_pz),
        .i_cache_cm_we(w_cm_we), .i_cache_cm(w_cm), .i_cache_perr(w_perr), .o_sleep(),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0),
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    r3000_caches #(.ICACHE_KB(64), .DCACHE_KB(32), .R2000(1'b1), .ISOLATE_UNCACHED(1'b1)) u_caches (
        .i_clk(i_clk), .i_rst_n(r_cpu_rst_n),
        .i_isolate(w_isolate), .i_swap(w_swap), .i_pz(w_pz), .o_cm_we(w_cm_we), .o_cm(w_cm), .o_perr(w_perr),
        .i_iline_req(w_iline_req), .i_iline_addr(w_iline_addr), .i_iline_cacheable(w_iline_cacheable),
        .o_iline_hit(w_iline_hit), .o_iline_data(w_iline_data),
        .i_i_hsel(w_ci_hsel), .i_i_htrans(w_ci_htrans), .i_i_hprot(w_ci_hprot), .i_i_haddr(w_ci_haddr),
        .o_i_hrdata(w_ci_hrdata), .o_i_hready(w_ci_hready), .o_i_hresp(w_ci_hresp),
        .i_d_hsel(w_cd_hsel), .i_d_hwrite(w_cd_hwrite), .i_d_htrans(w_cd_htrans), .i_d_hsize(w_cd_hsize),
        .i_d_hprot(w_cd_hprot), .i_d_haddr(w_cd_haddr), .i_d_hwdata(w_cd_hwdata), .i_d_hwstrb(w_cd_hwstrb),
        .o_d_hrdata(w_cd_hrdata), .o_d_hready(w_cd_hready), .o_d_hresp(w_cd_hresp),
        .o_mi_hsel(w_mi_hsel), .o_mi_htrans(w_mi_htrans), .o_mi_hsize(), .o_mi_hprot(), .o_mi_haddr(w_mi_haddr),
        .i_mi_hrdata(w_mi_hrdata), .i_mi_hready(w_mi_hready), .i_mi_hresp(w_mi_hresp),
        .o_md_hsel(w_md_hsel), .o_md_hwrite(w_md_hwrite), .o_md_htrans(w_md_htrans), .o_md_hsize(w_md_hsize),
        .o_md_hprot(), .o_md_haddr(w_md_haddr), .o_md_hwdata(w_md_hwdata), .o_md_hwstrb(w_md_hwstrb),
        .i_md_hrdata(w_md_hrdata), .i_md_hready(w_md_hready), .i_md_hresp(w_md_hresp));
    /* verilator lint_on PINCONNECTEMPTY */

    //-----------------------------------------------------------------------------------
    // Bus
    //-----------------------------------------------------------------------------------
    logic         w_mem_hsel, w_vme_hsel, w_lio_hsel, w_hwrite, w_hready;
    logic [31:0]  w_haddr;
    logic [1:0]   w_htrans;
    logic [2:0]   w_hsize;
    logic [31:0]  w_mem_hrdata, w_vme_hrdata, w_lio_hrdata;
    logic         w_mem_hrdy, w_vme_hrdy, w_lio_hrdy;
    logic         w_mem_herr, w_vme_herr, w_lio_herr;

    ip4_bus u_bus (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_halt(r_halt), .o_idle(w_bus_idle),
        .i_i_hsel(w_mi_hsel), .i_i_htrans(w_mi_htrans), .i_i_haddr(w_mi_haddr),
        .o_i_hrdata(w_mi_hrdata), .o_i_hready(w_mi_hready), .o_i_hresp(w_mi_hresp),
        .i_d_hsel(w_md_hsel), .i_d_hwrite(w_md_hwrite), .i_d_htrans(w_md_htrans), .i_d_hsize(w_md_hsize),
        .i_d_haddr(w_md_haddr), .o_d_hrdata(w_md_hrdata), .o_d_hready(w_md_hready), .o_d_hresp(w_md_hresp),
        .o_mem_hsel(w_mem_hsel), .o_vme_hsel(w_vme_hsel), .o_lio_hsel(w_lio_hsel),
        .o_haddr(w_haddr), .o_htrans(w_htrans), .o_hwrite(w_hwrite), .o_hsize(w_hsize), .o_hready(w_hready),
        .i_mem_hrdata(w_mem_hrdata), .i_mem_hreadyout(w_mem_hrdy), .i_mem_hresp(w_mem_herr),
        .i_vme_hrdata(w_vme_hrdata), .i_vme_hreadyout(w_vme_hrdy), .i_vme_hresp(w_vme_herr),
        .i_lio_hrdata(w_lio_hrdata), .i_lio_hreadyout(w_lio_hrdy), .i_lio_hresp(w_lio_herr));

    //-----------------------------------------------------------------------------------
    // Memory, VME space and the DMA port they share with the SCSI
    //-----------------------------------------------------------------------------------
    /* verilator lint_off UNUSEDSIGNAL */
    logic [15:0]  w_cpucfg;                     // Bits 6, 7, 12 and 14 go nowhere yet
    /* verilator lint_on UNUSEDSIGNAL */
    logic         w_par_err;
    logic [7:0]   w_par_bits;
    logic [31:0]  w_par_adr;
    logic         w_mail;
    logic         w_vme_err;                    // A VME write that nothing answered
    logic [31:0]  w_vme_err_adr;
    logic         w_sdma_req, w_sdma_we, w_sdma_ack;
    logic [27:0]  w_sdma_adr;
    logic [7:0]   w_sdma_wdat, w_sdma_rdat;
    logic         w_dma_req, w_dma_we, w_dma_ack;
    logic [27:0]  w_dma_adr;
    logic [7:0]   w_dma_wdat, w_dma_rdat;

    ip4_mem #(.RAM_BYTES(RAM_BYTES)) u_mem (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_HSEL(w_mem_hsel), .i_HADDR(w_haddr), .i_HTRANS(w_htrans), .i_HWRITE(w_hwrite), .i_HSIZE(w_hsize),
        .i_HWDATA(w_md_hwdata), .i_HWSTRB(w_md_hwstrb), .i_HREADY(w_hready),
        .o_HRDATA(w_mem_hrdata), .o_HREADYOUT(w_mem_hrdy), .o_HRESP(w_mem_herr),
        .i_cfg_bad(w_cpucfg[13]), .i_cfg_rpar(w_cpucfg[10]),
        .o_par_err(w_par_err), .o_par_bits(w_par_bits), .o_par_adr(w_par_adr),
        .i_dma_req(w_dma_req), .i_dma_we(w_dma_we), .i_dma_adr(w_dma_adr), .i_dma_wdat(w_dma_wdat),
        .o_dma_ack(w_dma_ack), .o_dma_rdat(w_dma_rdat),
        .o_mem_req(o_mem_req), .o_mem_we(o_mem_we), .o_mem_adr(o_mem_adr), .o_mem_be(o_mem_be),
        .o_mem_wdat(o_mem_wdat), .o_mem_wbad(o_mem_wbad),
        .i_mem_ack(i_mem_ack), .i_mem_rdat(i_mem_rdat), .i_mem_rbad(i_mem_rbad));

    ip4_vme #(.RAM_BYTES(RAM_BYTES)) u_vme (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_HSEL(w_vme_hsel), .i_HADDR(w_haddr), .i_HTRANS(w_htrans), .i_HWRITE(w_hwrite), .i_HSIZE(w_hsize),
        .i_HWDATA(w_md_hwdata), .i_HWSTRB(w_md_hwstrb), .i_HREADY(w_hready),
        .o_HRDATA(w_vme_hrdata), .o_HREADYOUT(w_vme_hrdy), .o_HRESP(w_vme_herr),
        .i_cfg_sla(w_cpucfg[11]), .o_mail(w_mail), .o_err(w_vme_err), .o_err_adr(w_vme_err_adr),
        .i_scsi_req(w_sdma_req), .i_scsi_we(w_sdma_we), .i_scsi_adr(w_sdma_adr), .i_scsi_wdat(w_sdma_wdat),
        .o_scsi_ack(w_sdma_ack), .o_scsi_rdat(w_sdma_rdat),
        .o_dma_req(w_dma_req), .o_dma_we(w_dma_we), .o_dma_adr(w_dma_adr), .o_dma_wdat(w_dma_wdat),
        .i_dma_ack(w_dma_ack), .i_dma_rdat(w_dma_rdat));

    //-----------------------------------------------------------------------------------
    // Local bus and its blocks
    //-----------------------------------------------------------------------------------
    logic [21:2]  w_adr;
    logic [3:0]   w_be;
    logic [31:0]  w_wdat;
    logic         w_lio_wr, w_lio_rd, w_nv_wr, w_nv_rd, w_pit_wr, w_pit_rd;
    logic [2:0]   w_duart_wr, w_duart_rd, w_duart_irq_n;
    logic [31:0]  w_lio_rdat, w_scsi_rdat, w_nv_rdat;
    logic [7:0]   w_pit_rdat;
    logic [23:0]  w_duart_rdat;
    logic         w_scsi_rst, w_scsi_irq;
    logic [2:0]   w_pit_out;
    logic         r_pit_out2;

    ip4_lbus u_lbus (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_HSEL(w_lio_hsel), .i_HADDR(w_haddr), .i_HTRANS(w_htrans), .i_HWRITE(w_hwrite), .i_HSIZE(w_hsize),
        .i_HWDATA(w_md_hwdata), .i_HWSTRB(w_md_hwstrb), .i_HREADY(w_hready),
        .o_HRDATA(w_lio_hrdata), .o_HREADYOUT(w_lio_hrdy), .o_HRESP(w_lio_herr),
        .o_adr(w_adr), .o_be(w_be), .o_wdat(w_wdat),
        .o_lio_wr(w_lio_wr), .o_lio_rd(w_lio_rd), .i_lio_rdat(w_lio_rdat), .i_scsi_rdat(w_scsi_rdat),
        .o_nv_wr(w_nv_wr), .o_nv_rd(w_nv_rd), .i_nv_rdat(w_nv_rdat),
        .o_pit_wr(w_pit_wr), .o_pit_rd(w_pit_rd), .i_pit_rdat(w_pit_rdat),
        .o_duart_wr(w_duart_wr), .o_duart_rd(w_duart_rd), .i_duart_rdat(w_duart_rdat),
        .o_snd_wr(o_snd_wr),
        .o_rom_req(o_rom_req), .o_rom_adr(o_rom_adr), .i_rom_ack(i_rom_ack), .i_rom_dat(i_rom_dat));

    assign o_snd_a0  = w_adr[4];
    assign o_snd_dat = w_wdat[31:24];
    assign o_leds    = w_cpucfg[5:0];

    ip4_lio #(.SYSID_PROM(SYSID_PROM), .ID_PROM(ID_PROM)) u_lio (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_soft_rst(!r_brd_rst_n),
        .i_wr(w_lio_wr), .i_rd(w_lio_rd), .i_adr(w_adr), .i_be(w_be), .i_wdat(w_wdat), .o_rdat(w_lio_rdat),
        .i_duart_irq_n(w_duart_irq_n), .i_scsi_irq(w_scsi_irq), .i_mail(w_mail), .i_acfail_n(i_acfail_n),
        .i_timer_out(w_pit_out[1:0]),
        .i_par_err(w_par_err), .i_par_bits(w_par_bits), .i_par_adr(w_par_adr),
        .i_err(w_vme_err), .i_err_adr(w_vme_err_adr),
        .i_no_fpu(1'b0), .i_switches(i_switches),
        .o_hw_irq(w_hw_irq), .o_cpucfg(w_cpucfg), .o_sysreset(w_sysreset), .o_scsi_rst(w_scsi_rst));

    ip4_nvram #(.INIT_FILE(NVRAM_FILE)) u_nvram (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_tick_100hz(r_tick),
        .i_wr(w_nv_wr), .i_rd(w_nv_rd), .i_adr(w_adr[12:2]), .i_be(w_be), .i_wdat(w_wdat), .o_rdat(w_nv_rdat));

    /* verilator lint_off PINCONNECTEMPTY */
    ip4_scsi u_scsi (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_scsi_rst(w_scsi_rst),
        .i_wr(w_lio_wr), .i_rd(w_lio_rd), .i_adr(w_adr), .i_be(w_be), .i_wdat(w_wdat), .o_rdat(w_scsi_rdat),
        .o_irq(w_scsi_irq), .o_busy(), .o_disk_busy(),
        .o_dma_req(w_sdma_req), .o_dma_we(w_sdma_we), .o_dma_adr(w_sdma_adr), .o_dma_wdat(w_sdma_wdat),
        .i_dma_ack(w_sdma_ack), .i_dma_rdat(w_sdma_rdat),
        .i_present(i_present), .i_cdrom(i_cdrom), .i_blocks(i_blocks),
        .o_blk_req(o_blk_req), .o_blk_we(o_blk_we), .o_blk_id(o_blk_id), .o_blk_lba(o_blk_lba),
        .i_blk_ack(i_blk_ack), .i_blk_rvalid(i_blk_rvalid), .i_blk_rdata(i_blk_rdata), .o_blk_rready(o_blk_rready),
        .o_blk_wvalid(o_blk_wvalid), .o_blk_wdata(o_blk_wdata), .i_blk_wready(i_blk_wready));
    /* verilator lint_on PINCONNECTEMPTY */

    // Counter 2 divides the crystal and clocks counters 0 and 1
    always_ff @(posedge i_clk) r_pit_out2 <= w_pit_out[2];
    wire w_pit_fall = r_pit_out2 && !w_pit_out[2];

    i8254 u_timer (
        .i_clk(i_clk), .i_rst_n(r_brd_rst_n),
        .i_wr(w_pit_wr), .i_rd(w_pit_rd), .i_adr(w_adr[3:2]), .i_wdat(w_wdat[31:24]), .o_rdat(w_pit_rdat),
        .i_clk_en({r_x1_en, w_pit_fall, w_pit_fall}), .i_gate(3'b111), .o_out(w_pit_out));

    // On DUARTs 1 and 2, OP3 is wired back to IP5 and IP6: channel B's clocks
    genvar d;
    generate for (d = 0; d < 3; d = d + 1) begin : g_duart
        wire [1:0] w_ip65 = (d == 0) ? i_duart_ip[7*d+5 +: 2] : {2{o_duart_op[8*d+3]}};
        scn2681 u_duart (
            .i_clk(i_clk), .i_rst_n(i_rst_n), .i_x1_en(r_x1_en),
            .i_wr(w_duart_wr[d]), .i_rd(w_duart_rd[d]), .i_adr(w_adr[7:4]), .i_wdat(w_wdat[31:24]),
            .o_rdat(w_duart_rdat[8*d +: 8]), .o_irq_n(w_duart_irq_n[d]),
            .i_rxd_a(i_rxd[2*d]), .o_txd_a(o_txd[2*d]), .i_rxd_b(i_rxd[2*d+1]), .o_txd_b(o_txd[2*d+1]),
            .i_ip({w_ip65, i_duart_ip[7*d +: 5]}), .o_op(o_duart_op[8*d +: 8]));
    end endgenerate

endmodule : sgi_iris_4d70
`default_nettype wire
