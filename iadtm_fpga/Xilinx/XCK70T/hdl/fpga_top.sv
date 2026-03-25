`timescale 1ns / 1ps
//============================================================================
// HVS HYVISION PCIE-OPT01 REV F — XC7K70TFBG676-1 (or -2)
// Integrated Top-Level: PCIe Gen2 x4 + DDR2 256MB + SFP Optical
//
// Subsystems:
//   1. MIG DDR2  — Native interface, from mig_b.prj
//   2. PCIe      — 7 Series Gen2 x4, GTX Quad 116
//   3. SFP       — gtwizard_0 CPRI 2.5 Gbps, GTX Quad 115
//
// Clock plan:
//   200 MHz diff (AA10/AB10) → MIG directly ("No Buffer", MIG does IBUFDS)
//   50 MHz SE    (D24)       → IBUF → GTX stable/DRP clock
//   156.25 MHz   (H6/H5)    → GTX Quad 115 REFCLK (inside gtwizard_0)
//   100 MHz      (D6/D5)    → PCIe REFCLK (IBUFDS_GTE2 in this module)
//
// Prerequisites — generate these IPs in Vivado:
//   1. mig_7series_0  — Import mig_b.prj
//   2. pcie_7x_0      — 7 Series PCIe Gen2 x4
//   3. gtwizard_0     — Import gtwizard_0.xci (CPRI, 2.5 Gbps, Quad 115)
// Also add:
//   4. gtwizard_0_exdes_modified.v  (patched, no internal IBUFDS/clk_wiz)
//   5. gtwizard_0_gt_frame_gen.v
//   6. gtwizard_0_gt_frame_check.v
//   7. gt_rom_init_tx.dat, gt_rom_init_rx.dat
//
// NOTE: clk_wiz_0 is NOT needed — the 50 MHz clock feeds the GTX
//       stable clock directly (STABLE_CLOCK_PERIOD = 20 ns).
//============================================================================

module top_pcie_ddr2_sfp (

    // ----------------------------------------------------------------
    // Clock Inputs
    // ----------------------------------------------------------------
    input  wire        sys_clk_50m,          // 50 MHz SE (D24)
    input  wire        sys_clk_200m_p,       // 200 MHz LVDS (AA10)
    input  wire        sys_clk_200m_n,       // 200 MHz LVDS (AB10)

    // ----------------------------------------------------------------
    // DDR2 Physical Interface — 2x K4T1G16, 32-bit
    // ----------------------------------------------------------------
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

    // ----------------------------------------------------------------
    // PCIe Gen2 x4 (GTX Quad 116)
    // ----------------------------------------------------------------
    input  wire        pcie_refclk_p,        // 100 MHz (D6)
    input  wire        pcie_refclk_n,        //         (D5)
    input  wire        pcie_perst_n,
    input  wire [3:0]  pcie_rxp,
    input  wire [3:0]  pcie_rxn,
    output wire [3:0]  pcie_txp,
    output wire [3:0]  pcie_txn,

    // ----------------------------------------------------------------
    // SFP Optical (GTX Quad 115)
    // ----------------------------------------------------------------
    input  wire        sfp_refclk_p,         // 156.25 MHz (H6)
    input  wire        sfp_refclk_n,         //             (H5)
    input  wire [3:0]  sfp_rxp,
    input  wire [3:0]  sfp_rxn,
    output wire [3:0]  sfp_txp,
    output wire [3:0]  sfp_txn,

    // SFP cage control — upper cage
    input  wire        sfp_upper_tx_fault,   // A9
    output wire        sfp_upper_tx_disable, // B9
    input  wire        sfp_upper_los,        // C11

    // SFP cage control — lower cage
    input  wire        sfp_lower_tx_fault,   // C12
    output wire        sfp_lower_tx_disable, // E12
    input  wire        sfp_lower_los,        // C14

    // ----------------------------------------------------------------
    // User I/O
    // ----------------------------------------------------------------
    output wire [7:0]  led_smd,              // SMD LEDs, active high
    output wire        led_red1,             // DIP LEDs, active low
    output wire        led_yellow1,
    output wire        led_red2,
    output wire        led_yellow2,
    input  wire        sw1,                  // DIP switch 1 (D19)
    input  wire        sw2                   // DIP switch 2 (C19) — MIG sys_rst
);

    // ================================================================
    // Internal Signals — Clocks
    // ================================================================
    wire        clk_50m;                     // 50 MHz buffered
    wire        pcie_refclk;                 // 100 MHz PCIe (buffered)

    // ================================================================
    // Internal Signals — MIG Native Interface
    // ================================================================
    wire         mig_ui_clk;
    wire         mig_ui_clk_sync_rst;
    wire         mig_init_calib_complete;
    wire         mig_mmcm_locked;
    // Native app interface signals         //-------------------------------------------
    reg  [  2:0] app_cmd;
    reg  [ 27:0] app_addr;
    reg          app_en;
    wire         app_rdy;
    // Write data is not used in this example, but you can connect it to your logic or a debug core like Chipscope/ILA.
    reg  [127:0] app_wdf_data;
    reg  [ 15:0] app_wdf_mask;
    reg          app_wdf_wren;
    reg          app_wdf_end;               //  Indicates last beat of write burst
    wire         app_wdf_rdy;               // Write data ready
    // Read data                            //-------------------------------------------
    wire [127:0] app_rd_data;               // From MIG ddr2_dq input
    wire         app_rd_data_valid;         // From MIG indicates read data is valid
    wire         app_rd_data_end;           // From MIG indicates last beat of read burst
    // Internal Signals — PCIe              //-------------------------------------------
    wire         pcie_user_clk;             // From GTX Quad 116 user_clk_out
    wire         pcie_user_reset;           // From GTX Quad 116 user_reset_out
    wire         pcie_user_lnk_up;          // From GTX Quad 116 user_lnk_up
    // AXI Stream interface to/from PCIe DMA//-------------------------------------------
    wire [63:0] m_axis_tx_tdata;            // To GTX Quad 116 s_axis_tx_tdata
    wire [7:0]  m_axis_tx_tkeep;
    wire        m_axis_tx_tvalid;
    wire        m_axis_tx_tready;
    wire        m_axis_tx_tlast;
    // AXI Stream interface from PCIe DMA engine
    wire [63:0] s_axis_rx_tdata;
    wire [7:0]  s_axis_rx_tkeep;
    wire        s_axis_rx_tvalid;
    wire        s_axis_rx_tready;
    wire        s_axis_rx_tlast;

    wire        pcie_cfg_interrupt;
    wire        pcie_cfg_interrupt_rdy;

    // ================================================================
    // Internal Signals — SFP
    // ================================================================
    wire        sfp_track_data;              // All lanes locked & matched
    wire [1:0]  sfp_led_r;                   // From GTX example: ~LOS
    wire [1:0]  sfp_led_g;                   // From GTX example: track status

    // Heartbeat
    reg  [26:0] heartbeat_cnt = 0;

    // ================================================================
    // Clock Infrastructure
    // ================================================================
    // 50 MHz single-ended → buffered (for GTX stable clock + general logic)
    IBUF u_ibuf_50m
    (
        .I              (sys_clk_50m),
        .O              (clk_50m));


    // ================================================================
    // Bridge Placeholder — PCIe ↔ DDR2 (Native)
    // ================================================================

    always @(*) begin
        app_cmd      = 3'b000;
        app_addr     = 28'd0;
        app_en       = 1'b0;
        app_wdf_data = 128'd0;
        app_wdf_mask = 16'h0000;
        app_wdf_wren = 1'b0;
        app_wdf_end  = 1'b0;
    end

    assign m_axis_tx_tdata    = 64'd0;
    assign m_axis_tx_tkeep    = 8'd0;
    assign m_axis_tx_tvalid   = 1'b0;
    assign m_axis_tx_tlast    = 1'b0;
    assign s_axis_rx_tready   = 1'b1;
    assign pcie_cfg_interrupt = 1'b0;

    // ================================================================
    // LED Status
    // ================================================================
    //
    // SMD LEDs (active high):
    //   [0] D5  (D26) = DDR2 calibration complete
    //   [1] D3  (D25) = PCIe link up
    //   [2] D6  (C26) = MIG MMCM locked
    //   [3] D4  (C21) = Heartbeat (~0.75 Hz)
    //   [4] D8  (G25) = SFP track data (all lanes locked)
    //   [5] D7  (F25) = SFP signal present (upper cage, ~LOS)
    //   [6] D10 (E26) = SFP data lock (upper, from led_g)
    //   [7] D9  (E25) = SFP data lock (lower, from led_g)
    //
    // DIP LEDs (active low):
    //   red1    (E15) = DDR2 calibration complete
    //   yellow1 (E16) = PCIe link up
    //   red2    (E17) = SFP track data
    //   yellow2 (E18) = Heartbeat

    always @(posedge mig_ui_clk) begin
        if (mig_ui_clk_sync_rst)
            heartbeat_cnt <= 27'd0;
        else
            heartbeat_cnt <= heartbeat_cnt + 27'd1;
    end

    assign led_smd[0] = mig_init_calib_complete;
    assign led_smd[1] = pcie_user_lnk_up;
    assign led_smd[2] = mig_mmcm_locked;
    assign led_smd[3] = heartbeat_cnt[26];
    assign led_smd[4] = sfp_track_data;
    assign led_smd[5] = ~sfp_led_r[0];               // led_r is active-low in exdes
    assign led_smd[6] = ~sfp_led_g[0];               // led_g is active-low in exdes
    assign led_smd[7] = ~sfp_led_g[1];

    assign led_red1    = ~mig_init_calib_complete;
    assign led_yellow1 = ~pcie_user_lnk_up;
    assign led_red2    = ~sfp_track_data;
    assign led_yellow2 = ~heartbeat_cnt[26];


    // 200 MHz differential:
    // Goes directly to MIG sys_clk_p/n. MIG "No Buffer" mode does
    // its own IBUFGDS internally. Do NOT add another buffer here.

    // 156.25 MHz SFP reference clock:
    // Goes directly into gtwizard_0_exdes → gtwizard_0 IP which
    // contains its own IBUFDS_GTE2 for the MGTREFCLK pins.

    // 100 MHz PCIe reference clock (GTX dedicated buffer)
    IBUFDS_GTE2 u_pcie_refclk_buf
    (   //------------------------------------------------//----------------------------
        //
        //------------------------------------------------//----------------------------
        .O     ( pcie_refclk        ),
        .ODIV2 (                    ),
        .I     ( pcie_refclk_p      ),
        .IB    ( pcie_refclk_n      ),
        .CEB   ( 1'b0               ));

    // MIG DDR2 Controller — Native Interface
    mig_7series_0 u_mig
    (   //-------------------------------------------------//----------------------------
        // System clock / Reset                            // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .sys_clk_p              ( sys_clk_200m_p        ), // [ I][ 1] Differential system clock positive
        .sys_clk_n              ( sys_clk_200m_n        ), // [ I][ 1] Differential system clock negative
        .sys_rst                ( sw2                   ), // [ I][ 1] System reset 
        //-------------------------------------------------//----------------------------
        // DDR2 physical                                   // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .ddr2_addr              ( ddr2_addr             ), // [ O][13] DDR2 address
        .ddr2_ba                ( ddr2_ba               ), // [ O][ 3] DDR2 bank address
        .ddr2_cas_n             ( ddr2_cas_n            ), // [ O][ 1] DDR2 column address strobe
        .ddr2_ck_p              ( ddr2_ck_p             ), // [ O][ 2] DDR2 differential clock positive
        .ddr2_ck_n              ( ddr2_ck_n             ), // [ O][ 2] DDR2 differential clock negative
        .ddr2_cke               ( ddr2_cke              ), // [ O][ 2] DDR2 clock enable
        .ddr2_cs_n              ( ddr2_cs_n             ), // [ O][ 2] DDR2 chip select
        .ddr2_dm                ( ddr2_dm               ), // [ O][ 2] DDR2 data mask
        .ddr2_dq                ( ddr2_dq               ), // [IO][16] DDR2 data
        .ddr2_dqs_p             ( ddr2_dqs_p            ), // [IO][ 2] DDR2 data strobe positive
        .ddr2_dqs_n             ( ddr2_dqs_n            ), // [IO][ 2] DDR2 data strobe negative
        .ddr2_odt               ( ddr2_odt              ), // [ O][ 2] DDR2 on-die termination
        .ddr2_ras_n             ( ddr2_ras_n            ), // [ O][ 1] DDR2 row address strobe
        .ddr2_we_n              ( ddr2_we_n             ), // [ O][ 1] DDR2 write enable
        //-------------------------------------------------//----------------------------
        // Native app interface                            // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .app_addr               ( app_addr              ), // [ I][28] Application address
        .app_cmd                ( app_cmd               ), // [ I][ 3] Application command (0 = NOP, 1 = Read, 2 = Write, 3 = Reserved)
        .app_en                 ( app_en                ), // [ I][ 1] Application enable
        .app_rdy                ( app_rdy               ), // [ O][ 1] Application ready
        .app_wdf_data           ( app_wdf_data          ), // [ I][16] Write data
        .app_wdf_end            ( app_wdf_end           ), // [ I][ 1] Write data end
        .app_wdf_mask           ( app_wdf_mask          ), // [ I][16] Write data mask
        .app_wdf_wren           ( app_wdf_wren          ), // [ I][ 1] Write data enable
        .app_wdf_rdy            ( app_wdf_rdy           ), // [ O][ 1] Write data ready
        .app_rd_data            ( app_rd_data           ), // [ O][16] Read data
        .app_rd_data_end        ( app_rd_data_end       ), // [ O][ 1] Read data end
        .app_rd_data_valid      ( app_rd_data_valid     ), // [ O][ 1] Read data valid
        //-------------------------------------------------//----------------------------
        // System commands (not used)                      // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .app_sr_req             ( 1'b0                  ), // [ I][ 1] Self-refresh request
        .app_ref_req            ( 1'b0                  ), // [ I][ 1] Refresh request
        .app_zq_req             ( 1'b0                  ), // [ I][ 1] ZQ calibration request
        .app_sr_active          (                       ), // [ O][ 1] Self-refresh active
        .app_ref_ack            (                       ), // [ O][ 1] Refresh acknowledge
        .app_zq_ack             (                       ), // [ O][ 1] ZQ calibration acknowledge
        //-------------------------------------------------//----------------------------
        // Clock, reset, status                            // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .ui_clk                 ( mig_ui_clk            ), // [ O][ 1] User interface clock
        .ui_clk_sync_rst        ( mig_ui_clk_sync_rst   ), // [ O][ 1] User interface clock domain reset
        .init_calib_complete    ( mig_init_calib_complete),// [ O][ 1] Initialization and calibration complete
        .mmcm_locked            ( mig_mmcm_locked       ));// [ O][ 1] MMCM lock status


    // PCIe Gen2 x4 Endpoint (GTX Quad 116)
    pcie_7x_0 u_pcie
    (   //-------------------------------------------------//----------------------------
        // PCIe serial interface                           // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .pci_exp_txp            ( pcie_txp              ), //
        .pci_exp_txn            ( pcie_txn              ), //
        .pci_exp_rxp            ( pcie_rxp              ), //
        .pci_exp_rxn            ( pcie_rxn              ), //
        //-------------------------------------------------//----------------------------
        // System signals                                  // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .sys_clk                ( pcie_refclk           ), // [I][ 1] System clock (100 MHz)
        .sys_rst_n              ( pcie_perst_n          ), // [I][ 1] System reset, active low
        //-------------------------------------------------//----------------------------
        // User interface signals                          // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .user_clk_out           ( pcie_user_clk         ), // [O][ 1] User clock output (100 MHz)
        .user_reset_out         ( pcie_user_reset       ), // [O][ 1] User reset output, active high
        .user_lnk_up            ( pcie_user_lnk_up      ), // [O][ 1] User link up status
        //-------------------------------------------------//----------------------------
        // AXI Stream interface to DMA engine              // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .s_axis_tx_tdata        ( m_axis_tx_tdata       ), // [I][64] AXI Stream transmit data
        .s_axis_tx_tkeep        ( m_axis_tx_tkeep       ), // [I][ 8] AXI Stream transmit byte enable
        .s_axis_tx_tvalid       ( m_axis_tx_tvalid      ), // [I][ 1] AXI Stream transmit valid
        .s_axis_tx_tready       ( m_axis_tx_tready      ), // [O][ 1] AXI Stream transmit ready
        .s_axis_tx_tlast        ( m_axis_tx_tlast       ), // [I][ 1] AXI Stream transmit last
        .s_axis_tx_tuser        (  4'd0                 ), // [I][ 4] AXI Stream transmit user
        //-------------------------------------------------//----------------------------
        // AXI Stream interface from DMA engine            // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .m_axis_rx_tdata        ( s_axis_rx_tdata       ), // [O][64] AXI Stream receive data
        .m_axis_rx_tkeep        ( s_axis_rx_tkeep       ), // [O][ 8] AXI Stream receive byte enable
        .m_axis_rx_tvalid       ( s_axis_rx_tvalid      ), // [O][ 1] AXI Stream receive valid
        .m_axis_rx_tready       ( s_axis_rx_tready      ), // [I][ 1] AXI Stream receive ready
        .m_axis_rx_tlast        ( s_axis_rx_tlast       ), // [O][ 1] AXI Stream receive last
        .m_axis_rx_tuser        (                       ), // [O][ 4] AXI Stream receive user
        //-------------------------------------------------//----------------------------
        // Configuration interface                         // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .cfg_interrupt          ( pcie_cfg_interrupt    ), // [I][ 1] Configuration interrupt
        .cfg_interrupt_rdy      ( pcie_cfg_interrupt_rdy), // [O][ 1] Configuration interrupt ready
        .cfg_interrupt_assert   ( 1'b0                  ), // [O][ 1] Configuration interrupt assert
        .cfg_interrupt_di       ( 8'd0                  ), // [O][ 8] Configuration interrupt data in
        .cfg_turnoff_ok         ( 1'b0                  ), // [O][ 1] Configuration turnoff OK
        .cfg_trn_pending        ( 1'b0                  ), // [O][ 1] Configuration transaction pending
        .cfg_pm_wake            ( 1'b0                  ), // [O][ 1] Configuration power management wake
        .cfg_dsn                ( 64'd0                 ), // [O][64] Configuration device serial number
        .fc_sel                 ( 3'd0                  ), // [O][ 3] Flow control select
        .tx_cfg_gnt             ( 1'b1                  ), // [O][ 1] Transmit configuration grant
        .rx_np_ok               ( 1'b1                  ), // [O][ 1] Receive non-posted OK
        .rx_np_req              ( 1'b1                  ));// [O][ 1] Receive non-posted request

    // 3. SFP Optical — GTX Quad 115 (CPRI 2.5 Gbps)
    // Uses the modified gtwizard_0_exdes with:
    //   - Internal IBUFDS/BUFG/clk_wiz removed
    //   - stable_clk_in port replaces sys_clk_p/n
    //   - STABLE_CLOCK_PERIOD = 20 (50 MHz)
    //   - 156.25 MHz REFCLK handled inside gtwizard_0 IP
    //
    // The example design transmits a CPRI test pattern and checks
    // received data. sfp_track_data goes high when all lanes lock.
    // For real applications, replace the frame_gen/frame_check with
    // your own TX/RX data path.
    gtwizard_0_exdes
    #(  //------------------------------------------------//----------------------------
        // Parmaeters                                     // Descriptions
        //------------------------------------------------//----------------------------
        .EXAMPLE_SIM_GTRESET_SPEEDUP ("TRUE"),
        .STABLE_CLOCK_PERIOD         (20)        // 50 MHz = 20 ns
    ) u_sfp
    (
        // Stable clock (50 MHz, pre-buffered)
        .stable_clk_in          (clk_50m),
        //-------------------------------------------------//----------------------------
        // SFP cage control                                // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .TX_FAULT               ({sfp_lower_tx_fault, sfp_upper_tx_fault}),
        .TX_DISABLE             ({sfp_lower_tx_disable, sfp_upper_tx_disable}),
        .LOS                    ({sfp_lower_los, sfp_upper_los}),
        //-------------------------------------------------//----------------------------
        // Status LEDs from GTX example                    // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .led_r                  ( sfp_led_r             ), // From GTX example: ~LOS
        .led_g                  ( sfp_led_g             ), // From GTX example: track status

        // 156.25 MHz GTX reference clock (H6/H5)
        .Q0_CLK1_GTREFCLK_PAD_P_IN (sfp_refclk_p),
        .Q0_CLK1_GTREFCLK_PAD_N_IN (sfp_refclk_n),

        // Track data status
        .TRACK_DATA_OUT         (sfp_track_data),

        // GTX serial lanes (Quad 115)
        .RXP_IN                 (sfp_rxp),
        .RXN_IN                 (sfp_rxn),
        .TXP_OUT                (sfp_txp),
        .TXN_OUT                (sfp_txn)
    );

endmodule