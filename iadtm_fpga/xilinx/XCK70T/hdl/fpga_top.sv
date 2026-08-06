`timescale 1ns / 1ps
//---------------------------------------------------------------------------------------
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
//---------------------------------------------------------------------------------------

module fpga_top
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        sys_clk_50m,         // 50 MHz SE (D24)
    input  wire        sys_clk_200m_p,      // 200 MHz LVDS (AA10)
    input  wire        sys_clk_200m_n,      // 200 MHz LVDS (AB10)
    //--------------------------------------//-------------------------------------------
    // DDR2 Physical Interface              // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [12:0] ddr2_addr,           // DDR2 address
    output wire [ 2:0] ddr2_ba,             // DDR2 bank address
    output wire        ddr2_cas_n,          // DDR2 column address strobe
    output wire [ 1:0] ddr2_ck_p,           // DDR2 differential clock positive
    output wire [ 1:0] ddr2_ck_n,           // DDR2 differential clock negative
    output wire        ddr2_cke,            // DDR2 clock enable
    output wire [ 1:0] ddr2_cs_n,           // DDR2 chip select
    output wire [ 3:0] ddr2_dm,             // DDR2 data mask
    inout  wire [31:0] ddr2_dq,             // DDR2 data
    inout  wire [ 3:0] ddr2_dqs_p,          // DDR2 data strobe positive
    inout  wire [ 3:0] ddr2_dqs_n,          // DDR2 data strobe negative
    output wire [ 1:0] ddr2_odt,            // DDR2 on-die termination
    output wire        ddr2_ras_n,          // DDR2 row address strobe
    output wire        ddr2_we_n,           // DDR2 write enable
    //--------------------------------------//-------------------------------------------
    // PCIe Gen2 x4 (GTX Quad 116)          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        pcie_refclk_p,       // 100 MHz (D6)
    input  wire        pcie_refclk_n,       //         (D5)
    input  wire [ 3:0] pcie_rxp,            // PCIe differential receive positive (lanes 0..3)
    input  wire [ 3:0] pcie_rxn,            // PCIe differential receive negative (lanes 0..3)
    output wire [ 3:0] pcie_txp,            // PCIe differential transmit positive (lanes 0..3)
    output wire [ 3:0] pcie_txn,            // PCIe differential transmit negative (lanes 0..3)
    //--------------------------------------//-------------------------------------------
    // SFP Optical (GTX Quad 115)
    //--------------------------------------//-------------------------------------------
    // input  wire        sfp_refclk_p,         // 156.25 MHz (H6)
    // input  wire        sfp_refclk_n,         //             (H5)
    // input  wire [ 3:0] sfp_rxp,              /
    // input  wire [ 3:0] sfp_rxn,              //
    // output wire [ 3:0] sfp_txp,              //
    // output wire [ 3:0] sfp_txn,
    // SFP cage control — upper cage
    // input  wire        sfp_upper_tx_fault,   // A9
    // output wire        sfp_upper_tx_disable, // B9
    // input  wire        sfp_upper_los,        // C11

    // // SFP cage control — lower cage
    // input  wire        sfp_lower_tx_fault,   // C12
    // output wire        sfp_lower_tx_disable, // E12
    // input  wire        sfp_lower_los,        // C14
    //--------------------------------------//-------------------------------------------
    // User I/O                             // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [ 7:0] led_smd,             // SMD LEDs, active high
    output wire        led_red1,            // DIP LEDs, active low
    output wire        led_yellow1,         // DIP LEDs, active low
    output wire        led_red2,            // DIP LEDs, active low
    output wire        led_yellow2,         // DIP LEDs, active low
    input  wire        sw1,                 // DIP switch 1 (D19)
    input  wire        sw2,                 // DIP switch 2 (C19) — MIG sys_rst
    //--------------------------------------//-------------------------------------------
    // UART0 (from periph_top)              // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        uart0_txd,           // UART0 serial transmit (assign pin in XDC)
    input  wire        uart0_rxd            // UART0 serial receive  (assign pin in XDC)
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // Buffered clocks                      //-------------------------------------------
    wire        clk_50m;                    // 50 MHz buffered
    // PCIe                                 //-------------------------------------------
    wire        pcie_refclk;                // 100 MHz PCIe (buffered)
    // DDR2                                 //-------------------------------------------
    wire         mig_ui_clk;                // From MIG user interface clock output
    wire         mig_ui_clk_sync_rst;       // From MIG user interface clock domain reset
    wire         mig_init_calib_complete;   // From MIG initialization and calibration complete
    // MIG wrapper currently exported in this project does not provide mmcm_locked.
    wire         sys_clk_200m_ibuf;         // 200 MHz differential clock after IBUFDS
    wire         sys_clk_200m;              // 200 MHz global clock after BUFG
    // Native app interface signals         //------------------------------------------
    wire [  2:0] app_cmd;                   // To MIG app_cmd input (0 = NOP, 1 = Read, 2 = Write, 3 = Reserved)
    wire [ 26:0] app_addr;                  // To MIG app_addr input
    wire         app_en;                    // To MIG app_en input
    wire         app_rdy;                   // From MIG app_rdy output
    wire [255:0] app_wdf_data;              // To MIG app_wdf_data input
    wire [ 31:0] app_wdf_mask;              // To MIG app_wdf_mask input (1 = ignore byte, 0 = write byte)
    wire         app_wdf_wren;              // To MIG app_wdf_wren input (write data enable)
    wire         app_wdf_end;               // Indicates last beat of write burst
    wire         app_wdf_rdy;               // Write data ready
    // Read data                            //-------------------------------------------
    wire [255:0] app_rd_data;               // From MIG ddr2_dq input
    wire         app_rd_data_valid;         // From MIG indicates read data is valid
    wire         app_rd_data_end;           // From MIG indicates last beat of read burst
    // Internal Signals — PCIe              //-------------------------------------------
    wire         pcie_user_clk;             // From GTX Quad 116 user_clk_out
    wire         pcie_user_reset;           // From GTX Quad 116 user_reset_out
    wire         pcie_user_lnk_up;          // From GTX Quad 116 user_lnk_up
    // AXI Stream interface to/from PCIe DMA//-------------------------------------------
    wire [ 63:0] m_axis_tx_tdata;           // To GTX Quad 116 s_axis_tx_tdata
    wire [  7:0] m_axis_tx_tkeep;           // To GTX Quad 116 s_axis_tx_tkeep
    wire         m_axis_tx_tvalid;          // To GTX Quad 116 s_axis_tx_tvalid
    wire         m_axis_tx_tready;          // From GTX Quad 116 s_axis_tx_tready
    wire         m_axis_tx_tlast;           // To GTX Quad 116 s_axis_tx_tlast
    // AXI Stream interface from PCIe DMA   //-------------------------------------------
    wire [ 63:0] s_axis_rx_tdata;           // From GTX Quad 116 m_axis_rx_tdata
    wire [  7:0] s_axis_rx_tkeep;           // From GTX Quad 116 m_axis_rx_tkeep
    wire         s_axis_rx_tvalid;          // From GTX Quad 116 m_axis_rx_tvalid
    wire         s_axis_rx_tready;          // To GTX Quad 116 m_axis_rx_tready
    wire         s_axis_rx_tlast;           // From GTX Quad 116 m_axis_rx_tlast
    // Configuration interface signals      //-------------------------------------------
    wire         pcie_cfg_interrupt;        // To GTX Quad 116 cfg_interrupt
    wire         pcie_cfg_interrupt_rdy;    // From GTX Quad 116 cfg_interrupt_rdy
    // BAR0 loopback <-> ddr_arb            //-------------------------------------------
    wire [ 63:0] bar0_fwd_tdata;            // non-BAR0 TLP data forwarded to ddr_arb
    wire [  7:0] bar0_fwd_tkeep;            // non-BAR0 TLP byte enables
    wire         bar0_fwd_tvalid;           // non-BAR0 TLP valid
    wire         bar0_fwd_tready;           // ddr_arb RX ready
    wire         bar0_fwd_tlast;            // non-BAR0 TLP last beat
    wire [ 63:0] bar0_ddr_tx_tdata;         // ddr_arb CplD data
    wire [  7:0] bar0_ddr_tx_tkeep;         // ddr_arb CplD byte enables
    wire         bar0_ddr_tx_tvalid;        // ddr_arb CplD valid
    wire         bar0_ddr_tx_tready;        // loopback TX backpressure to ddr_arb
    wire         bar0_ddr_tx_tlast;         // ddr_arb CplD last beat
    // PCIe AXI-S CDC                       //-------------------------------------------
    wire        pcie_rx_fifo_full;          // FIFO full   (pcie_user_clk) → bar0_fwd_tready
    wire        pcie_rx_fifo_empty;         // FIFO empty  (cpu_clk)
    wire [72:0] pcie_rx_fifo_rdat;          // FIFO read data {tdata[63:0], tkeep[7:0], tlast}
    wire [63:0] cdc_rx_tdata;               // cpu_clk RX data
    wire [ 7:0] cdc_rx_tkeep;               // cpu_clk RX byte enables
    wire        cdc_rx_tvalid;              // cpu_clk RX valid (= ~pcie_rx_fifo_empty)
    wire        cdc_rx_tready;              // cpu_clk RX ready (from ddr_arb)
    wire        cdc_rx_tlast;               // cpu_clk RX last beat
    // TX: ddr_arb (cpu_clk) -> bar0_lb     //-------------------------------------------
    wire        pcie_tx_fifo_full;          // FIFO full   (cpu_clk) → bar0_ddr_tx_tready
    wire        pcie_tx_fifo_empty;         // FIFO empty  (pcie_user_clk)
    wire [72:0] pcie_tx_fifo_rdat;          // FIFO read data {tdata[63:0], tkeep[7:0], tlast}
    wire [63:0] cdc_tx_tdata;               // pcie_user_clk TX data
    wire [ 7:0] cdc_tx_tkeep;               // pcie_user_clk TX byte enables
    wire        cdc_tx_tvalid;              // pcie_user_clk TX valid (= ~pcie_tx_fifo_empty)
    wire        cdc_tx_tready;              // pcie_user_clk TX ready (from bar0_lb)
    wire        cdc_tx_tlast;               // pcie_user_clk TX last beat
    // Internal Signals — SFP               //-------------------------------------------
    wire        sfp_track_data;             // All lanes locked & matched
    wire [  1:0] sfp_led_r;                 // From GTX example: ~LOS
    wire [  1:0] sfp_led_g;                 // From GTX example: track status
    // Heartbeat                            //-------------------------------------------
    reg  [ 26:0] heartbeat_cnt = 0;         // ~0.75 Hz heartbeat for LED status
    // CPU Complex (mips32_1x2, 2 cores)    //-------------------------------------------
    wire        cpu_clk;                    // CPU clock (MMCM 100 MHz, independent of MIG)
    wire        cpu_rstn;                   // CPU reset, active low
    // CPU MMCM                             //-------------------------------------------
    wire        cpu_mmcm_clkfb;             // MMCM feedback path
    wire        cpu_mmcm_clkout0;           // MMCM raw 100 MHz output (pre-BUFG)
    wire        cpu_mmcm_clk;               // 100 MHz buffered CPU clock
    wire        cpu_mmcm_locked;            // MMCM PLL lock indicator
    reg  [ 1:0] cpu_rstn_sync = 2'b00;      // 2-FF reset deassertion synchronizer (cpu_mmcm_clk domain)
    // Instruction-bus AHB master           //-------------------------------------------
    wire        cpu_i_HSEL;                 // HSEL=1 for selected slave, 0 for not selected
    wire        cpu_i_HWRITE;               // HWRITE=1 for write, 0 for read
    wire [ 1:0] cpu_i_HTRANS;               // HTRANS[1:0] = 00 IDLE, 01 BUSY, 10 NONSEQ, 11 SEQ
    wire [ 2:0] cpu_i_HSIZE;                // HSIZE[2:0] = 000=8-bit, 001=16-bit, 010=32-bit, etc. (byte-addressed)
    wire [ 3:0] cpu_i_HPROT;                // HPROT[3] = 1 for privileged access, 0 for user access (not used in this design, tied to 0)
    wire [31:0] cpu_i_HADDR;                // HADDR[31:0] byte address
    wire [31:0] cpu_i_HWDATA;               // HWDATA[31:0] write data (from CPU to slave)
    wire [31:0] cpu_i_HRDATA;               // HRDATA[31:0] read data (from slave to CPU)
    wire        cpu_i_HREADY;               // HREADY=1 indicates previous transfer complete and bus ready for next transfer
    // Data DDR AHB master                  //-------------------------------------------
    wire        cpu_d_HSEL;                 // HSEL=1 for selected slave, 0 for not selected
    wire        cpu_d_HWRITE;               // HWRITE=1 for write, 0 for read
    wire [ 1:0] cpu_d_HTRANS;               // HTRANS[1:0] = 00 IDLE, 01 BUSY, 10 NONSEQ, 11 SEQ
    wire [ 2:0] cpu_d_HSIZE;                // HSIZE[2:0] = 000=8-bit, 001=16-bit, 010=32-bit, etc. (byte-addressed)
    wire [31:0] cpu_d_HADDR;                // HADDR[31:0] byte address
    wire [31:0] cpu_d_HWDATA;               // HWDATA[31:0] write data (from CPU to slave)
    wire [31:0] cpu_d_HRDATA;               // HRDATA[31:0] read data (from slave to CPU)
    wire        cpu_d_HREADY;               // HREADY=1 indicates previous transfer complete and bus ready for next transfer
    // Peripheral AHB master                //-------------------------------------------
    wire        cpu_p_HSEL;                 // HSEL=1 for selected slave, 0 for not selected
    wire        cpu_p_HWRITE;               // HWRITE=1 for write, 0 for read
    wire [ 1:0] cpu_p_HTRANS;               // HTRANS[1:0] = 00 IDLE, 01 BUSY, 10 NONSEQ, 11 SEQ
    wire [ 2:0] cpu_p_HSIZE;                // HSIZE[2:0] = 000=8-bit, 001=16-bit, 010=32-bit, etc. (byte-addressed)
    wire [31:0] cpu_p_HADDR;                // HADDR[31:0] byte address
    wire [31:0] cpu_p_HWDATA;               // HWDATA[31:0] write data (from CPU to slave)
    wire [31:0] cpu_p_HRDATA;               // HRDATA[31:0] read data (from slave to CPU)
    wire        cpu_p_HREADY;               // HREADY=1 indicates previous transfer complete and bus ready for next transfer
    // Peripheral external I/O              //-------------------------------------------
    wire [31:0] gpio_out;                   // GPIO output data (unrouted)
    wire [31:0] gpio_oe;                    // GPIO output enable (unrouted)
    wire [31:0] gpio_in;                    // GPIO input data
    wire        timer0_irq;                 // Timer0 interrupt → cpu_irq → CPU CP0
    wire        uart0_irq;                  // UART0 RX interrupt → cpu_irq → CPU CP0
    wire [  5:0] cpu_irq;                   // hw_irq bus from periph_top to mips32_1x2
    // Instruction-bus Boot ROM mux         //-------------------------------------------
    wire [31:0] ddr_instr_HRDATA;           // DDR arbiter instruction read data
    wire        ddr_instr_HREADY;           // DDR arbiter instruction ready
    wire [31:0] boot_instr_HRDATA;          // Boot ROM instruction read data
    wire        i_boot_live;                // Address phase: boot ROM selected
    reg         i_boot_dp = 1'b0;           // Data phase:   boot ROM was selected
    // PCIe reset synchronizer              //-------------------------------------------
    reg  [1:0] pcie_rstn_sync = 2'b00;      // 2-FF synchronizer for PCIe reset, in pcie_user_clk domain
    wire pcie_rstn;                         // Synchronized active-low reset for PCIe user logic (deasserted after 2 cycles in pcie_user_clk domain)

    reg [26:0] ddr_calib_wdog = 27'd0;
    reg        ddr_calib_fail_r = 1'b0;




    

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // DDR shared access — CPU + PCIe connected via ddr_arb (u_ddr_arb below) //----------
    assign pcie_cfg_interrupt = 1'b0;               // Tie off PCIe interrupt (replace with your own interrupt logic)
    // SFP block is currently disabled, so force deterministic status signals.
    assign sfp_track_data      = 1'b0;
    assign sfp_led_r           = 2'b11;
    assign sfp_led_g           = 2'b11;
    // LED Status - SMD LEDs (active high)          //-----------------------------------
    assign led_smd[0] = mig_init_calib_complete;    // D5  (D26) DDR2 calibration complete
    assign led_smd[1] = pcie_user_lnk_up;           // D3  (D25) PCIe link up
    assign led_smd[2] = ~mig_ui_clk_sync_rst;       // D6  (C26) MIG UI clock domain out of reset
    assign led_smd[3] = heartbeat_cnt[26];          // D4  (C21) Heartbeat (~0.75 Hz)
    assign led_smd[4] = ddr_calib_fail_r;           // D8  (G25) DDR calibration watchdog (silent-fail indicator)
    assign led_smd[5] = ~sfp_led_r[0];              // D7  (F25) SFP signal present (upper cage, ~LOS)
    assign led_smd[6] = ~sfp_led_g[0];              // D10 (E26) SFP data lock (upper, from led_g)
    assign led_smd[7] = ~sfp_led_g[1];              // D9  (E25) SFP data lock (lower, from led_g)    
    // DIP LEDs (active low)                        //-----------------------------------
    assign led_red1    = ~mig_init_calib_complete;  // red1    (E15) DDR2 calibration complete
    assign led_yellow1 = ~pcie_user_lnk_up;         // yellow1 (E16) PCIe link up
    assign led_red2    = ~sfp_track_data;           // red2    (E17) SFP track data
    assign led_yellow2 = ~heartbeat_cnt[26];        // yellow2 (E18) Heartbeat

    assign gpio_in = {31'd0, sw1};              // gpio_in[0] = sw1 (D19); read via periph_top GPIO offset 0x08
    assign i_boot_live = cpu_i_HSEL && cpu_i_HTRANS[1] && (cpu_i_HADDR[31:16] == 16'h1FC0);
    assign cpu_i_HRDATA = i_boot_dp ? boot_instr_HRDATA : ddr_instr_HRDATA;
    assign cpu_i_HREADY = i_boot_dp ? 1'b1              : ddr_instr_HREADY;
    assign pcie_rstn = pcie_rstn_sync[1];         // Synchronised active-low PCIe reset
    // CPU clock / reset — MMCM-derived 100 MHz, independent of MIG ui_clk //------------
    // cpu_rstn asserts asynchronously when MMCM loses lock; deasserts synchronously
    // (2-FF) after MMCM re-locks AND MIG calibration is complete.
    assign cpu_clk  = cpu_mmcm_clk;               // CPU on MMCM 100 MHz (not MIG ui_clk)
    assign cpu_rstn = cpu_rstn_sync[1];           // Synchronised deassert in cpu_mmcm_clk domain
    // CPU instruction-bus — driven by ddr_arb Port 0 (u_ddr_arb below)
    // CPU peripheral-bus — driven by periph_top instance below

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    // PCIe clock-domain reset synchronizer    
    always @(posedge pcie_user_clk or posedge pcie_user_reset) begin
        if (pcie_user_reset) pcie_rstn_sync <= 2'b00;
        else                 pcie_rstn_sync <= {pcie_rstn_sync[0], 1'b1};
    end

    // Heartbeat counter — runs in cpu_mmcm_clk domain (100 MHz).
    // Resets asynchronously when MMCM loses lock (~1.34 s rollover at 100 MHz).
    always @(posedge cpu_mmcm_clk or negedge cpu_mmcm_locked) begin
        if (!cpu_mmcm_locked)
            heartbeat_cnt <= 27'd0;
        else
            heartbeat_cnt <= heartbeat_cnt + 27'd1;
    end

    always @(posedge cpu_clk or negedge cpu_rstn) begin
        if (!cpu_rstn)         i_boot_dp <= 1'b0;
        else if (cpu_i_HREADY) i_boot_dp <= i_boot_live;
    end

    // 2-FF reset deassertion synchronizer — assert when MMCM loses lock,
    // deassert after MMCM re-locks AND MIG calibration is complete.
    // NOTE: cpu_rstn_sync[0] also acts as the first-stage synchronizer for
    // mig_init_calib_complete (mig_ui_clk → cpu_mmcm_clk single-bit crossing).
    always @(posedge cpu_mmcm_clk or negedge cpu_mmcm_locked) begin
        if (!cpu_mmcm_locked)
            cpu_rstn_sync <= 2'b00;
        else
            cpu_rstn_sync <= {cpu_rstn_sync[0], mig_init_calib_complete};
    end

    // DDR calibration watchdog — cpu_mmcm_clk domain (100 MHz)
    // If mig_init_calib_complete does not assert within ~1.34 s (2^27 cycles),
    // ddr_calib_fail_r latches and drives led_smd[4] to indicate a silent DDR failure.

    always @(posedge cpu_mmcm_clk or negedge cpu_mmcm_locked) begin
        if (!cpu_mmcm_locked) begin
            ddr_calib_wdog   <= 27'd0;
            ddr_calib_fail_r <= 1'b0;
        end else if (!mig_init_calib_complete) begin
            if (&ddr_calib_wdog)
                ddr_calib_fail_r <= 1'b1;   // timeout — DDR calibration stuck
            else
                ddr_calib_wdog <= ddr_calib_wdog + 27'd1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Reset Architecture — Checklist Item 6.2
    //-----------------------------------------------------------------------------------
    // Three clock domains carry user logic in this design.  Each has a 2-FF reset
    // synchronizer that asserts asynchronously and deasserts synchronously:
    //
    //   cpu_mmcm_clk (100 MHz) — CPU complex, ddr_arb, periph_top, boot_rom_ahb
    //     Synchronizer : cpu_rstn_sync[1:0]  →  cpu_rstn (active-low)
    //     Assert        : negedge cpu_mmcm_locked  (MMCM loss-of-lock; also sw2 via MMCM.RST)
    //     Deassert      : synchronous, after mig_init_calib_complete propagates through
    //                     the 2-FF chain (first FF simultaneously synchronises the
    //                     mig_ui_clk → cpu_mmcm_clk single-bit crossing)
    //
    //   pcie_user_clk (~100 MHz) — PCIe IP user interface (ddr_arb Port 2 AXI-S source)
    //     Synchronizer : pcie_rstn_sync[1:0]  →  pcie_rstn (active-low)
    //     Assert        : posedge pcie_user_reset  (active-high output of PCIe IP)
    //     Deassert      : synchronous, after 2 pcie_user_clk cycles
    //
    //   mig_ui_clk (variable) — MIG DDR2 UI clock, internal to MIG IP only
    //     Synchronizer : mig_ui_clk_sync_rst  (active-high; generated internally by MIG)
    //     No user logic in fpga_top runs in this domain; ddr_arb uses cpu_clk (6.1).
    //
    // Board inputs:
    //   sw2 → MMCM2_BASE.RST         (async assert; resets MMCM → locked deasserts → cpu_rstn)
    //   sw2 → mig_7series_0.sys_rst  (async assert; MIG accepts async sys_rst by design)
    //   sw2 → pcie_7x_0.sys_rst_n    (active-low; sw2 high deasserts PCIe sys_rst_n)
    //   sw1 → gpio_in[0]             (polled via periph_top GPIO INPUT_STATUS, offset 0x08)
    //
    // PCIe AXI-S CDC: u_pcie_rx_cdc (pcie→cpu) and u_pcie_tx_cdc (cpu→pcie) are
    // fifo_asynchronous instances (D=73, N=32, SYNC_READ=0) that properly bridge the
    // bar0_fwd_* and bar0_ddr_tx_* AXI-Stream channels across independent clock domains.
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Moudule Instances
    //-----------------------------------------------------------------------------------
    // 50 MHz single-ended → buffered (for GTX stable clock + general logic)
    IBUF u_ibuf_50m
    (   //--------------------------------------//---------------------------------------------
        //
        //--------------------------------------//---------------------------------------------
        .I              (sys_clk_50m),
        .O              (clk_50m));

    // 156.25 MHz SFP reference clock:
    // Goes directly into gtwizard_0_exdes → gtwizard_0 IP which
    // contains its own IBUFDS_GTE2 for the MGTREFCLK pins.

    // 100 MHz PCIe reference clock (GTX dedicated buffer)
    IBUFDS_GTE2 u_pcie_refclk_buf
    (   //------------------------------------------------//----------------------------
        //
        //------------------------------------------------//----------------------------
        .O     ( pcie_refclk        ), // [O][1] Buffered output clock
        .ODIV2 (                    ), // [O][1] Buffered output clock divided by 2 (unused)
        .I     ( pcie_refclk_p      ), // [I][1] Differential clock positive (D6)
        .IB    ( pcie_refclk_n      ), // [I][1] Differential clock negative (D5)
        .CEB   ( 1'b0               ));// [I][1] Clock enable (active low, tied to 0)

    // 200 MHz differential DDR reference clock.
    // MIG's IDELAYCTRL REFCLK must be driven from a clock buffer (BUFG),
    // so use IBUFDS + BUFG instead of a GT reference clock primitive.
    IBUFDS u_ddr2_refclk_ibuf
    (   //------------------------------------------------//----------------------------
        // 
        //------------------------------------------------//----------------------------
        .I     ( sys_clk_200m_p      ), // [I][1] Differential clock positive (E6)
        .IB    ( sys_clk_200m_n      ), // [I][1] Differential clock negative (E5)
        .O     ( sys_clk_200m_ibuf   )); // [O][1] Buffered output clock

    BUFG u_ddr2_refclk_bufg
    (   .I     ( sys_clk_200m_ibuf   ), // [I][1] Buffered clock from IBUFDS
        .O     ( sys_clk_200m        ));// [O][1] Global clock for MIG and MMCM

    // CPU MMCM — 200 MHz board clock → 100.000 MHz CPU clock (independent of MIG ui_clk)
    // VCO = 200 MHz × CLKFBOUT_MULT_F(5) / DIVCLK_DIVIDE(1) = 1000 MHz (Kintex-7 max 1200 MHz)
    // CLKOUT0 = 1000 MHz / CLKOUT0_DIVIDE_F(10) = 100.000 MHz
    MMCME2_BASE
    #(  .CLKFBOUT_MULT_F    ( 5.000  ),  // VCO = 200 × 5 = 1000 MHz
        .CLKOUT0_DIVIDE_F   ( 10.000 ),  // CLKOUT0 = 1000 / 10 = 100.000 MHz
        .CLKIN1_PERIOD      ( 5.000  ),  // 200 MHz input period in ns
        .DIVCLK_DIVIDE      ( 1      ),  // No pre-division
        .CLKOUT0_DUTY_CYCLE ( 0.500  ),  // 50 % duty cycle
        .CLKOUT0_PHASE      ( 0.000  ),  // No phase offset
        .STARTUP_WAIT       ( "FALSE"))
    u_cpu_mmcm
    (   .CLKFBIN            ( cpu_mmcm_clkfb   ),  // [I][1] Feedback input
        .CLKFBOUT           ( cpu_mmcm_clkfb   ),  // [O][1] Feedback output (looped back)
        .CLKFBOUTB          (                  ),  // [O][1] Inverted feedback (unused)
        .CLKIN1             ( sys_clk_200m     ),  // [I][1] 200 MHz buffered reference
        .CLKOUT0            ( cpu_mmcm_clkout0 ),  // [O][1] 100 MHz raw (pre-BUFG)
        .CLKOUT0B           (                  ),  // [O][1] Inverted CLKOUT0 (unused)
        .CLKOUT1            (                  ),  // [O][1] Unused output 1
        .CLKOUT1B           (                  ),  // [O][1] Unused output 1 inverted
        .CLKOUT2            (                  ),  // [O][1] Unused output 2
        .CLKOUT2B           (                  ),  // [O][1] Unused output 2 inverted
        .CLKOUT3            (                  ),  // [O][1] Unused output 3
        .CLKOUT3B           (                  ),  // [O][1] Unused output 3 inverted
        .CLKOUT4            (                  ),  // [O][1] Unused output 4
        .CLKOUT5            (                  ),  // [O][1] Unused output 5
        .CLKOUT6            (                  ),  // [O][1] Unused output 6
        .LOCKED             ( cpu_mmcm_locked  ),  // [O][1] PLL lock indicator
        .PWRDWN             ( 1'b0             ),  // [I][1] Power down (deasserted)
        .RST                ( sw2              )); // [I][1] Reset (tied to board reset button)

    BUFG u_cpu_clk_bufg
    (   .I                  ( cpu_mmcm_clkout0 ),  // [I][1] 100 MHz raw MMCM output
        .O                  ( cpu_mmcm_clk     )); // [O][1] 100 MHz global clock

    mig_7series_0 u_mig
    (   //----------------------------------------------//-------------------------------
        // System clock / Reset                         // Direction, Size and Description
        //----------------------------------------------//----------------------------
        .sys_clk_i           ( sys_clk_200m          ), // [ I][ 1] Differential system clock positive
        .sys_rst             ( sw2                   ), // [ I][ 1] System reset 
        //-------------------------------------------------//----------------------------
        // DDR2 physical                                   // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .ddr2_addr           ( ddr2_addr             ), // [ O][13] DDR2 address
        .ddr2_ba             ( ddr2_ba               ), // [ O][ 3] DDR2 bank address
        .ddr2_cas_n          ( ddr2_cas_n            ), // [ O][ 1] DDR2 column address strobe
        .ddr2_ck_p           ( ddr2_ck_p             ), // [ O][ 2] DDR2 differential clock positive
        .ddr2_ck_n           ( ddr2_ck_n             ), // [ O][ 2] DDR2 differential clock negative
        .ddr2_cke            ( ddr2_cke              ), // [ O][ 2] DDR2 clock enable
        .ddr2_cs_n           ( ddr2_cs_n             ), // [ O][ 2] DDR2 chip select
        .ddr2_dm             ( ddr2_dm               ), // [ O][ 2] DDR2 data mask
        .ddr2_dq             ( ddr2_dq               ), // [IO][16] DDR2 data
        .ddr2_dqs_p          ( ddr2_dqs_p            ), // [IO][ 2] DDR2 data strobe positive
        .ddr2_dqs_n          ( ddr2_dqs_n            ), // [IO][ 2] DDR2 data strobe negative
        .ddr2_odt            ( ddr2_odt              ), // [ O][ 2] DDR2 on-die termination
        .ddr2_ras_n          ( ddr2_ras_n            ), // [ O][ 1] DDR2 row address strobe
        .ddr2_we_n           ( ddr2_we_n             ), // [ O][ 1] DDR2 write enable
        //----------------------------------------------//----------------------------
        // Native app interface                         // Direction, Size and Description
        //----------------------------------------------//----------------------------
        .app_addr            ( app_addr              ), // [ I][ 27] Application address
        .app_cmd             ( app_cmd               ), // [ I][  3] Application command (0 = NOP, 1 = Read, 2 = Write, 3 = Reserved)
        .app_en              ( app_en                ), // [ I][  1] Application enable
        .app_rdy             ( app_rdy               ), // [ O][  1] Application ready
        .app_wdf_data        ( app_wdf_data          ), // [ I][256] Write data
        .app_wdf_end         ( app_wdf_end           ), // [ I][ 1] Write data end
        .app_wdf_mask        ( app_wdf_mask          ), // [ I][ 32] Write data mask
        .app_wdf_wren        ( app_wdf_wren          ), // [ I][ 1] Write data enable
        .app_wdf_rdy         ( app_wdf_rdy           ), // [ O][ 1] Write data ready
        .app_rd_data         ( app_rd_data           ), // [ O][256] Read data
        .app_rd_data_end     ( app_rd_data_end       ), // [ O][ 1] Read data end
        .app_rd_data_valid   ( app_rd_data_valid     ), // [ O][ 1] Read data valid
        //-------------------------------------------------//----------------------------
        // System commands (not used)                      // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .app_sr_req          ( 1'b0                  ), // [ I][ 1] Self-refresh request
        .app_ref_req         ( 1'b0                  ), // [ I][ 1] Refresh request
        .app_zq_req          ( 1'b0                  ), // [ I][ 1] ZQ calibration request
        .app_sr_active       (                       ), // [ O][ 1] Self-refresh active
        .app_ref_ack         (                       ), // [ O][ 1] Refresh acknowledge
        .app_zq_ack          (                       ), // [ O][ 1] ZQ calibration acknowledge
        //-------------------------------------------------//----------------------------
        // Clock, reset, status                            // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .device_temp_i       ( 12'd0                ), // [ I][12] External device temperature (unused)
        .ui_clk              ( mig_ui_clk            ), // [ O][ 1] User interface clock
        .ui_clk_sync_rst     ( mig_ui_clk_sync_rst   ), // [ O][ 1] User interface clock domain reset
        .init_calib_complete ( mig_init_calib_complete));// [ O][ 1] Initialization and calibration complete


    // PCIe Gen2 x4 Endpoint (GTX Quad 116)
    pcie_7x_0 u_pcie
    (   //-------------------------------------------------//----------------------------
        // PCIe serial interface                           // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .pci_exp_txp         ( pcie_txp              ), // [O][ 4] PCIe differential transmit positive (lanes 0..3)
        .pci_exp_txn         ( pcie_txn              ), // [O][ 4] PCIe differential transmit negative (lanes 0..3)
        .pci_exp_rxp         ( pcie_rxp              ), // [I][ 4] PCIe differential receive positive (lanes 0..3)
        .pci_exp_rxn         ( pcie_rxn              ), // [I][ 4] PCIe differential receive negative (lanes 0..3)
        .pipe_pclk_in        ( 1'b0                  ), // [I][ 1] PIPE clock (unused in this integration)
        .pipe_rxusrclk_in    ( 1'b0                  ), // [I][ 1] PIPE RX user clock (unused)
        .pipe_rxoutclk_in    ( 1'b0                  ), // [I][ 1] PIPE RX out clock
        .pipe_dclk_in        ( 1'b0                  ), // [I][ 1] PIPE DRP clock (unused)
        .pipe_userclk1_in    ( 1'b0                  ), // [I][ 1] PIPE user clock 1 (unused)
        .pipe_userclk2_in    ( 1'b0                  ), // [I][ 1] PIPE user clock 2 (unused)
        .pipe_oobclk_in      ( 1'b0                  ), // [I][ 1] PIPE out-of-band clock (unused)
        .pipe_mmcm_lock_in   ( 1'b1                  ), // [I][ 1] PIPE MMCM lock
        //-------------------------------------------------//----------------------------
        // System signals                                  // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .sys_clk                ( pcie_refclk           ), // [I][ 1] System clock (100 MHz)
        .sys_rst_n              ( ~sw2                  ), // [I][ 1] Active-low reset; sw2 (C19) resets PCIe, MIG, and MMCM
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
        .m_axis_rx_tkeep       ( s_axis_rx_tkeep       ), // [O][ 8] AXI Stream receive byte enable
        .m_axis_rx_tvalid       ( s_axis_rx_tvalid      ), // [O][ 1] AXI Stream receive valid
        .m_axis_rx_tready       ( s_axis_rx_tready      ), // [I][ 1] AXI Stream receive ready
        .m_axis_rx_tlast     ( s_axis_rx_tlast       ), // [O][ 1] AXI Stream receive last
        .m_axis_rx_tuser     (                       ), // [O][ 4] AXI Stream receive user
        //-------------------------------------------------//----------------------------
        // Configuration interface                         // Direction, Size and Description
        //-------------------------------------------------//----------------------------
        .cfg_mgmt_di         ( 32'd0                 ), // [I][32] Configuration management write data
        .cfg_mgmt_byte_en    (  4'd0                 ), // [I][ 4] Configuration management byte enables
        .cfg_mgmt_dwaddr     ( 10'd0                 ), // [I][10] Configuration management address
        .cfg_mgmt_wr_en      ( 1'b0                  ), // [I][ 1] Configuration management write enable
        .cfg_mgmt_rd_en      ( 1'b0                  ), // [I][ 1] Configuration management read enable
        .cfg_mgmt_wr_readonly( 1'b0                  ), // [I][ 1] Configuration management readonly write enable
        .cfg_err_ecrc        ( 1'b0                  ), // [I][ 1] ECRC error
        .cfg_err_ur          ( 1'b0                  ), // [I][ 1] Unsupported request error
        .cfg_err_cpl_timeout ( 1'b0                  ), // [I][ 1] Completion timeout error
        .cfg_err_cpl_unexpect( 1'b0                  ), // [I][ 1] Unexpected completion error
        .cfg_err_cpl_abort   ( 1'b0                  ), // [I][ 1] Completion abort error
        .cfg_err_posted      ( 1'b0                  ), // [I][ 1] Posted error
        .cfg_err_cor         ( 1'b0                  ), // [I][ 1] Correctable error
        .cfg_err_atomic_egress_blocked( 1'b0         ), // [I][ 1] Atomic egress blocked
        .cfg_err_internal_cor( 1'b0                  ), // [I][ 1] Internal correctable error
        .cfg_err_malformed   ( 1'b0                  ), // [I][ 1] Malformed TLP error
        .cfg_err_mc_blocked  ( 1'b0                  ), // [I][ 1] MC blocked error
        .cfg_err_poisoned    ( 1'b0                  ), // [I][ 1] Poisoned TLP error
        .cfg_err_norecovery  ( 1'b0                  ), // [I][ 1] No-recovery error
        .cfg_err_tlp_cpl_header( 48'd0               ), // [I][48] Completion header for error reporting
        .cfg_err_locked      ( 1'b0                  ), // [I][ 1] Locked transaction error
        .cfg_err_acs         ( 1'b0                  ), // [I][ 1] ACS error
        .cfg_err_internal_uncor( 1'b0                ), // [I][ 1] Internal uncorrectable error
        .cfg_interrupt       ( pcie_cfg_interrupt    ), // [I][ 1] Configuration interrupt
        .cfg_interrupt_rdy   ( pcie_cfg_interrupt_rdy), // [O][ 1] Configuration interrupt ready
        .cfg_interrupt_assert( 1'b0                  ), // [O][ 1] Configuration interrupt assert
        .cfg_interrupt_di    ( 8'd0                  ), // [O][ 8] Configuration interrupt data in
        .cfg_interrupt_stat  ( 1'b0                  ), // [I][ 1] Configuration interrupt status
        .cfg_pciecap_interrupt_msgnum( 5'd0          ), // [I][ 5] MSI/MSI-X message number
        .cfg_turnoff_ok      ( 1'b0                  ), // [O][ 1] Configuration turnoff OK
        .cfg_trn_pending     ( 1'b0                  ), // [O][ 1] Configuration transaction pending
        .cfg_pm_halt_aspm_l0s( 1'b0                  ), // [I][ 1] Halt ASPM L0s
        .cfg_pm_halt_aspm_l1 ( 1'b0                  ), // [I][ 1] Halt ASPM L1
        .cfg_pm_force_state_en( 1'b0                 ), // [I][ 1] Force power state enable
        .cfg_pm_force_state  ( 2'd0                  ), // [I][ 2] Forced power state
        .cfg_pm_wake         ( 1'b0                  ), // [O][ 1] Configuration power management wake
        .cfg_pm_send_pme_to  ( 1'b0                  ), // [I][ 1] PME_TO send request
        .cfg_dsn             ( 64'd0                 ), // [O][64] Configuration device serial number
        .cfg_ds_bus_number   ( 8'd0                  ), // [I][ 8] Downstream bus number
        .cfg_ds_device_number( 5'd0                  ), // [I][ 5] Downstream device number
        .cfg_ds_function_number( 3'd0                ), // [I][ 3] Downstream function number
        .cfg_mgmt_wr_rw1c_as_rw( 1'b0                ), // [I][ 1] Treat RW1C as RW for cfg mgmt writes
        .fc_sel              ( 3'd0                  ), // [O][ 3] Flow control select
        .tx_cfg_gnt          ( 1'b1                  ), // [O][ 1] Transmit configuration grant
        .rx_np_ok            ( 1'b1                  ), // [O][ 1] Receive non-posted OK
        .rx_np_req           ( 1'b1                  ), // [O][ 1] Receive non-posted request
        .pl_directed_link_change( 2'd0              ), // [I][ 2] Directed link change
        .pl_directed_link_width( 2'd0               ), // [I][ 2] Directed link width
        .pl_directed_link_speed( 1'b0               ), // [I][ 1] Directed link speed
        .pl_directed_link_auton( 1'b0               ), // [I][ 1] Directed link autonomous change
        .pl_upstream_prefer_deemph( 1'b0            ), // [I][ 1] Upstream prefer de-emphasis
        .pl_transmit_hot_rst ( 1'b0                  ), // [I][ 1] Transmit hot reset
        .pl_downstream_deemph_source( 1'b0          ), // [I][ 1] Downstream de-emphasis source
        .cfg_err_aer_headerlog( 128'd0              ), // [I][128] AER header log
        .cfg_aer_interrupt_msgnum( 5'd0             ), // [I][ 5] AER interrupt message number
        .pipe_mmcm_rst_n     ( 1'b1                  ), // [I][ 1] PIPE MMCM reset, active low
        .pcie_drp_clk        ( 1'b0                  ), // [I][ 1] PCIe DRP clock (unused)
        .pcie_drp_en         ( 1'b0                  ), // [I][ 1] PCIe DRP enable
        .pcie_drp_we         ( 1'b0                  ), // [I][ 1] PCIe DRP write enable
        .pcie_drp_addr       ( 9'd0                  ), // [I][ 9] PCIe DRP address
        .pcie_drp_di         ( 16'd0                 ), // [I][16] PCIe DRP write data
        .pcie_drp_do         (                       ), // [O][16] PCIe DRP read data
        .pcie_drp_rdy        (                       )); // [O][ 1] PCIe DRP ready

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
    // gtwizard_0_exdes
    // #(  //------------------------------------------------//----------------------------
    //     // Parmaeters                                     // Descriptions
    //     //------------------------------------------------//----------------------------
    //     .EXAMPLE_SIM_GTRESET_SPEEDUP ("TRUE"),
    //     .STABLE_CLOCK_PERIOD         (20)        // 50 MHz = 20 ns
    // ) u_sfp
    // (
    //     // Stable clock (50 MHz, pre-buffered)
    //     .stable_clk_in          (clk_50m),
    //     //-------------------------------------------------//----------------------------
    //     // SFP cage control                                // Direction, Size and Description
    //     //-------------------------------------------------//----------------------------
    //     .TX_FAULT               ({sfp_lower_tx_fault, sfp_upper_tx_fault}),
    //     .TX_DISABLE             ({sfp_lower_tx_disable, sfp_upper_tx_disable}),
    //     .LOS                    ({sfp_lower_los, sfp_upper_los}),
    //     //-------------------------------------------------//----------------------------
    //     // Status LEDs from GTX example                    // Direction, Size and Description
    //     //-------------------------------------------------//----------------------------
    //     .led_r                  ( sfp_led_r             ), // From GTX example: ~LOS
    //     .led_g                  ( sfp_led_g             ), // From GTX example: track status

    //     // 156.25 MHz GTX reference clock (H6/H5)
    //     .Q0_CLK1_GTREFCLK_PAD_P_IN (sfp_refclk_p),
    //     .Q0_CLK1_GTREFCLK_PAD_N_IN (sfp_refclk_n),

    //     // Track data status
    //     .TRACK_DATA_OUT         (sfp_track_data),

    //     // GTX serial lanes (Quad 115)
    //     .RXP_IN                 (sfp_rxp),
    //     .RXN_IN                 (sfp_rxn),
    //     .TXP_OUT                (sfp_txp),
    //     .TXN_OUT                (sfp_txn)
    // );

    // PCIe BAR0 loopback — intercepts BAR0-addressed TLPs; replays others to ddr_arb
    // BAR0 window: 0xFE00_0000..0xFE00_0FFF (4 KB, non-prefetchable, must match pcie_7x_0 IP)
    // Scratchpad: 256 × 32-bit on-chip (1 KB); host write-then-read verifies PCIe path.
    pcie_bar0_loopback
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .BAR0_BASE  ( 32'hFE00_0000    ),               // [P][32] BAR0 base address
        .BAR0_BITS  ( 12               )                // [P]     BAR0 window = 4 KB
    ) u_bar0_lb (
        //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .clk            ( pcie_user_clk         ), // [I][ 1] PCIe user clock
        .rstn           ( pcie_rstn             ), // [I][ 1] PCIe domain reset (active-low)
        //-----------------------------------------//------------------------------------
        // PCIe IP RX                              // Direction, Size and Description
        //-----------------------------------------//------------------------------------
        .rx_tdata       ( s_axis_rx_tdata       ), // [I][64] TLP data from PCIe core
        .rx_tkeep       ( s_axis_rx_tkeep       ), // [I][ 8] TLP byte enables
        .rx_tvalid      ( s_axis_rx_tvalid      ), // [I][ 1] TLP valid
        .rx_tready      ( s_axis_rx_tready      ), // [O][ 1] Ready (back-pressure to PCIe IP)
        .rx_tlast       ( s_axis_rx_tlast       ), // [I][ 1] End-of-TLP
        //-----------------------------------------//-------------------------------
        // PCIe IP TX                              // Direction, Size and Description
        //-----------------------------------------//-------------------------------
        .tx_tdata       ( m_axis_tx_tdata       ), // [O][64] Completion / pass-through TX data
        .tx_tkeep       ( m_axis_tx_tkeep       ), // [O][ 8] TX byte enables
        .tx_tvalid      ( m_axis_tx_tvalid      ), // [O][ 1] TX valid
        .tx_tready      ( m_axis_tx_tready      ), // [I][ 1] PCIe IP TX ready
        .tx_tlast       ( m_axis_tx_tlast       ), // [O][ 1] End-of-TX
        //-----------------------------------------//-------------------------------
        // Forward RX to ddr_arb Port 2            // Direction, Size and Description
        //-----------------------------------------//-------------------------------
        .fwd_tdata      ( bar0_fwd_tdata        ), // [O][64] Non-BAR0 TLP data
        .fwd_tkeep      ( bar0_fwd_tkeep        ), // [O][ 8] Non-BAR0 TLP byte enables
        .fwd_tvalid     ( bar0_fwd_tvalid       ), // [O][ 1] Non-BAR0 TLP valid
        .fwd_tready     ( bar0_fwd_tready       ), // [I][ 1] ddr_arb ready
        .fwd_tlast      ( bar0_fwd_tlast        ), // [O][ 1] Non-BAR0 TLP last beat
        //----------------------------------------------//-------------------------------
        // DDR TX from ddr_arb Port 2                  // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .ddr_tx_tdata   ( cdc_tx_tdata           ), // [I][64] DDR CplD data   (u_pcie_tx_cdc out, pcie_user_clk)
        .ddr_tx_tkeep   ( cdc_tx_tkeep           ), // [I][ 8] DDR CplD byte enables
        .ddr_tx_tvalid  ( cdc_tx_tvalid          ), // [I][ 1] DDR CplD valid (= ~pcie_tx_fifo_empty)
        .ddr_tx_tready  ( cdc_tx_tready          ), // [O][ 1] TX ready → u_pcie_tx_cdc rena
        .ddr_tx_tlast   ( cdc_tx_tlast           )  // [I][ 1] DDR CplD last beat
    );

    // PCIe AXI-S CDC — RX: pcie_user_clk → cpu_clk
    // Packs {tdata[63:0], tkeep[7:0], tlast} = 73 bits per word; N=32 deep.
    // bar0_fwd_tready is driven by ~pcie_rx_fifo_full (pcie_user_clk domain).
    assign bar0_fwd_tready   = ~pcie_rx_fifo_full;
    assign cdc_rx_tvalid     = ~pcie_rx_fifo_empty;
    assign {cdc_rx_tdata, cdc_rx_tkeep, cdc_rx_tlast} = pcie_rx_fifo_rdat;

    fifo_asynchronous
    #(  //---------------------------------------
        // Parameters                         // Descriptions
        //----------------------------------------//-------------------------------
        .D          ( 73            ), 
        .N          ( 32            ), 
        .SYNC_READ  ( 1'b0          )) 
    u_pcie_rx_cdc
    (   //-------------------------------------//----------------------------------
        // Write side (pcie_user_clk domain)   // Direction, Size and Description
        //-------------------------------------//------------------------------
        .i_wclk     ( pcie_user_clk                                           ), // Write clock (pcie_user_clk)
        .i_wrst_n( pcie_rstn                                                ), // Write reset (active-low)
        .i_wena  ( bar0_fwd_tvalid & ~pcie_rx_fifo_full                    ), // Push when valid and not full
        .i_wdat  ( {bar0_fwd_tdata, bar0_fwd_tkeep, bar0_fwd_tlast}       ), // Pack TLP word
        .o_full  ( pcie_rx_fifo_full                                        ), // Back-pressure to bar0_lb
        .i_rclk  ( cpu_clk                                                  ), // Read clock (cpu_clk)
        .i_rrst_n( cpu_rstn                                                 ), // Read reset (active-low)
        .i_rena  ( cdc_rx_tready & cdc_rx_tvalid                           ), // Pop when ddr_arb accepts
        .o_rdat  ( pcie_rx_fifo_rdat                                        ), // Unpacked in assigns above
        .o_empty ( pcie_rx_fifo_empty                                       ));

    // PCIe AXI-S CDC — TX: cpu_clk → pcie_user_clk
    // bar0_ddr_tx_tready is driven by ~pcie_tx_fifo_full (cpu_clk domain).
    assign bar0_ddr_tx_tready = ~pcie_tx_fifo_full;
    assign cdc_tx_tvalid     = ~pcie_tx_fifo_empty;
    assign {cdc_tx_tdata, cdc_tx_tkeep, cdc_tx_tlast} = pcie_tx_fifo_rdat;

    fifo_asynchronous #(.D(73), .N(32), .SYNC_READ(1'b0)) u_pcie_tx_cdc
    (   .i_wclk  ( cpu_clk                                                        ), // Write clock (cpu_clk)
        .i_wrst_n( cpu_rstn                                                        ), // Write reset (active-low)
        .i_wena  ( bar0_ddr_tx_tvalid & ~pcie_tx_fifo_full                        ), // Push when valid and not full
        .i_wdat  ( {bar0_ddr_tx_tdata, bar0_ddr_tx_tkeep, bar0_ddr_tx_tlast}     ), // Pack CplD word
        .o_full  ( pcie_tx_fifo_full                                               ), // Back-pressure to ddr_arb
        .i_rclk  ( pcie_user_clk                                                   ), // Read clock (pcie_user_clk)
        .i_rrst_n( pcie_rstn                                                       ), // Read reset (active-low)
        .i_rena  ( cdc_tx_tready & cdc_tx_tvalid                                  ), // Pop when bar0_lb accepts
        .o_rdat  ( pcie_tx_fifo_rdat                                               ), // Unpacked in assigns above
        .o_empty ( pcie_tx_fifo_empty                                              ));

    // Shared DDR2 Arbiter — CPU AHB data-bus + PCIe DMA → MIG 7-Series native
    ddr_arb u_ddr_arb
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        // ddr_arb runs in cpu_clk (100 MHz). PCIe AXI-S port is now properly bridged
        // via u_pcie_rx_cdc and u_pcie_tx_cdc (see above). MIG app_* handshake is
        // synchronous to cpu_clk; MIG internally crosses to mig_ui_clk.
        .clk                ( cpu_clk               ), // [I][ 1] CPU clock (MMCM 100 MHz)
        .rstn               ( cpu_rstn              ), // [I][ 1] Active-low reset
        //----------------------------------------------//-------------------------------
        // Port 0 — CPU AHB Instruction-Bus            // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .instr_HSEL         ( cpu_i_HSEL && (cpu_i_HADDR[31:16] != 16'h1FC0) ), // [I][ 1] Select (boot ROM range excluded)
        .instr_HWRITE       ( cpu_i_HWRITE          ), // [I][ 1] Write enable (always 0)
        .instr_HTRANS       ( cpu_i_HTRANS          ), // [I][ 2] Transfer type
        .instr_HSIZE        ( cpu_i_HSIZE           ), // [I][ 3] Transfer size
        .instr_HPROT        ( cpu_i_HPROT           ), // [I][ 4] Protection control
        .instr_HADDR        ( cpu_i_HADDR           ), // [I][32] Fetch address
        .instr_HWDATA       ( cpu_i_HWDATA          ), // [I][32] Write data (unused)
        .instr_HRDATA       ( ddr_instr_HRDATA      ), // [O][32] Instruction word
        .instr_HREADY       ( ddr_instr_HREADY      ), // [O][ 1] Fetch complete
        //----------------------------------------------//-------------------------------
        // Port 1 — CPU AHB Data-Bus                   // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .cpu_HSEL           ( cpu_d_HSEL            ), // [I][ 1] Select
        .cpu_HWRITE         ( cpu_d_HWRITE          ), // [I][ 1] Write enable
        .cpu_HTRANS         ( cpu_d_HTRANS          ), // [I][ 2] Transfer type
        .cpu_HSIZE          ( cpu_d_HSIZE           ), // [I][ 3] Transfer size
        .cpu_HADDR          ( cpu_d_HADDR           ), // [I][32] Address
        .cpu_HWDATA         ( cpu_d_HWDATA          ), // [I][32] Write data
        .cpu_HRDATA         ( cpu_d_HRDATA          ), // [O][32] Read data
        .cpu_HREADY         ( cpu_d_HREADY          ), // [O][ 1] Ready
        //----------------------------------------------//-------------------------------
        // Port 2 — PCIe AXI-Stream                    // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .pcie_rx_tdata      ( cdc_rx_tdata          ), // [I][64] Non-BAR0 TLP data (u_pcie_rx_cdc out, cpu_clk)
        .pcie_rx_tkeep      ( cdc_rx_tkeep          ), // [I][ 8] TLP byte enables
        .pcie_rx_tvalid     ( cdc_rx_tvalid         ), // [I][ 1] TLP valid (= ~pcie_rx_fifo_empty)
        .pcie_rx_tready     ( cdc_rx_tready         ), // [O][ 1] Ready → u_pcie_rx_cdc rena
        .pcie_rx_tlast      ( cdc_rx_tlast          ), // [I][ 1] End-of-TLP
        .pcie_tx_tdata      ( bar0_ddr_tx_tdata     ), // [O][64] DDR CplD data (to u_bar0_lb TX mux)
        .pcie_tx_tkeep      ( bar0_ddr_tx_tkeep     ), // [O][ 8] DDR CplD byte enables
        .pcie_tx_tvalid     ( bar0_ddr_tx_tvalid    ), // [O][ 1] DDR CplD valid
        .pcie_tx_tready     ( bar0_ddr_tx_tready    ), // [I][ 1] TX ready (gated by loopback priority)
        .pcie_tx_tlast      ( bar0_ddr_tx_tlast     ), // [O][ 1] End-of-DDR CplD
        //----------------------------------------------//-------------------------------
        // MIG 7-Series Native App Interface            // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .app_cmd            ( app_cmd               ), // [O][ 3] Command
        .app_addr           ( app_addr              ), // [O][27] Word address
        .app_en             ( app_en                ), // [O][ 1] Command enable
        .app_rdy            ( app_rdy               ), // [I][ 1] MIG ready
        .app_wdf_data       ( app_wdf_data          ), // [O][256] Write data
        .app_wdf_mask       ( app_wdf_mask          ), // [O][32] Write mask
        .app_wdf_wren       ( app_wdf_wren          ), // [O][ 1] Write data enable
        .app_wdf_end        ( app_wdf_end           ), // [O][ 1] Last write beat
        .app_wdf_rdy        ( app_wdf_rdy           ), // [I][ 1] Write FIFO ready
        .app_rd_data        ( app_rd_data           ), // [I][256] Read data
        .app_rd_data_valid  ( app_rd_data_valid     ), // [I][ 1] Read data valid
        .app_rd_data_end    ( app_rd_data_end       )  // [I][ 1] Last read beat
    );

    // Peripheral Subsystem (AHB slave on CPU p_* port)
    // Address window: 0x1000_0000..0x1000_FFFF (64 KB, decoded inside mips32_1x2)
    periph_top #(
        //-------------------------------//--------------------------------------------------
        // Parameters                    // Descriptions
        //-------------------------------//--------------------------------------------------
        .A  ( 32 ),                     // AHB address width
        .D  ( 32 )                      // AHB data width
    ) u_periph (
        //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .clk        ( cpu_clk           ), // [I][ 1] System clock (mig_ui_clk)
        .rstn       ( cpu_rstn          ), // [I][ 1] Active-low reset
        //----------------------------------------------//-------------------------------
        // AHB Slave Port (from CPU p_*)                // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .HSEL       ( cpu_p_HSEL        ), // [I][ 1] Select
        .HWRITE     ( cpu_p_HWRITE      ), // [I][ 1] Write enable
        .HTRANS     ( cpu_p_HTRANS      ), // [I][ 2] Transfer type
        .HSIZE      ( cpu_p_HSIZE       ), // [I][ 3] Transfer size
        .HADDR      ( cpu_p_HADDR       ), // [I][32] Address
        .HWDATA     ( cpu_p_HWDATA      ), // [I][32] Write data
        .HRDATA     ( cpu_p_HRDATA      ), // [O][32] Read data
        .HREADY     ( cpu_p_HREADY      ), // [O][ 1] Ready
        //----------------------------------------------//-------------------------------
        // External Peripheral I/O                      // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .gpio_out   ( gpio_out          ), // [O][32] GPIO output data
        .gpio_oe    ( gpio_oe           ), // [O][32] GPIO output enable
        .gpio_in    ( gpio_in           ), // [I][32] GPIO input data
        .uart0_txd  ( uart0_txd         ), // [O][ 1] UART0 TXD (top-level port)
        .uart0_rxd  ( uart0_rxd         ), // [I][ 1] UART0 RXD (top-level port)
        .uart0_irq  ( uart0_irq         ), // [O][ 1] UART0 RX interrupt
        .timer0_irq ( timer0_irq        ), // [O][ 1] Timer0 interrupt
        .cpu_irq    ( cpu_irq           )  // [O][ 6] hw_irq bus to CPU
    );

    // Instruction-bus Boot ROM (serves 0x1FC0_0000..0x1FC0_FFFF for CPU instruction fetches)
    // The CPU's i_* bus mux (above) routes these fetches here instead of to ddr_arb.
    boot_rom_ahb #(
        .A        ( 32             ),
        .D        ( 32             ),
        .HEX_FILE ( "boot_rom.hex" )
    ) u_boot_rom_instr (
        .clk    ( cpu_clk           ),
        .rstn   ( cpu_rstn          ),
        .HSEL   ( i_boot_live       ),   // Active only when boot ROM range is addressed
        .HWRITE ( cpu_i_HWRITE      ),
        .HTRANS ( cpu_i_HTRANS      ),
        .HSIZE  ( cpu_i_HSIZE       ),
        .HADDR  ( cpu_i_HADDR       ),
        .HWDATA ( cpu_i_HWDATA      ),
        .HRDATA ( boot_instr_HRDATA ),
        .HREADY (                   )    // Always 1; cpu_i_HREADY mux handles this
    );

    // 4-core MIPS32 CPU Complex
    // Memory map (data bus decoder, inside mips32_1x2):
    //   0x1FC0_0000..0x1FC0_FFFF  Boot ROM    64 KB (boot_rom.hex — UART banner + DDR probe)
    //   0x1000_0000..0x1000_FFFF  Peripherals 64 KB (p_* port)
    //   0x8000_0000..0x8FFF_FFFF  DDR2       256 MB (d_* port → AHB-to-MIG bridge)
    mips32_1x2 #(
        //-------------------------------//--------------------------------------------------
        // Parameters                    // Descriptions
        //-------------------------------//--------------------------------------------------        .NUM_CORES  (  2 ),             // 2 cores (XC7K70T target)        .A  ( 32 ),                     // AHB address width
        .D  ( 32 ),                     // AHB data width
        .O  (  5 )                      // GPR / coprocessor register address width
    ) u_cpu (
        //----------------------------------------------//-------------------------------
        // Global Signals                               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .cpu_clk    ( cpu_clk           ), // [I][ 1] CPU clock (mig_ui_clk)
        .cpu_rstn   ( cpu_rstn          ), // [I][ 1] Active-low reset
        .core_enable( 2'b11             ), // [I][ 2] Start both cores
        //----------------------------------------------//-------------------------------
        // Instruction-Bus AHB Master (→ stub)          // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .i_HSEL     ( cpu_i_HSEL        ), // [O][ 1] Select
        .i_HWRITE   ( cpu_i_HWRITE      ), // [O][ 1] Write enable
        .i_HTRANS   ( cpu_i_HTRANS      ), // [O][ 2] Transfer type
        .i_HSIZE    ( cpu_i_HSIZE       ), // [O][ 3] Transfer size
        .i_HPROT    ( cpu_i_HPROT       ), // [O][ 4] Protection
        .i_HADDR    ( cpu_i_HADDR       ), // [O][32] Address
        .i_HWDATA   ( cpu_i_HWDATA      ), // [O][32] Write data
        .i_HRDATA   ( cpu_i_HRDATA      ), // [I][32] Read data
        .i_HREADY   ( cpu_i_HREADY      ), // [I][ 1] Ready
        //----------------------------------------------//-------------------------------
        // Data DDR AHB Master (→ AHB-to-MIG bridge stub) // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .d_HSEL     ( cpu_d_HSEL        ), // [O][ 1] Select
        .d_HWRITE   ( cpu_d_HWRITE      ), // [O][ 1] Write enable
        .d_HTRANS   ( cpu_d_HTRANS      ), // [O][ 2] Transfer type
        .d_HSIZE    ( cpu_d_HSIZE       ), // [O][ 3] Transfer size
        .d_HADDR    ( cpu_d_HADDR       ), // [O][32] Address
        .d_HWDATA   ( cpu_d_HWDATA      ), // [O][32] Write data
        .d_HRDATA   ( cpu_d_HRDATA      ), // [I][32] Read data
        .d_HREADY   ( cpu_d_HREADY      ), // [I][ 1] Ready
        //----------------------------------------------//-------------------------------
        // Peripheral AHB Master (→ stub)               // Direction, Size and Description
        //----------------------------------------------//-------------------------------
        .p_HSEL     ( cpu_p_HSEL        ), // [O][ 1] Select
        .p_HWRITE   ( cpu_p_HWRITE      ), // [O][ 1] Write enable
        .p_HTRANS   ( cpu_p_HTRANS      ), // [O][ 2] Transfer type
        .p_HSIZE    ( cpu_p_HSIZE       ), // [O][ 3] Transfer size
        .p_HADDR    ( cpu_p_HADDR       ), // [O][32] Address
        .p_HWDATA   ( cpu_p_HWDATA      ), // [O][32] Write data
        .p_HRDATA   ( cpu_p_HRDATA      ), // [I][32] Read data
        .p_HREADY   ( cpu_p_HREADY      ), // [I][ 1] Ready
        .hw_irq     ( cpu_irq           )  // [I][ 6] Hardware interrupts (from periph_top)
    );

endmodule