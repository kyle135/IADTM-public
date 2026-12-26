//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        gx75_bringup_top.sv
//  Module:      gx75_bringup_top
//  Description:
//      Bring-up image for the A-E4GX V3.0 (EP4CGX75) board.
//
//      Stage 1 checks the four clock inputs, the buttons, PCIe PERST# and the
//      LEDs. Stage 2 adds the PCIe Gen1 x4 hard IP (Platform Designer system
//      ip/pcie_avmm/gx75_pcie) with BAR0 on gx75_bar0_regs. Stage 3 adds the
//      hand-written DDR2 controller (gx75_ddr2_controller, 150 MHz), driven
//      from the host through BAR0, with the 1 GiB DDR2 visible through BAR2
//      (256 MiB, paged by a BAR0 register) via gx75_ddr2_port. Stage 4 adds a
//      CPU on 25 MHz (gx75_pcie_pll c2): mips32_1x2, two cores sharing a 256-byte
//      I-cache and a 256-byte write-through D-cache (SYSTEM_BUS: this top decodes the
//      whole map; uncached accesses go around the caches, and CACHE invalidates them),
//      core 1 without an FPU and held in reset until core 0 sets its CORE_RUN bit
//      (0x1FFE_00C0). The complex's interrupt controller (IRQ_CTRL) answers
//      0x1FFE_0000 - 0x1FFE_00FF itself: per-core interrupt masks, inter-processor
//      interrupts and CORE_RUN; nothing in that window reaches this top:
//
//      CPU physical map (data port; the instruction port sees only the RAMs):
//          0x0000_0000 - 0x0001_FFFF  128 KiB program RAM (block RAM)
//          0x0800_0000 - 0x0FFF_FFFF  DDR2, first 128 MiB (kseg1 0xA800_0000)
//          0x1000_0000 - 0x1000_00FF  mailbox, 64 words (host: BAR0 0x3000); a host
//                                     write to word 48 rings the doorbell (hw_irq[0],
//                                     Cause.IP2), a CPU write there clears it
//          0x1FC0_0000 - 0x1FC0_3FFF  16 KiB boot ROM (sw/fw/boot_rom.hex)
//          0x1FFE_0000 - 0x1FFE_00FF  inside mips32_1x2: IRQ_MASK, IRQ_STATUS, IPI_PENDING
//                                     and IPI_SET per core (+0x10 n), START_PC, CORE_RUN
//                                     (+0xC0: bit 1 = 1 lets core 1 run)
//          0x2000_0000 - 0x5FFF_FFFF  DDR2, all 1 GiB (through the TLB)
//      Anything else reads 0 and ignores writes. The host holds the CPU in
//      reset with BAR0 0x2038 = 0. The CPU and the host's BAR2 window share the
//      DDR2 controller through gx75_ddr2_arb. Everything reports through a virtual JTAG
//      debug register as well.
//
//      The J10 oscillator is the reference. The schematic calls it 27 MHz (Y2),
//      but the board measured 100 MHz (2026-11-27). Every 2^24 reference cycles
//      (~0.168 s) each other clock's edge count over that window is latched;
//      a 25 MHz clock reads ~4 194 304.
//
//      LEDs (active high): LED4 25 MHz heartbeat, LED5 PCIe LTSSM in L0,
//      LED6 J10 heartbeat, LED7 PCIe core-clock heartbeat. A 0xA6 JTAG scan
//      with cfg[4] = 1 drives the LEDs from cfg[3:0] instead.
//
//      Debug register (384 bits, bit 0 first):
//          [ 31:  0]  magic 0x47583735 ("GX75")
//          [ 63: 32]  windows elapsed (J10 domain)
//          [ 95: 64]  M21  edges per window
//          [127: 96]  AA12 edges per window
//          [159:128]  A9   edges per window
//          [175:160]  inputs: [0] K2, [1] K3, [2] PERST# (levels, 1 = high)
//                             [4] K2 seen low, [5] K3 seen low, [6] PERST# seen low,
//                             [7] PERST# seen high (sticky since configuration)
//          [183:176]  cfg readback
//          [215:184]  free-running J10 count >> 8 (Gray code, readable even
//                     while the window logic is stuck)
//          [255:216]  build tag
//          [287:256]  PCIe core-clock edges per window (125 MHz reads 20 971 520)
//          [296:288]  hard-IP test_out: [4:0] LTSSM (0x0F = L0), [8:5] lane activity
//          [303:297]  [297] core reset_n, [298] side PLL locked,
//                     [299] GXB reconfig busy, [300] LTSSM has reached L0 (sticky),
//                     [301] DDR2 initialization done, [302] DDR2 PLL locked
//          [335:304]  BAR0 writes   (core domain, not synchronized)
//          [367:336]  BAR0 reads    (core domain, not synchronized)
//          [383:368]  0
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_bringup_top
(   //--------------------------------------//-------------------------------------------
    // Clocks                               // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        I_CLK_25M_M21,       // 25 MHz oscillator Y3 (HCLK), pin M21
    input  wire        I_CLK_25M_AA12,      // 25 MHz oscillator Y3 (HCLK), pin AA12
    input  wire        I_CLK_J10,           // Y2 (GPCLKIN), pin J10: marked 27 MHz, measures 100 MHz
    input  wire        I_CLK_USER,          // USER SEL oscillator Y1, pin A9
    //--------------------------------------//-------------------------------------------
    // PCI Express                          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        I_REFCLK,            // 100 MHz HCSL reference, pin M11 (N11)
    input  wire        I_PCIE_RST,          // PERST# (active low), pin K10
    input  wire [3:0]  I_PCIE_RX,           // Lanes 0..3 receive (P side)
    output wire [3:0]  O_PCIE_TX,           // Lanes 0..3 transmit (P side)
    //--------------------------------------//-------------------------------------------
    // DDR2 SODIMM                          // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [13:0] O_DDR2_A,            // Address
    output wire [2:0]  O_DDR2_BA,           // Bank address
    output wire        O_DDR2_RAS_N,        // Row address strobe
    output wire        O_DDR2_CAS_N,        // Column address strobe
    output wire        O_DDR2_WE_N,         // Write enable
    output wire [1:0]  O_DDR2_CS_N,         // Chip select, rank 0 and 1
    output wire [1:0]  O_DDR2_CKE,          // Clock enable, rank 0 and 1
    output wire [1:0]  O_DDR2_ODT,          // On-die termination, rank 0 and 1
    output wire [1:0]  O_DDR2_CK,           // CK0, CK1
    output wire [1:0]  O_DDR2_CK_N,         //
    output wire [7:0]  O_DDR2_DM,           // Data mask
    inout  wire [63:0] IO_DDR2_DQ,          // Data
    inout  wire [7:0]  IO_DDR2_DQS,         // Data strobe (single ended)
    //--------------------------------------//-------------------------------------------
    // User I/O                             // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        I_K2,                // Button K2 (active low), pin AB12
    input  wire        I_K3,                // Button K3 (active low), pin M22
    output wire        O_LED4,              // LED4 (active high), pin AB3
    output wire        O_LED5,              // LED5 (active high), pin W4
    output wire        O_LED6,              // LED6 (active high), pin Y4
    output wire        O_LED7               // LED7 (active high), pin AA4
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam [31:0] MAGIC     = 32'h4758_3735;  // "GX75"
    localparam [39:0] BUILD_TAG = 40'h05_2026_1127;
    localparam [4:0]  LTSSM_L0  = 5'h0F;

    //-----------------------------------------------------------------------------------
    // Local nets: stage 1
    //-----------------------------------------------------------------------------------
    reg  [23:0]  r_win_cnt  = 24'd0;            // Window timer (J10)
    reg          r_window   = 1'b0;             // One-cycle window pulse
    reg  [31:0]  r_windows  = 32'd0;            // Windows elapsed
    reg  [31:0]  r_free     = 32'd0;            // Free-running J10 counter
    reg  [23:0]  r_free_gray = 24'd0;           // Gray code of r_free[31:8]
    reg  [3:0]   r_por      = 4'd0;             // Power-on reset stretch
    wire         w_rst_n    = r_por[3];
    reg  [2:0]   r_in_s1    = 3'b111;           // Input synchronizers
    reg  [2:0]   r_in_s2    = 3'b111;
    reg  [3:0]   r_seen     = 4'd0;             // Sticky: K2 low, K3 low, PERST# low, PERST# high
    wire [31:0]  w_cnt_m21, w_cnt_aa12, w_cnt_user, w_cnt_core;
    wire         w_hb_m21, w_hb_aa12, w_hb_user, w_hb_core;
    wire [383:0] w_status;
    wire         w_cmd, w_op;
    wire [7:0]   w_cfg, w_op_data;

    //-----------------------------------------------------------------------------------
    // Local nets: stage 2 (PCIe)
    //-----------------------------------------------------------------------------------
    wire         w_clk_50m, w_clk_125m, w_pll_locked;
    wire         w_core_clk, w_core_rst_n;
    wire [3:0]   w_reconfig_togxb;
    wire [4:0]   w_reconfig_fromgxb;
    wire         w_reconfig_busy;
    wire [2:0]   w_gxb_vod;
    wire [4:0]   w_gxb_preemp;
    wire         w_gxb_wr_tgl, w_gxb_rd_tgl;
    wire [39:0]  w_gxb_status;
    wire [8:0]   w_test_out;
    wire [39:0]  w_test_in;
    wire [15:0]  w_bar0_address;
    wire         w_bar0_read, w_bar0_write, w_bar0_readdatavalid, w_bar0_waitrequest;
    wire [63:0]  w_bar0_writedata, w_bar0_readdata;
    wire [7:0]   w_bar0_byteenable;
    wire [63:0]  w_gp;
    wire [31:0]  w_bar0_writes, w_bar0_reads;
    reg  [8:0]   r_test_s1 = 9'd0, r_test_s2 = 9'd0;  // test_out synchronized to J10
    reg  [2:0]   r_pst_s1  = 3'd0, r_pst_s2  = 3'd0;  // reset_n, locked, busy synchronized
    reg          r_seen_l0 = 1'b0;                    // LTSSM has reached L0

    //-----------------------------------------------------------------------------------
    // Local nets: stage 3 (DDR2)
    //-----------------------------------------------------------------------------------
    wire          w_ddr_clk0, w_ddr_clk270, w_ddr_clk_cap, w_ddr_locked;
    wire [5:0]    w_ddr_phase_target, w_ddr_phase_now;
    wire          w_ddr_phase_busy;
    wire [63:0]   w_ddr_op_ctl, w_ddr_op_wdata, w_ddr_cfg;
    wire          w_ddr_run_tgl, w_ddr_op_tgl;
    wire [2047:0] w_ddr_status;
    wire [7:0]    w_ddr_events;
    // Calibration control: the CPU's (gx75_ddr2_csr) replaces the host's (BAR0)
    // while the CPU owns it and the host has not taken it back; run toggles from
    // either side start a run.
    wire [63:0]   w_host_ddr_cfg, w_cpu_ddr_cfg;
    wire [5:0]    w_host_ddr_phase, w_cpu_ddr_phase;
    wire          w_host_ddr_run_tgl, w_cpu_ddr_run_tgl;
    wire          w_cpu_ddr_own, w_host_ddr_take;
    wire          w_cpu_ddr_ctl = w_cpu_ddr_own & ~w_host_ddr_take;
    assign w_ddr_cfg          = w_cpu_ddr_ctl ? w_cpu_ddr_cfg   : w_host_ddr_cfg;
    assign w_ddr_phase_target = w_cpu_ddr_ctl ? w_cpu_ddr_phase : w_host_ddr_phase;
    assign w_ddr_run_tgl      = w_host_ddr_run_tgl ^ w_cpu_ddr_run_tgl;
    wire          w_ddr_init_done;
    wire [1:0]    w_ddr_page;
    wire [27:0]   w_bar2_address;
    wire          w_bar2_read, w_bar2_write, w_bar2_readdatavalid, w_bar2_waitrequest;
    wire [63:0]   w_bar2_writedata, w_bar2_readdata;
    wire [7:0]    w_bar2_byteenable;
    wire          w_bus_valid, w_bus_write, w_bus_pop, w_bus_rvalid;
    wire [29:0]   w_bus_addr;
    wire [63:0]   w_bus_wdata, w_bus_rdata;
    wire [7:0]    w_bus_be;
    wire          w_bus_done;
    wire          w_host_valid, w_host_write, w_host_pop, w_host_rvalid;
    wire [29:0]   w_host_addr;
    wire [63:0]   w_host_wdata;
    wire [7:0]    w_host_be;

    //-----------------------------------------------------------------------------------
    // Local nets: stage 4 (CPU)
    //-----------------------------------------------------------------------------------
    wire          w_cpu_clk;                      // 25 MHz from u_pcie_pll
    reg  [2:0]    r_cpu_rst = 3'd0;               // run, synchronized (CPU clock)
    wire          w_cpu_rst_n = r_cpu_rst[2];
    wire          w_cpu_run;
    wire          i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    wire [31:0]   i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    wire [2:0]    i_HSIZE, d_HSIZE;
    wire [1:0]    i_HTRANS, d_HTRANS;
    wire [3:0]    i_HPROT, d_HPROT;
    wire [31:0]   i_HRDATA, d_HRDATA;
    wire          i_HREADY, d_HREADY;
    wire [31:0]   w_rom_i_rdata, w_rom_d_rdata, w_ram_i_rdata, w_ram_d_rdata, w_mb_rdata, w_dd_rdata;
    wire [31:0]   w_csr_rdata;
    wire          w_rom_d_ready, w_ram_d_ready, w_mb_ready, w_dd_ready, w_csr_ready;
    wire          w_doorbell;                     // Mailbox doorbell: hw_irq[0]
    wire          w_cpu_req, w_cpu_write, w_cpu_ack;
    wire [29:0]   w_cpu_addr;
    wire [63:0]   w_cpu_wdata, w_cpu_rdata;
    wire [7:0]    w_cpu_be;
    wire [5:0]    w_mb_haddr;
    wire          w_mb_hwe;
    wire [31:0]   w_mb_hwdata, w_mb_hq;

    // Address decode (physical addresses)
    wire w_i_rom = (i_HADDR[31:14] == 18'h07F00);
    wire w_i_ram = (i_HADDR[31:17] == 15'd0);
    wire w_d_rom = d_HSEL & (d_HADDR[31:14] == 18'h07F00);
    wire w_d_ram = d_HSEL & (d_HADDR[31:17] == 15'd0);
    wire w_d_mb  = d_HSEL & (d_HADDR[31:8]  == 24'h1000_00);
    wire w_d_csr = d_HSEL & (d_HADDR[31:8]  == 24'h1001_00);       // DDR2 calibration
    wire w_d_lo  = (d_HADDR[31:27] == 5'b0_0001);                 // 0x0800_0000 - 0x0FFF_FFFF
    wire w_d_hi  = (d_HADDR[31:29] == 3'b001) | (d_HADDR[31:29] == 3'b010); // 0x2000_0000 - 0x5FFF_FFFF
    wire w_d_dd  = d_HSEL & (w_d_lo | w_d_hi);
    wire [29:0] w_d_dd_addr = w_d_lo ? {3'd0, d_HADDR[26:0]} : (d_HADDR[29:0] - 30'h2000_0000);
    reg  [1:0] r_i_sel;                           // Instruction data phase: 1 ROM, 2 RAM
    reg  [2:0] r_d_sel;                           // Data data phase: 1 ROM, 2 RAM, 3 mailbox, 4 DDR2,
                                                  // 5 DDR2 calibration
    reg  [1:0]    r_ddr_s1 = 2'd0, r_ddr_s2 = 2'd0;   // init done, locked (J10 domain)

    // test_in settings from Altera's c4gx_gen1x4 example: FPGA mode, compliance
    // testing off, default PIPE interface.
    assign w_test_in = {28'd0, 4'd3, 2'b10, 1'b1, 5'b01001};

    //-----------------------------------------------------------------------------------
    // Module instantiations: clock meters
    //-----------------------------------------------------------------------------------
    gx75_clk_meter u_meter_m21
    (   .i_clk_meas  ( I_CLK_25M_M21  ),
        .i_clk_ref   ( I_CLK_J10      ),
        .i_window    ( r_window       ),
        .o_count     ( w_cnt_m21      ),
        .o_heartbeat ( w_hb_m21       ));

    gx75_clk_meter u_meter_aa12
    (   .i_clk_meas  ( I_CLK_25M_AA12 ),
        .i_clk_ref   ( I_CLK_J10      ),
        .i_window    ( r_window       ),
        .o_count     ( w_cnt_aa12     ),
        .o_heartbeat ( w_hb_aa12      ));

    gx75_clk_meter u_meter_user
    (   .i_clk_meas  ( I_CLK_USER     ),
        .i_clk_ref   ( I_CLK_J10      ),
        .i_window    ( r_window       ),
        .o_count     ( w_cnt_user     ),
        .o_heartbeat ( w_hb_user      ));

    gx75_clk_meter #(.HB(26)) u_meter_core
    (   .i_clk_meas  ( w_core_clk     ),
        .i_clk_ref   ( I_CLK_J10      ),
        .i_window    ( r_window       ),
        .o_count     ( w_cnt_core     ),
        .o_heartbeat ( w_hb_core      ));

    //-----------------------------------------------------------------------------------
    // Module instantiations: PCIe
    //-----------------------------------------------------------------------------------
    gx75_pcie_pll u_pcie_pll
    (   .i_clk_25m  ( I_CLK_25M_M21 ),
        .i_areset   ( 1'b0          ),
        .o_clk_50m  ( w_clk_50m     ),
        .o_clk_125m ( w_clk_125m    ),
        .o_clk_cpu  ( w_cpu_clk     ),
        .o_locked   ( w_pll_locked  ));

    gx75_gxb_analog u_gxb_analog
    (   .i_clk              ( w_clk_50m          ),
        .i_rst              ( ~w_pll_locked      ),
        .i_core_rst_n       ( w_core_rst_n       ),
        .i_vod              ( w_gxb_vod          ),
        .i_preemp           ( w_gxb_preemp       ),
        .i_wr_tgl           ( w_gxb_wr_tgl       ),
        .i_rd_tgl           ( w_gxb_rd_tgl       ),
        .o_status           ( w_gxb_status       ),
        .i_reconfig_fromgxb ( w_reconfig_fromgxb ),
        .o_reconfig_togxb   ( w_reconfig_togxb   ),
        .o_busy             ( w_reconfig_busy    ));

    gx75_pcie u_pcie
    (   .bar0_m_waitrequest                      ( w_bar0_waitrequest    ),
        .bar0_m_readdata                         ( w_bar0_readdata       ),
        .bar0_m_readdatavalid                    ( w_bar0_readdatavalid  ),
        .bar0_m_burstcount                       (                       ),
        .bar0_m_writedata                        ( w_bar0_writedata      ),
        .bar0_m_address                          ( w_bar0_address        ),
        .bar0_m_write                            ( w_bar0_write          ),
        .bar0_m_read                             ( w_bar0_read           ),
        .bar0_m_byteenable                       ( w_bar0_byteenable     ),
        .bar0_m_debugaccess                      (                       ),
        .bar2_m_waitrequest                      ( w_bar2_waitrequest    ),
        .bar2_m_readdata                         ( w_bar2_readdata       ),
        .bar2_m_readdatavalid                    ( w_bar2_readdatavalid  ),
        .bar2_m_burstcount                       (                       ),
        .bar2_m_writedata                        ( w_bar2_writedata      ),
        .bar2_m_address                          ( w_bar2_address        ),
        .bar2_m_write                            ( w_bar2_write          ),
        .bar2_m_read                             ( w_bar2_read           ),
        .bar2_m_byteenable                       ( w_bar2_byteenable     ),
        .bar2_m_debugaccess                      (                       ),
        .core_clk_clk                            ( w_core_clk            ),
        .core_reset_reset_n                      ( w_core_rst_n          ),
        .pcie_cal_blk_clk_clk                    ( w_clk_50m             ),
        .pcie_clocks_sim_clk250_export           (                       ),
        .pcie_clocks_sim_clk500_export           (                       ),
        .pcie_clocks_sim_clk125_export           (                       ),
        .pcie_fixedclk_clk                       ( w_clk_125m            ),
        .pcie_pcie_rstn_export                   ( I_PCIE_RST            ),
        .pcie_pipe_ext_pipe_mode                 ( 1'b0                  ),
        .pcie_pipe_ext_phystatus_ext             ( 1'b0                  ),
        .pcie_pipe_ext_rate_ext                  (                       ),
        .pcie_pipe_ext_powerdown_ext             (                       ),
        .pcie_pipe_ext_txdetectrx_ext            (                       ),
        .pcie_pipe_ext_rxelecidle0_ext           ( 1'b0                  ),
        .pcie_pipe_ext_rxdata0_ext               ( 8'd0                  ),
        .pcie_pipe_ext_rxstatus0_ext             ( 3'd0                  ),
        .pcie_pipe_ext_rxvalid0_ext              ( 1'b0                  ),
        .pcie_pipe_ext_rxdatak0_ext              ( 1'b0                  ),
        .pcie_pipe_ext_txdata0_ext               (                       ),
        .pcie_pipe_ext_txdatak0_ext              (                       ),
        .pcie_pipe_ext_rxpolarity0_ext           (                       ),
        .pcie_pipe_ext_txcompl0_ext              (                       ),
        .pcie_pipe_ext_txelecidle0_ext           (                       ),
        .pcie_pipe_ext_rxelecidle1_ext           ( 1'b0                  ),
        .pcie_pipe_ext_rxdata1_ext               ( 8'd0                  ),
        .pcie_pipe_ext_rxstatus1_ext             ( 3'd0                  ),
        .pcie_pipe_ext_rxvalid1_ext              ( 1'b0                  ),
        .pcie_pipe_ext_rxdatak1_ext              ( 1'b0                  ),
        .pcie_pipe_ext_txdata1_ext               (                       ),
        .pcie_pipe_ext_txdatak1_ext              (                       ),
        .pcie_pipe_ext_rxpolarity1_ext           (                       ),
        .pcie_pipe_ext_txcompl1_ext              (                       ),
        .pcie_pipe_ext_txelecidle1_ext           (                       ),
        .pcie_pipe_ext_rxelecidle2_ext           ( 1'b0                  ),
        .pcie_pipe_ext_rxdata2_ext               ( 8'd0                  ),
        .pcie_pipe_ext_rxstatus2_ext             ( 3'd0                  ),
        .pcie_pipe_ext_rxvalid2_ext              ( 1'b0                  ),
        .pcie_pipe_ext_rxdatak2_ext              ( 1'b0                  ),
        .pcie_pipe_ext_txdata2_ext               (                       ),
        .pcie_pipe_ext_txdatak2_ext              (                       ),
        .pcie_pipe_ext_rxpolarity2_ext           (                       ),
        .pcie_pipe_ext_txcompl2_ext              (                       ),
        .pcie_pipe_ext_txelecidle2_ext           (                       ),
        .pcie_pipe_ext_rxelecidle3_ext           ( 1'b0                  ),
        .pcie_pipe_ext_rxdata3_ext               ( 8'd0                  ),
        .pcie_pipe_ext_rxstatus3_ext             ( 3'd0                  ),
        .pcie_pipe_ext_rxvalid3_ext              ( 1'b0                  ),
        .pcie_pipe_ext_rxdatak3_ext              ( 1'b0                  ),
        .pcie_pipe_ext_txdata3_ext               (                       ),
        .pcie_pipe_ext_txdatak3_ext              (                       ),
        .pcie_pipe_ext_rxpolarity3_ext           (                       ),
        .pcie_pipe_ext_txcompl3_ext              (                       ),
        .pcie_pipe_ext_txelecidle3_ext           (                       ),
        .pcie_powerdown_pll_powerdown            ( 1'b0                  ),
        .pcie_powerdown_gxb_powerdown            ( 1'b0                  ),
        .pcie_reconfig_busy_busy_altgxb_reconfig ( w_reconfig_busy       ),
        .pcie_reconfig_fromgxb_0_data            ( w_reconfig_fromgxb    ),
        .pcie_reconfig_gxbclk_clk                ( w_clk_50m             ),
        .pcie_reconfig_togxb_data                ( w_reconfig_togxb      ),
        .pcie_refclk_export                      ( I_REFCLK              ),
        .pcie_rx_in_rx_datain_0                  ( I_PCIE_RX[0]          ),
        .pcie_rx_in_rx_datain_1                  ( I_PCIE_RX[1]          ),
        .pcie_rx_in_rx_datain_2                  ( I_PCIE_RX[2]          ),
        .pcie_rx_in_rx_datain_3                  ( I_PCIE_RX[3]          ),
        .pcie_test_in_test_in                    ( w_test_in             ),
        .pcie_test_out_test_out                  ( w_test_out            ),
        .pcie_tx_out_tx_dataout_0                ( O_PCIE_TX[0]          ),
        .pcie_tx_out_tx_dataout_1                ( O_PCIE_TX[1]          ),
        .pcie_tx_out_tx_dataout_2                ( O_PCIE_TX[2]          ),
        .pcie_tx_out_tx_dataout_3                ( O_PCIE_TX[3]          ));

    //-----------------------------------------------------------------------------------
    // Module instantiations: DDR2
    //-----------------------------------------------------------------------------------
    gx75_ddr2_pll u_ddr2_pll
    (   .i_clk_25m      ( I_CLK_25M_M21      ),
        .i_areset       ( 1'b0               ),
        .i_scanclk      ( I_CLK_25M_M21      ),
        .i_phase_target ( w_ddr_phase_target ),
        .o_clk0         ( w_ddr_clk0         ),
        .o_clk270       ( w_ddr_clk270       ),
        .o_clk_cap      ( w_ddr_clk_cap      ),
        .o_locked       ( w_ddr_locked       ),
        .o_phase        ( w_ddr_phase_now    ),
        .o_phase_busy   ( w_ddr_phase_busy   ));

    gx75_ddr2_controller u_ddr2
    (   .clk0        ( w_ddr_clk0      ),
        .clk270      ( w_ddr_clk270    ),
        .clk_cap     ( w_ddr_clk_cap   ),
        .i_rst_n     ( w_ddr_locked    ),
        .i_run_tgl   ( w_ddr_run_tgl   ),
        .i_op_tgl    ( w_ddr_op_tgl    ),
        .i_cfg       ( w_ddr_cfg       ),
        .i_op_ctl    ( w_ddr_op_ctl    ),
        .i_op_wdata  ( w_ddr_op_wdata  ),
        .o_status    ( w_ddr_status    ),
        .o_events    ( w_ddr_events    ),
        .o_init_done ( w_ddr_init_done ),
        .i_bus_valid ( w_bus_valid     ),
        .i_bus_write ( w_bus_write     ),
        .i_bus_addr  ( w_bus_addr      ),
        .i_bus_wdata ( w_bus_wdata     ),
        .i_bus_be    ( w_bus_be        ),
        .o_bus_pop   ( w_bus_pop       ),
        .o_bus_done  ( w_bus_done      ),
        .o_bus_rvalid( w_bus_rvalid    ),
        .o_bus_rdata ( w_bus_rdata     ),
        .ddr2_a      ( O_DDR2_A        ),
        .ddr2_ba     ( O_DDR2_BA       ),
        .ddr2_ras_n  ( O_DDR2_RAS_N    ),
        .ddr2_cas_n  ( O_DDR2_CAS_N    ),
        .ddr2_we_n   ( O_DDR2_WE_N     ),
        .ddr2_cs_n   ( O_DDR2_CS_N     ),
        .ddr2_cke    ( O_DDR2_CKE      ),
        .ddr2_odt    ( O_DDR2_ODT      ),
        .ddr2_ck     ( O_DDR2_CK       ),
        .ddr2_ck_n   ( O_DDR2_CK_N     ),
        .ddr2_dm     ( O_DDR2_DM       ),
        .ddr2_dq     ( IO_DDR2_DQ      ),
        .ddr2_dqs    ( IO_DDR2_DQS     ));

    gx75_ddr2_port u_ddr2_port
    (   .i_av_clk           ( w_core_clk           ),
        .i_av_rst_n         ( w_core_rst_n         ),
        .i_av_address       ( w_bar2_address       ),
        .i_av_read          ( w_bar2_read          ),
        .i_av_write         ( w_bar2_write         ),
        .i_av_writedata     ( w_bar2_writedata     ),
        .i_av_byteenable    ( w_bar2_byteenable    ),
        .o_av_waitrequest   ( w_bar2_waitrequest   ),
        .o_av_readdata      ( w_bar2_readdata      ),
        .o_av_readdatavalid ( w_bar2_readdatavalid ),
        .o_page             ( w_ddr_page           ),
        .i_ddr_clk          ( w_ddr_clk0           ),
        .o_bus_valid        ( w_host_valid         ),
        .o_bus_write        ( w_host_write         ),
        .o_bus_addr         ( w_host_addr          ),
        .o_bus_wdata        ( w_host_wdata         ),
        .o_bus_be           ( w_host_be            ),
        .i_bus_pop          ( w_host_pop           ),
        .i_bus_rvalid       ( w_host_rvalid        ),
        .i_bus_rdata        ( w_bus_rdata          ));

    gx75_ddr2_arb u_ddr2_arb
    (   .clk0          ( w_ddr_clk0    ),
        .i_rst_n       ( w_ddr_locked  ),
        .i_cpu_req     ( w_cpu_req     ),
        .i_cpu_write   ( w_cpu_write   ),
        .i_cpu_addr    ( w_cpu_addr    ),
        .i_cpu_wdata   ( w_cpu_wdata   ),
        .i_cpu_be      ( w_cpu_be      ),
        .o_cpu_ack     ( w_cpu_ack     ),
        .o_cpu_rdata   ( w_cpu_rdata   ),
        .i_host_valid  ( w_host_valid  ),
        .i_host_write  ( w_host_write  ),
        .i_host_addr   ( w_host_addr   ),
        .i_host_wdata  ( w_host_wdata  ),
        .i_host_be     ( w_host_be     ),
        .o_host_pop    ( w_host_pop    ),
        .o_host_rvalid ( w_host_rvalid ),
        .o_bus_valid   ( w_bus_valid   ),
        .o_bus_write   ( w_bus_write   ),
        .o_bus_addr    ( w_bus_addr    ),
        .o_bus_wdata   ( w_bus_wdata   ),
        .o_bus_be      ( w_bus_be      ),
        .i_bus_pop     ( w_bus_pop     ),
        .i_bus_done    ( w_bus_done    ),
        .i_bus_rvalid  ( w_bus_rvalid  ),
        .i_bus_rdata   ( w_bus_rdata   ));

    //-----------------------------------------------------------------------------------
    // Module instantiations: CPU
    //-----------------------------------------------------------------------------------
    mips32_1x2 #(
        .NUM_CORES            ( 2       ),
        .FPU_ENABLE           ( 2'b01   ),   // CP1 on core 0 only (fit)
        .SYSTEM_BUS           ( 1'b1    ),   // this top decodes the whole map
        .DCACHE_WRITE_THROUGH ( 1'b1    ),   // the host reads DDR2 behind the D-cache
        .CACHE_LINES          ( 16      ),   // 256 bytes each
        .IRQ_CTRL             ( 1'b1    ),   // interrupt masks, IPIs and CORE_RUN inside
        .CORE_RUN_RESET       ( 2'b01   ))   // core 1 held until core 0 lets it run
    u_cpu
    (   .cpu_clk  ( w_cpu_clk   ),
        .cpu_rst_n( w_cpu_rst_n ),
        .core_enable ( 2'b11       ),   // CORE_RUN (the complex's) holds core 1
        .i_HSEL   ( i_HSEL      ), .i_HADDR ( i_HADDR ), .i_HWRITE ( i_HWRITE ), .i_HSIZE ( i_HSIZE ),
        .i_HTRANS ( i_HTRANS    ), .i_HPROT ( i_HPROT ), .i_HWDATA ( i_HWDATA ),
        .i_HRDATA ( i_HRDATA    ), .i_HREADY( i_HREADY),
        .d_HSEL   ( d_HSEL      ), .d_HADDR ( d_HADDR ), .d_HWRITE ( d_HWRITE ), .d_HSIZE ( d_HSIZE ),
        .d_HTRANS ( d_HTRANS    ), .d_HPROT ( d_HPROT ), .d_HWDATA ( d_HWDATA ),
        .d_HRDATA ( d_HRDATA    ), .d_HREADY( d_HREADY),
        // SYSTEM_BUS leaves the peripheral port idle: d_* carries every data access
        .p_HSEL   ( ), .p_HWRITE ( ), .p_HTRANS ( ), .p_HSIZE ( ), .p_HADDR ( ), .p_HWDATA ( ),
        .p_HRDATA ( 32'd0 ), .p_HREADY ( 1'b1 ),
        // No interrupt lines, NMI, soft-reset or EJTAG sources in this top (FEAT-051);
        // the cores interrupt each other through the complex's IPI registers
        .hw_irq   ( {5'b0, w_doorbell} ), .nmi ( 2'b0 ), .soft_reset ( 2'b0 ), .dint ( 2'b0 ),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    gx75_ahb_ram #(.AW(12), .WRITABLE(0), .INIT_FILE("../sw/fw/boot_rom.hex")) u_boot_rom
    (   .clk ( w_cpu_clk ), .rst_n ( w_cpu_rst_n ),
        .i_HSEL ( w_i_rom ), .i_HTRANS ( i_HTRANS ), .i_HADDR ( i_HADDR ), .i_HRDATA ( w_rom_i_rdata ),
        .d_HSEL ( w_d_rom ), .d_HWRITE ( d_HWRITE ), .d_HTRANS ( d_HTRANS ), .d_HSIZE ( d_HSIZE ),
        .d_HADDR ( d_HADDR ), .d_HWDATA ( d_HWDATA ), .d_HREADY ( d_HREADY ),
        .d_HRDATA ( w_rom_d_rdata ), .d_HREADYOUT ( w_rom_d_ready ));

    gx75_ahb_ram #(.AW(15), .WRITABLE(1), .INIT_FILE("")) u_prog_ram
    (   .clk ( w_cpu_clk ), .rst_n ( w_cpu_rst_n ),
        .i_HSEL ( w_i_ram ), .i_HTRANS ( i_HTRANS ), .i_HADDR ( i_HADDR ), .i_HRDATA ( w_ram_i_rdata ),
        .d_HSEL ( w_d_ram ), .d_HWRITE ( d_HWRITE ), .d_HTRANS ( d_HTRANS ), .d_HSIZE ( d_HSIZE ),
        .d_HADDR ( d_HADDR ), .d_HWDATA ( d_HWDATA ), .d_HREADY ( d_HREADY ),
        .d_HRDATA ( w_ram_d_rdata ), .d_HREADYOUT ( w_ram_d_ready ));

    gx75_mailbox u_mailbox
    (   .clk ( w_cpu_clk ), .rst_n ( w_cpu_rst_n ),
        .HSEL ( w_d_mb ), .HWRITE ( d_HWRITE ), .HTRANS ( d_HTRANS ), .HADDR ( d_HADDR ),
        .HWDATA ( d_HWDATA ), .HREADY ( d_HREADY ), .HRDATA ( w_mb_rdata ), .HREADYOUT ( w_mb_ready ),
        .o_doorbell ( w_doorbell ),
        .h_clk ( w_core_clk ), .h_addr ( w_mb_haddr ), .h_we ( w_mb_hwe ), .h_wdata ( w_mb_hwdata ),
        .h_q ( w_mb_hq ));

    gx75_ddr2_csr u_ddr2_csr
    (   .clk ( w_cpu_clk ), .rst_n ( w_cpu_rst_n ),
        .HSEL ( w_d_csr ), .HWRITE ( d_HWRITE ), .HTRANS ( d_HTRANS ), .HADDR ( d_HADDR ),
        .HWDATA ( d_HWDATA ), .HREADY ( d_HREADY ), .HRDATA ( w_csr_rdata ), .HREADYOUT ( w_csr_ready ),
        .o_own       ( w_cpu_ddr_own      ),
        .o_phase     ( w_cpu_ddr_phase    ),
        .o_cfg       ( w_cpu_ddr_cfg      ),
        .o_run_tgl   ( w_cpu_ddr_run_tgl  ),
        .i_hist      ( w_ddr_status[1023:0] ),
        .i_events    ( w_ddr_events       ),
        .i_state     ( {w_ddr_phase_busy, w_ddr_locked, w_ddr_init_done} ),
        .i_phase_now ( w_ddr_phase_now    ));

    gx75_ahb_ddr2 u_ahb_ddr2
    (   .i_clk ( w_cpu_clk ), .i_rst_n ( w_cpu_rst_n ),
        .HSEL ( w_d_dd ), .HWRITE ( d_HWRITE ), .HTRANS ( d_HTRANS ), .HSIZE ( d_HSIZE ),
        .HADDR ( w_d_dd_addr ), .HWDATA ( d_HWDATA ), .HREADY ( d_HREADY ),
        .HRDATA ( w_dd_rdata ), .HREADYOUT ( w_dd_ready ),
        .clk0 ( w_ddr_clk0 ), .i_rst0_n ( w_ddr_locked ),
        .o_req ( w_cpu_req ), .o_write ( w_cpu_write ), .o_addr ( w_cpu_addr ),
        .o_wdata ( w_cpu_wdata ), .o_be ( w_cpu_be ), .i_ack ( w_cpu_ack ), .i_rdata ( w_cpu_rdata ));

    // Data-phase multiplexing: the slave chosen when each address phase was accepted
    assign i_HRDATA = (r_i_sel == 2'd1) ? w_rom_i_rdata : (r_i_sel == 2'd2) ? w_ram_i_rdata : 32'd0;
    assign i_HREADY = 1'b1;
    assign d_HRDATA = (r_d_sel == 3'd1) ? w_rom_d_rdata : (r_d_sel == 3'd2) ? w_ram_d_rdata :
                      (r_d_sel == 3'd3) ? w_mb_rdata    : (r_d_sel == 3'd4) ? w_dd_rdata    :
                      (r_d_sel == 3'd5) ? w_csr_rdata   : 32'd0;
    assign d_HREADY = (r_d_sel == 3'd1) ? w_rom_d_ready : (r_d_sel == 3'd2) ? w_ram_d_ready :
                      (r_d_sel == 3'd3) ? w_mb_ready    : (r_d_sel == 3'd4) ? w_dd_ready    :
                      (r_d_sel == 3'd5) ? w_csr_ready   : 1'b1;

    always @(posedge w_cpu_clk or negedge w_cpu_rst_n) begin
        if (!w_cpu_rst_n) begin
            r_i_sel <= 2'd0;
            r_d_sel <= 3'd0;
        end
        else begin
            if (i_HSEL && i_HTRANS[1])
                r_i_sel <= w_i_rom ? 2'd1 : w_i_ram ? 2'd2 : 2'd0;
            if (d_HREADY)
                r_d_sel <= !(d_HSEL && d_HTRANS[1]) ? 3'd0 :
                           w_d_rom ? 3'd1 : w_d_ram ? 3'd2 : w_d_mb ? 3'd3 : w_d_dd ? 3'd4 :
                           w_d_csr ? 3'd5 : 3'd0;
        end
    end

    always @(posedge w_cpu_clk)
        r_cpu_rst <= {r_cpu_rst[1:0], w_cpu_run & w_pll_locked};

    gx75_bar0_regs u_bar0
    (   .i_clk           ( w_core_clk           ),
        .i_rst_n         ( w_core_rst_n         ),
        .i_address       ( w_bar0_address       ),
        .i_read          ( w_bar0_read          ),
        .i_write         ( w_bar0_write         ),
        .i_writedata     ( w_bar0_writedata     ),
        .i_byteenable    ( w_bar0_byteenable    ),
        .o_readdata      ( w_bar0_readdata      ),
        .o_readdatavalid ( w_bar0_readdatavalid ),
        .o_waitrequest   ( w_bar0_waitrequest   ),
        .i_test_out      ( w_test_out           ),
        .o_gp            ( w_gp                 ),
        .o_writes        ( w_bar0_writes        ),
        .o_reads         ( w_bar0_reads         ),
        .o_ddr_op_ctl    ( w_ddr_op_ctl         ),
        .o_ddr_op_wdata  ( w_ddr_op_wdata       ),
        .o_ddr_cfg       ( w_host_ddr_cfg       ),
        .o_ddr_phase     ( w_host_ddr_phase     ),
        .o_ddr_take      ( w_host_ddr_take      ),
        .i_ddr_page      ( w_ddr_page           ),
        .o_cpu_run       ( w_cpu_run            ),
        .o_gxb_vod       ( w_gxb_vod            ),
        .o_gxb_preemp    ( w_gxb_preemp         ),
        .o_gxb_wr_tgl    ( w_gxb_wr_tgl         ),
        .o_gxb_rd_tgl    ( w_gxb_rd_tgl         ),
        .i_gxb_status    ( w_gxb_status         ),
        .o_mb_addr       ( w_mb_haddr           ),
        .o_mb_we         ( w_mb_hwe             ),
        .o_mb_wdata      ( w_mb_hwdata          ),
        .i_mb_q          ( w_mb_hq              ),
        .o_ddr_run_tgl   ( w_host_ddr_run_tgl   ),
        .o_ddr_op_tgl    ( w_ddr_op_tgl         ),
        .i_ddr_status    ( w_ddr_status         ),
        .i_ddr_events    ( w_ddr_events         ),
        .i_ddr_state     ( {4'd0, w_cpu_ddr_ctl, w_ddr_phase_busy, w_ddr_locked, w_ddr_init_done} ),
        .i_ddr_phase_now ( w_ddr_phase_now      ));

    //-----------------------------------------------------------------------------------
    // Module instantiations: JTAG debug register
    //-----------------------------------------------------------------------------------
    gx75_jtag_debug
    #(  .W  ( 384 ),
        .CW ( 8   ),
        .OW ( 8   ))
    u_debug
    (   .i_clk     ( I_CLK_J10 ),
        .i_rst_n   ( w_rst_n   ),
        .i_status  ( w_status  ),
        .o_cmd     ( w_cmd     ),
        .o_cfg     ( w_cfg     ),
        .o_op      ( w_op      ),
        .o_op_data ( w_op_data ));

    //-----------------------------------------------------------------------------------
    // Combinational logic
    //-----------------------------------------------------------------------------------
    assign w_status = { 16'd0,
                        w_bar0_reads,
                        w_bar0_writes,
                        1'b0, r_ddr_s2, r_seen_l0, r_pst_s2,
                        r_test_s2,
                        w_cnt_core,
                        BUILD_TAG,
                        8'd0, r_free_gray,
                        w_cfg,
                        8'd0, r_seen, 1'b0, r_in_s2,
                        w_cnt_user,
                        w_cnt_aa12,
                        w_cnt_m21,
                        r_windows,
                        MAGIC };

    assign O_LED4 = w_cfg[4] ? w_cfg[0] : w_hb_m21;
    assign O_LED5 = w_cfg[4] ? w_cfg[1] : (r_test_s2[4:0] == LTSSM_L0);
    assign O_LED6 = w_cfg[4] ? w_cfg[2] : r_free[24];
    assign O_LED7 = w_cfg[4] ? w_cfg[3] : w_hb_core;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge I_CLK_J10) begin
        r_por       <= {r_por[2:0], 1'b1};
        r_free      <= r_free + 32'd1;
        r_free_gray <= r_free[31:8] ^ (r_free[31:8] >> 1);
        r_win_cnt   <= r_win_cnt + 24'd1;
        r_window    <= &r_win_cnt;
        if (r_window)
            r_windows <= r_windows + 32'd1;
        r_in_s1   <= {I_PCIE_RST, I_K3, I_K2};
        r_in_s2   <= r_in_s1;
        r_seen    <= r_seen | {r_in_s2[2], ~r_in_s2[2], ~r_in_s2[1], ~r_in_s2[0]};
        r_test_s1 <= w_test_out;
        r_test_s2 <= r_test_s1;
        r_pst_s1  <= {w_reconfig_busy, w_pll_locked, w_core_rst_n};
        r_pst_s2  <= r_pst_s1;
        r_seen_l0 <= r_seen_l0 | (r_test_s2[4:0] == LTSSM_L0);
        r_ddr_s1  <= {w_ddr_locked, w_ddr_init_done};
        r_ddr_s2  <= r_ddr_s1;
    end

endmodule : gx75_bringup_top
`default_nettype wire
