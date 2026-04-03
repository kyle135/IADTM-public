`timescale 1ns / 1ps
//============================================================================
// HVS HYVISION PCIE-OPT01 REV F — XC7K70TFBG676
// Quad-Core MIPS32 SoC
//
// Architecture:
//   4x mips32_1 cores, each with:
//     - AHB-Lite instruction port → per-core L1 I-cache → shared I-bus arbiter
//     - AHB-Lite data port → shared D-bus arbiter
//   PCIe Gen2 x4 endpoint → TLP-to-AHB bridge → D-bus arbiter (5th master)
//   D-bus arbiter (5 masters) → AHB address decoder → boot ROM / peripherals / DDR2
//   I-bus arbiter (4 masters) → DDR2 (I-cache miss path)
//   Both arbiters share the DDR2 via the AHB-to-MIG bridge
//   SFP optical (gtwizard_0_exdes) — standalone CPRI test
//
// Memory map:
//   0x0000_0000 .. 0x0000_FFFF  Boot ROM (64 KB BRAM)
//   0x1000_0000 .. 0x1000_FFFF  Peripherals (UART, timer, mailbox)
//   0x8000_0000 .. 0x8FFF_FFFF  DDR2 256 MB (shared, all cores + PCIe)
//
// Resource budget (estimated):
//   4x mips32_1     ~24,000 LUTs    0 BRAM
//   4x L1 I-cache   ~800 LUTs       8 BRAM
//   Arbiters+decode ~1,200 LUTs     0 BRAM
//   AHB-to-MIG      ~600 LUTs       1 BRAM
//   PCIe TLP bridge ~2,000 LUTs     2 BRAM
//   MIG controller  ~3,000 LUTs     5 BRAM
//   Boot ROM + UART ~500 LUTs       4 BRAM
//   Total           ~32,000 LUTs   20 BRAM
//   Available       ~41,000 LUTs  135 BRAM
//============================================================================

import mips32_1_hdl_pkg::*;

module quad_mips32_soc (

    // ---- Clocks ----
    input  wire        sys_clk_50m,
    input  wire        sys_clk_200m_p,
    input  wire        sys_clk_200m_n,

    // ---- DDR2 ----
    output wire [12:0] ddr2_addr,
    output wire [2:0]  ddr2_ba,
    output wire        ddr2_cas_n,
    output wire [1:0]  ddr2_ck_p,
    output wire [1:0]  ddr2_ck_n,
    output wire        ddr2_cke,
    output wire [1:0]  ddr2_cs_n,
    output wire [3:0]  ddr2_dm,
    inout  wire [31:0] ddr2_dq,
    inout  wire [3:0]  ddr2_dqs_p,
    inout  wire [3:0]  ddr2_dqs_n,
    output wire [1:0]  ddr2_odt,
    output wire        ddr2_ras_n,
    output wire        ddr2_we_n,

    // ---- PCIe Gen2 x4 ----
    input  wire        pcie_refclk_p,
    input  wire        pcie_refclk_n,
    input  wire        pcie_perst_n,
    input  wire [3:0]  pcie_rxp,
    input  wire [3:0]  pcie_rxn,
    output wire [3:0]  pcie_txp,
    output wire [3:0]  pcie_txn,

    // ---- SFP Optical ----
    input  wire        sfp_refclk_p,
    input  wire        sfp_refclk_n,
    input  wire [3:0]  sfp_rxp,
    input  wire [3:0]  sfp_rxn,
    output wire [3:0]  sfp_txp,
    output wire [3:0]  sfp_txn,
    input  wire        sfp_upper_tx_fault,
    output wire        sfp_upper_tx_disable,
    input  wire        sfp_upper_los,
    input  wire        sfp_lower_tx_fault,
    output wire        sfp_lower_tx_disable,
    input  wire        sfp_lower_los,

    // ---- User I/O ----
    output wire [7:0]  led_smd,
    output wire        led_red1,
    output wire        led_yellow1,
    output wire        led_red2,
    output wire        led_yellow2,
    input  wire        sw1,
    input  wire        sw2
);

    // ================================================================
    // Parameters
    // ================================================================
    localparam int A = 32;
    localparam int D = 32;
    localparam int NUM_CORES = 4;

    // ================================================================
    // Internal signals — Clocks & Resets
    // ================================================================
    wire clk_50m;
    wire pcie_refclk;
    wire mig_ui_clk;                     // ~100 MHz, system clock for cores
    wire mig_ui_clk_sync_rst;
    wire mig_init_calib_complete;
    wire mig_mmcm_locked;

    // System clock and reset for the SoC fabric
    wire sys_clk  = mig_ui_clk;          // Cores run on MIG ui_clk
    wire sys_rstn = ~mig_ui_clk_sync_rst & mig_init_calib_complete;

    // ================================================================
    // Clock infrastructure
    // ================================================================
    IBUF u_ibuf_50m (.I(sys_clk_50m), .O(clk_50m));

    IBUFDS_GTE2 u_pcie_refclk_buf (
        .O(pcie_refclk), .ODIV2(), .I(pcie_refclk_p), .IB(pcie_refclk_n), .CEB(1'b0)
    );

    // ================================================================
    // Per-core AHB signals (instruction + data)
    // ================================================================
    // Instruction ports
    wire [NUM_CORES-1:0]       core_i_HSEL;
    wire [NUM_CORES-1:0]       core_i_HWRITE;
    wire [NUM_CORES*2-1:0]     core_i_HTRANS;
    wire [NUM_CORES*3-1:0]     core_i_HSIZE;
    wire [NUM_CORES*4-1:0]     core_i_HPROT;
    wire [NUM_CORES*A-1:0]     core_i_HADDR;
    wire [NUM_CORES*D-1:0]     core_i_HWDATA;
    wire [NUM_CORES*D-1:0]     core_i_HRDATA;
    wire [NUM_CORES-1:0]       core_i_HREADY;

    // Data ports (4 cores + 1 PCIe = 5 masters)
    localparam int NUM_D_MASTERS = NUM_CORES + 1;  // +1 for PCIe
    wire [NUM_D_MASTERS-1:0]       dm_HSEL;
    wire [NUM_D_MASTERS-1:0]       dm_HWRITE;
    wire [NUM_D_MASTERS*2-1:0]     dm_HTRANS;
    wire [NUM_D_MASTERS*3-1:0]     dm_HSIZE;
    wire [NUM_D_MASTERS*4-1:0]     dm_HPROT;
    wire [NUM_D_MASTERS*A-1:0]     dm_HADDR;
    wire [NUM_D_MASTERS*D-1:0]     dm_HWDATA;
    wire [NUM_D_MASTERS*D-1:0]     dm_HRDATA;
    wire [NUM_D_MASTERS-1:0]       dm_HREADY;

    // ================================================================
    // Core instantiation (4x mips32_1)
    // ================================================================
    genvar ci;
    generate
        for (ci = 0; ci < NUM_CORES; ci = ci + 1) begin : gen_core
            mips32_1 #(
                .A(A), .D(D)
            ) u_core (
                .clk    (sys_clk),
                .rstn   (sys_rstn),
                // Instruction port
                .i_HSEL   (core_i_HSEL[ci]),
                .i_HWRITE (core_i_HWRITE[ci]),
                .i_HTRANS (core_i_HTRANS[ci*2 +: 2]),
                .i_HSIZE  (core_i_HSIZE[ci*3 +: 3]),
                .i_HPROT  (core_i_HPROT[ci*4 +: 4]),
                .i_HADDR  (core_i_HADDR[ci*A +: A]),
                .i_HWDATA (core_i_HWDATA[ci*D +: D]),
                .i_HRDATA (core_i_HRDATA[ci*D +: D]),
                .i_HREADY (core_i_HREADY[ci]),
                // Data port → slots [0..3] of the data arbiter
                .d_HSEL   (dm_HSEL[ci]),
                .d_HWRITE (dm_HWRITE[ci]),
                .d_HTRANS (dm_HTRANS[ci*2 +: 2]),
                .d_HSIZE  (dm_HSIZE[ci*3 +: 3]),
                .d_HPROT  (dm_HPROT[ci*4 +: 4]),
                .d_HADDR  (dm_HADDR[ci*A +: A]),
                .d_HWDATA (dm_HWDATA[ci*D +: D]),
                .d_HRDATA (dm_HRDATA[ci*D +: D]),
                .d_HREADY (dm_HREADY[ci])
            );
        end
    endgenerate

    // ================================================================
    // PCIe Endpoint — master slot [4] on the data bus
    // ================================================================
    // The PCIe TLP-to-AHB bridge converts incoming memory read/write
    // TLPs into AHB transactions, allowing the host PC to access the
    // entire memory map (boot ROM, peripherals, DDR2).
    //
    // TODO: Implement pcie_tlp_to_ahb bridge module.
    // For now, tie off PCIe data master to idle.

    wire        pcie_user_clk;
    wire        pcie_user_reset;
    wire        pcie_user_lnk_up;

    // PCIe AXI-Stream
    wire [63:0] pcie_rx_tdata;
    wire [7:0]  pcie_rx_tkeep;
    wire        pcie_rx_tvalid;
    wire        pcie_rx_tready;
    wire        pcie_rx_tlast;
    wire [63:0] pcie_tx_tdata;
    wire [7:0]  pcie_tx_tkeep;
    wire        pcie_tx_tvalid;
    wire        pcie_tx_tready;
    wire        pcie_tx_tlast;

    pcie_7x_0 u_pcie (
        .pci_exp_txp     (pcie_txp),
        .pci_exp_txn     (pcie_txn),
        .pci_exp_rxp     (pcie_rxp),
        .pci_exp_rxn     (pcie_rxn),
        .sys_clk         (pcie_refclk),
        .sys_rst_n       (pcie_perst_n),
        .user_clk_out    (pcie_user_clk),
        .user_reset_out  (pcie_user_reset),
        .user_lnk_up     (pcie_user_lnk_up),
        .s_axis_tx_tdata (pcie_tx_tdata),
        .s_axis_tx_tkeep (pcie_tx_tkeep),
        .s_axis_tx_tvalid(pcie_tx_tvalid),
        .s_axis_tx_tready(pcie_tx_tready),
        .s_axis_tx_tlast (pcie_tx_tlast),
        .s_axis_tx_tuser (4'd0),
        .m_axis_rx_tdata (pcie_rx_tdata),
        .m_axis_rx_tkeep (pcie_rx_tkeep),
        .m_axis_rx_tvalid(pcie_rx_tvalid),
        .m_axis_rx_tready(pcie_rx_tready),
        .m_axis_rx_tlast (pcie_rx_tlast),
        .m_axis_rx_tuser (),
        .cfg_interrupt      (1'b0),
        .cfg_interrupt_rdy  (),
        .cfg_interrupt_assert(1'b0),
        .cfg_interrupt_di   (8'd0),
        .cfg_turnoff_ok  (1'b0),
        .cfg_trn_pending (1'b0),
        .cfg_pm_wake     (1'b0),
        .cfg_dsn         (64'd0),
        .fc_sel          (3'd0),
        .tx_cfg_gnt      (1'b1),
        .rx_np_ok        (1'b1),
        .rx_np_req       (1'b1)
    );

    // TODO: Replace with pcie_tlp_to_ahb bridge
    // PCIe data master (slot 4) — idle placeholder
    localparam int PCIE_IDX = NUM_CORES;  // Index 4
    assign dm_HSEL  [PCIE_IDX]              = 1'b0;
    assign dm_HWRITE[PCIE_IDX]              = 1'b0;
    assign dm_HTRANS[PCIE_IDX*2 +: 2]      = 2'b00;
    assign dm_HSIZE [PCIE_IDX*3 +: 3]      = 3'b010;
    assign dm_HPROT [PCIE_IDX*4 +: 4]      = 4'b0000;
    assign dm_HADDR [PCIE_IDX*A +: A]      = {A{1'b0}};
    assign dm_HWDATA[PCIE_IDX*D +: D]      = {D{1'b0}};

    // PCIe TX — idle
    assign pcie_tx_tdata  = 64'd0;
    assign pcie_tx_tkeep  = 8'd0;
    assign pcie_tx_tvalid = 1'b0;
    assign pcie_tx_tlast  = 1'b0;
    assign pcie_rx_tready = 1'b1;

    // ================================================================
    // Instruction bus arbiter (4 cores → 1 slave)
    // ================================================================
    // NOTE: With L1 I-caches, this arbiter only sees cache misses.
    // Without caches initially, every fetch goes through here.
    wire        iarb_HSEL, iarb_HWRITE, iarb_HREADY;
    wire [1:0]  iarb_HTRANS;
    wire [2:0]  iarb_HSIZE;
    wire [3:0]  iarb_HPROT;
    wire [A-1:0] iarb_HADDR;
    wire [D-1:0] iarb_HWDATA, iarb_HRDATA;

    ahb_arbiter #(.N(NUM_CORES), .A(A), .D(D)) u_i_arb (
        .clk(sys_clk), .rstn(sys_rstn),
        .m_HSEL(core_i_HSEL), .m_HWRITE(core_i_HWRITE),
        .m_HTRANS(core_i_HTRANS), .m_HSIZE(core_i_HSIZE),
        .m_HPROT(core_i_HPROT), .m_HADDR(core_i_HADDR),
        .m_HWDATA(core_i_HWDATA), .m_HRDATA(core_i_HRDATA),
        .m_HREADY(core_i_HREADY),
        .s_HSEL(iarb_HSEL), .s_HWRITE(iarb_HWRITE),
        .s_HTRANS(iarb_HTRANS), .s_HSIZE(iarb_HSIZE),
        .s_HPROT(iarb_HPROT), .s_HADDR(iarb_HADDR),
        .s_HWDATA(iarb_HWDATA), .s_HRDATA(iarb_HRDATA),
        .s_HREADY(iarb_HREADY)
    );

    // ================================================================
    // Data bus arbiter (4 cores + 1 PCIe → 1 slave)
    // ================================================================
    wire        darb_HSEL, darb_HWRITE, darb_HREADY;
    wire [1:0]  darb_HTRANS;
    wire [2:0]  darb_HSIZE;
    wire [3:0]  darb_HPROT;
    wire [A-1:0] darb_HADDR;
    wire [D-1:0] darb_HWDATA, darb_HRDATA;

    ahb_arbiter #(.N(NUM_D_MASTERS), .A(A), .D(D)) u_d_arb (
        .clk(sys_clk), .rstn(sys_rstn),
        .m_HSEL(dm_HSEL), .m_HWRITE(dm_HWRITE),
        .m_HTRANS(dm_HTRANS), .m_HSIZE(dm_HSIZE),
        .m_HPROT(dm_HPROT), .m_HADDR(dm_HADDR),
        .m_HWDATA(dm_HWDATA), .m_HRDATA(dm_HRDATA),
        .m_HREADY(dm_HREADY),
        .s_HSEL(darb_HSEL), .s_HWRITE(darb_HWRITE),
        .s_HTRANS(darb_HTRANS), .s_HSIZE(darb_HSIZE),
        .s_HPROT(darb_HPROT), .s_HADDR(darb_HADDR),
        .s_HWDATA(darb_HWDATA), .s_HRDATA(darb_HRDATA),
        .s_HREADY(darb_HREADY)
    );

    // ================================================================
    // Address decoder (data bus → boot ROM / peripherals / DDR2)
    // ================================================================
    // Boot ROM
    wire        boot_HSEL, boot_HWRITE, boot_HREADY;
    wire [1:0]  boot_HTRANS;
    wire [2:0]  boot_HSIZE;
    wire [A-1:0] boot_HADDR;
    wire [D-1:0] boot_HWDATA, boot_HRDATA;

    // Peripherals
    wire        peri_HSEL, peri_HWRITE, peri_HREADY;
    wire [1:0]  peri_HTRANS;
    wire [2:0]  peri_HSIZE;
    wire [A-1:0] peri_HADDR;
    wire [D-1:0] peri_HWDATA, peri_HRDATA;

    // DDR2 (data path)
    wire        ddr_d_HSEL, ddr_d_HWRITE, ddr_d_HREADY;
    wire [1:0]  ddr_d_HTRANS;
    wire [2:0]  ddr_d_HSIZE;
    wire [A-1:0] ddr_d_HADDR;
    wire [D-1:0] ddr_d_HWDATA, ddr_d_HRDATA;

    ahb_decoder #(.A(A), .D(D)) u_decoder (
        .m_HSEL(darb_HSEL), .m_HWRITE(darb_HWRITE),
        .m_HTRANS(darb_HTRANS), .m_HSIZE(darb_HSIZE),
        .m_HPROT(darb_HPROT), .m_HADDR(darb_HADDR),
        .m_HWDATA(darb_HWDATA), .m_HRDATA(darb_HRDATA),
        .m_HREADY(darb_HREADY),
        // Slave 0: Boot ROM
        .s0_HSEL(boot_HSEL), .s0_HWRITE(boot_HWRITE),
        .s0_HTRANS(boot_HTRANS), .s0_HSIZE(boot_HSIZE),
        .s0_HADDR(boot_HADDR), .s0_HWDATA(boot_HWDATA),
        .s0_HRDATA(boot_HRDATA), .s0_HREADY(boot_HREADY),
        // Slave 1: Peripherals
        .s1_HSEL(peri_HSEL), .s1_HWRITE(peri_HWRITE),
        .s1_HTRANS(peri_HTRANS), .s1_HSIZE(peri_HSIZE),
        .s1_HADDR(peri_HADDR), .s1_HWDATA(peri_HWDATA),
        .s1_HRDATA(peri_HRDATA), .s1_HREADY(peri_HREADY),
        // Slave 2: DDR2
        .s2_HSEL(ddr_d_HSEL), .s2_HWRITE(ddr_d_HWRITE),
        .s2_HTRANS(ddr_d_HTRANS), .s2_HSIZE(ddr_d_HSIZE),
        .s2_HADDR(ddr_d_HADDR), .s2_HWDATA(ddr_d_HWDATA),
        .s2_HRDATA(ddr_d_HRDATA), .s2_HREADY(ddr_d_HREADY)
    );

    // ================================================================
    // Boot ROM placeholder (BRAM, single-cycle)
    // ================================================================
    // TODO: Replace with proper AHB BRAM controller + init file
    assign boot_HRDATA = 32'h0000_0000;  // NOP (sll $0, $0, 0)
    assign boot_HREADY = 1'b1;

    // ================================================================
    // Peripherals placeholder
    // ================================================================
    // TODO: Add UART, timer, inter-core mailbox, core ID register
    assign peri_HRDATA = 32'h0000_0000;
    assign peri_HREADY = 1'b1;

    // ================================================================
    // DDR2 access: merge I-bus and D-bus into single MIG port
    // ================================================================
    // The instruction arbiter output and the data decoder's DDR2 output
    // both need access to the MIG. We use another 2:1 arbiter, with
    // data bus at higher priority (it's latency-sensitive for stores).

    wire        mig_ahb_HSEL, mig_ahb_HWRITE, mig_ahb_HREADY;
    wire [1:0]  mig_ahb_HTRANS;
    wire [2:0]  mig_ahb_HSIZE;
    wire [3:0]  mig_ahb_HPROT;
    wire [A-1:0] mig_ahb_HADDR;
    wire [D-1:0] mig_ahb_HWDATA, mig_ahb_HRDATA;

    // Pack I-bus and D-bus DDR2 requests into a 2-master arbiter
    // Master 0 = data bus (higher priority in round-robin start)
    // Master 1 = instruction bus (cache miss fills)
    wire [1:0]   ddr_arb_HSEL   = {iarb_HSEL, ddr_d_HSEL};
    wire [1:0]   ddr_arb_HWRITE = {iarb_HWRITE, ddr_d_HWRITE};
    wire [3:0]   ddr_arb_HTRANS = {iarb_HTRANS, ddr_d_HTRANS};
    wire [5:0]   ddr_arb_HSIZE  = {iarb_HSIZE, ddr_d_HSIZE};
    wire [7:0]   ddr_arb_HPROT  = {iarb_HPROT, 4'b0000};
    wire [2*A-1:0] ddr_arb_HADDR  = {iarb_HADDR, ddr_d_HADDR};
    wire [2*D-1:0] ddr_arb_HWDATA = {iarb_HWDATA, ddr_d_HWDATA};
    wire [2*D-1:0] ddr_arb_HRDATA;
    wire [1:0]   ddr_arb_HREADY;

    ahb_arbiter #(.N(2), .A(A), .D(D)) u_ddr_arb (
        .clk(sys_clk), .rstn(sys_rstn),
        .m_HSEL(ddr_arb_HSEL), .m_HWRITE(ddr_arb_HWRITE),
        .m_HTRANS(ddr_arb_HTRANS), .m_HSIZE(ddr_arb_HSIZE),
        .m_HPROT(ddr_arb_HPROT), .m_HADDR(ddr_arb_HADDR),
        .m_HWDATA(ddr_arb_HWDATA), .m_HRDATA(ddr_arb_HRDATA),
        .m_HREADY(ddr_arb_HREADY),
        .s_HSEL(mig_ahb_HSEL), .s_HWRITE(mig_ahb_HWRITE),
        .s_HTRANS(mig_ahb_HTRANS), .s_HSIZE(mig_ahb_HSIZE),
        .s_HPROT(mig_ahb_HPROT), .s_HADDR(mig_ahb_HADDR),
        .s_HWDATA(mig_ahb_HWDATA), .s_HRDATA(mig_ahb_HRDATA),
        .s_HREADY(mig_ahb_HREADY)
    );

    // Feed responses back
    assign ddr_d_HRDATA = ddr_arb_HRDATA[0*D +: D];
    assign ddr_d_HREADY = ddr_arb_HREADY[0];
    assign iarb_HRDATA  = ddr_arb_HRDATA[1*D +: D];
    assign iarb_HREADY  = ddr_arb_HREADY[1];

    // ================================================================
    // AHB-to-MIG bridge
    // ================================================================
    wire [2:0]   app_cmd;
    wire [27:0]  app_addr;
    wire         app_en;
    wire         app_rdy;
    wire [127:0] app_wdf_data;
    wire [15:0]  app_wdf_mask;
    wire         app_wdf_wren;
    wire         app_wdf_end;
    wire         app_wdf_rdy;
    wire [127:0] app_rd_data;
    wire         app_rd_data_valid;
    wire         app_rd_data_end;

    ahb_to_mig #(.A(A), .D(D), .MD(128), .MA(28)) u_ahb2mig (
        .clk(sys_clk), .rstn(sys_rstn),
        .HSEL(mig_ahb_HSEL), .HWRITE(mig_ahb_HWRITE),
        .HTRANS(mig_ahb_HTRANS), .HSIZE(mig_ahb_HSIZE),
        .HPROT(mig_ahb_HPROT), .HADDR(mig_ahb_HADDR),
        .HWDATA(mig_ahb_HWDATA), .HRDATA(mig_ahb_HRDATA),
        .HREADY(mig_ahb_HREADY),
        .app_cmd(app_cmd), .app_addr(app_addr), .app_en(app_en), .app_rdy(app_rdy),
        .app_wdf_data(app_wdf_data), .app_wdf_mask(app_wdf_mask),
        .app_wdf_wren(app_wdf_wren), .app_wdf_end(app_wdf_end), .app_wdf_rdy(app_wdf_rdy),
        .app_rd_data(app_rd_data), .app_rd_data_valid(app_rd_data_valid),
        .app_rd_data_end(app_rd_data_end)
    );

    // ================================================================
    // MIG DDR2 Controller
    // ================================================================
    mig_7series_0 u_mig (
        .ddr2_addr(ddr2_addr), .ddr2_ba(ddr2_ba), .ddr2_cas_n(ddr2_cas_n),
        .ddr2_ck_p(ddr2_ck_p), .ddr2_ck_n(ddr2_ck_n), .ddr2_cke(ddr2_cke),
        .ddr2_cs_n(ddr2_cs_n), .ddr2_dm(ddr2_dm), .ddr2_dq(ddr2_dq),
        .ddr2_dqs_p(ddr2_dqs_p), .ddr2_dqs_n(ddr2_dqs_n), .ddr2_odt(ddr2_odt),
        .ddr2_ras_n(ddr2_ras_n), .ddr2_we_n(ddr2_we_n),
        .app_addr(app_addr), .app_cmd(app_cmd), .app_en(app_en), .app_rdy(app_rdy),
        .app_wdf_data(app_wdf_data), .app_wdf_end(app_wdf_end),
        .app_wdf_mask(app_wdf_mask), .app_wdf_wren(app_wdf_wren), .app_wdf_rdy(app_wdf_rdy),
        .app_rd_data(app_rd_data), .app_rd_data_end(app_rd_data_end),
        .app_rd_data_valid(app_rd_data_valid),
        .app_sr_req(1'b0), .app_ref_req(1'b0), .app_zq_req(1'b0),
        .app_sr_active(), .app_ref_ack(), .app_zq_ack(),
        .ui_clk(mig_ui_clk), .ui_clk_sync_rst(mig_ui_clk_sync_rst),
        .init_calib_complete(mig_init_calib_complete), .mmcm_locked(mig_mmcm_locked),
        .sys_clk_p(sys_clk_200m_p), .sys_clk_n(sys_clk_200m_n),
        .sys_rst(sw2)
    );

    // ================================================================
    // SFP Optical (standalone CPRI test)
    // ================================================================
    wire sfp_track_data;
    wire [1:0] sfp_led_r, sfp_led_g;

    gtwizard_0_exdes #(
        .STABLE_CLOCK_PERIOD(20)
    ) u_sfp (
        .stable_clk_in(clk_50m),
        .TX_FAULT({sfp_lower_tx_fault, sfp_upper_tx_fault}),
        .TX_DISABLE({sfp_lower_tx_disable, sfp_upper_tx_disable}),
        .LOS({sfp_lower_los, sfp_upper_los}),
        .led_r(sfp_led_r), .led_g(sfp_led_g),
        .Q0_CLK1_GTREFCLK_PAD_P_IN(sfp_refclk_p),
        .Q0_CLK1_GTREFCLK_PAD_N_IN(sfp_refclk_n),
        .TRACK_DATA_OUT(sfp_track_data),
        .RXP_IN(sfp_rxp), .RXN_IN(sfp_rxn),
        .TXP_OUT(sfp_txp), .TXN_OUT(sfp_txn)
    );

    // ================================================================
    // LED status
    // ================================================================
    reg [26:0] heartbeat_cnt;
    always @(posedge sys_clk) begin
        if (!sys_rstn) heartbeat_cnt <= '0;
        else           heartbeat_cnt <= heartbeat_cnt + 1;
    end

    assign led_smd[0] = mig_init_calib_complete;   // DDR2 ready
    assign led_smd[1] = pcie_user_lnk_up;          // PCIe linked
    assign led_smd[2] = mig_mmcm_locked;           // MMCM locked
    assign led_smd[3] = heartbeat_cnt[26];          // Heartbeat
    assign led_smd[4] = sfp_track_data;             // SFP all lanes locked
    assign led_smd[5] = sys_rstn;                   // SoC out of reset
    assign led_smd[6] = ~sfp_led_g[0];             // SFP upper data lock
    assign led_smd[7] = ~sfp_led_g[1];             // SFP lower data lock

    assign led_red1    = ~mig_init_calib_complete;
    assign led_yellow1 = ~pcie_user_lnk_up;
    assign led_red2    = ~sfp_track_data;
    assign led_yellow2 = ~heartbeat_cnt[26];

endmodule
