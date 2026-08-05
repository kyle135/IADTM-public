`timescale 1ns / 1ps
// DK-DEV-10AX115ES  —  Arria 10 GX 1150 (10AX115S2F45I1SG)
// PCIe Gen2 x4 (128-bit Avalon-ST) + DDR4 2 GB (EMI) + CPU complex
// Quartus Prime Pro Edition required.

module fpga_top (
    // Clocks
    input  wire        I_CLK_100MHZ,

    // DDR4
    output wire [16:0] O_DDR4_ADDR,
    output wire [ 1:0] O_DDR4_BA,
    output wire        O_DDR4_BG,
    output wire        O_DDR4_CAS_N,
    output wire        O_DDR4_CKE,
    output wire        O_DDR4_CK_P,
    output wire        O_DDR4_CK_N,
    output wire        O_DDR4_CS_N,
    output wire [ 7:0] O_DDR4_DM_N,
    inout  wire [63:0] O_DDR4_DQ,
    inout  wire [ 7:0] O_DDR4_DQS_P,
    inout  wire [ 7:0] O_DDR4_DQS_N,
    output wire        O_DDR4_ODT,
    output wire        O_DDR4_RAS_N,
    output wire        O_DDR4_RESET_N,
    output wire        O_DDR4_WE_N,
    output wire        O_DDR4_ACT_N,

    // PCIe Gen2 x4
    input  wire        I_PCIE_REFCLK_P,
    input  wire        I_PCIE_REFCLK_N,
    input  wire        I_PCIE_PERST_N,
    input  wire [ 3:0] I_PCIE_RX_P,
    input  wire [ 3:0] I_PCIE_RX_N,
    output wire [ 3:0] O_PCIE_TX_P,
    output wire [ 3:0] O_PCIE_TX_N,

    // User I/O
    input  wire        I_USER_PB0,
    input  wire        I_USER_PB1,
    output wire        O_USER_LED0,
    output wire        O_USER_LED1,
    output wire        O_USER_LED2,
    output wire        O_USER_LED3,

    // UART
    output wire        O_UART0_TXD,
    input  wire        I_UART0_RXD
);

    // DDR4 EMI
    wire        w_ddr4_phy_clk;
    wire        w_ddr4_init_done;
    wire        w_ddr4_cal_success;

    // PCIe
    wire        w_core_clk;
    wire        w_pcie_link_up;
    wire [ 3:0] w_pcie_ltssm;

    // DDR4 Avalon-MM (128-bit, w_ddr4_phy_clk domain)
    wire [26:0]  w_avalon_mm_address;
    wire         w_avalon_mm_read;
    wire [127:0] w_avalon_mm_read_data;
    wire         w_avalon_mm_read_data_valid;
    wire         w_avalon_mm_ready;
    wire [  2:0] w_avalon_mm_size;
    wire [ 15:0] w_avalon_mm_byteenable;
    wire [127:0] w_avalon_mm_write_data;
    wire         w_avalon_mm_write;
    wire         w_avalon_mm_burst;

    // DDR4 local (dst side of async bridge)
    wire [26:0]  w_ddr_local_address;
    wire [15:0]  w_ddr_local_be;
    wire [ 2:0]  w_ddr_local_size;
    wire         w_ddr_local_burstbegin;
    wire         w_ddr_local_read_req;
    wire         w_ddr_local_write_req;
    wire [127:0] w_ddr_local_wdata;
    wire [127:0] w_ddr_local_rdata;
    wire         w_ddr_local_ready;
    wire         w_ddr_local_rdata_valid;

    // PCIe Avalon-ST (128-bit)
    wire          w_pcie_rx_ready;
    wire          w_pcie_rx_valid;
    wire [127:0]  w_pcie_rx_data;
    wire          w_pcie_rx_sop;
    wire          w_pcie_rx_eop;
    wire          w_pcie_rx_err;
    wire [  1:0]  w_pcie_rx_empty;
    wire          w_pcie_tx_ready;
    wire          w_pcie_tx_valid;
    wire [127:0]  w_pcie_tx_data;
    wire          w_pcie_tx_sop;
    wire          w_pcie_tx_eop;
    wire          w_pcie_tx_err;

    // BAR0 loopback wires
    wire [127:0] bar0_fwd_data;
    wire         bar0_fwd_valid;
    wire         bar0_fwd_sop;
    wire         bar0_fwd_eop;
    wire         bar0_fwd_err;
    wire [  1:0] bar0_fwd_empty;
    wire         bar0_fwd_ready;
    wire [127:0] bar0_ddr_tx_data;
    wire         bar0_ddr_tx_valid;
    wire         bar0_ddr_tx_sop;
    wire         bar0_ddr_tx_eop;
    wire         bar0_ddr_tx_err;
    wire         bar0_ddr_tx_ready;

    // CPU
    wire        w_cpu_pll_clkout;
    wire        w_cpu_pll_locked;
    wire        w_cpu_clk;
    wire        w_cpu_rstn;
    reg  [ 1:0] r_cpu_rstn_sync = 2'b00;
    reg  [26:0] r_heartbeat_cnt = 27'd0;

    // CPU AHB buses
    wire        w_cpu_i_HSEL,  w_cpu_i_HWRITE;
    wire [ 1:0] w_cpu_i_HTRANS;
    wire [ 2:0] w_cpu_i_HSIZE;
    wire [ 3:0] w_cpu_i_HPROT;
    wire [31:0] w_cpu_i_HADDR, w_cpu_i_HWDATA, w_cpu_i_HRDATA;
    wire        w_cpu_i_HREADY;

    wire        w_cpu_d_HSEL,  w_cpu_d_HWRITE;
    wire [ 1:0] w_cpu_d_HTRANS;
    wire [ 2:0] w_cpu_d_HSIZE;
    wire [31:0] w_cpu_d_HADDR, w_cpu_d_HWDATA, w_cpu_d_HRDATA;
    wire        w_cpu_d_HREADY;

    wire        w_cpu_p_HSEL,  w_cpu_p_HWRITE;
    wire [ 1:0] w_cpu_p_HTRANS;
    wire [ 2:0] w_cpu_p_HSIZE;
    wire [31:0] w_cpu_p_HADDR, w_cpu_p_HWDATA, w_cpu_p_HRDATA;
    wire        w_cpu_p_HREADY;

    wire [31:0] w_gpio_out, w_gpio_oe, w_gpio_in;
    wire        w_timer0_irq, w_uart0_irq;
    wire [ 5:0] w_cpu_irq;
    assign w_gpio_in = 32'd0;

    // Boot ROM mux (0x1FC0_0000..0x1FC0_FFFF)
    wire [31:0] w_ddr_instr_HRDATA, w_boot_instr_HRDATA;
    wire        w_ddr_instr_HREADY;
    wire        w_i_boot_live;
    reg         w_i_boot_dp = 1'b0;

    assign w_i_boot_live = w_cpu_i_HSEL && w_cpu_i_HTRANS[1] &&
                           (w_cpu_i_HADDR[31:16] == 16'h1FC0);
    always @(posedge w_cpu_clk or negedge w_cpu_rstn)
        if (!w_cpu_rstn) w_i_boot_dp <= 1'b0;
        else if (w_cpu_i_HREADY) w_i_boot_dp <= w_i_boot_live;

    assign w_cpu_i_HRDATA = w_i_boot_dp ? w_boot_instr_HRDATA : w_ddr_instr_HRDATA;
    assign w_cpu_i_HREADY = w_i_boot_dp ? 1'b1                : w_ddr_instr_HREADY;

    // PCIe reset sync (2-FF into w_core_clk)
    reg [1:0] pcie_rstn_sync = 2'b00;
    always @(posedge w_core_clk or negedge I_PCIE_PERST_N)
        if (!I_PCIE_PERST_N) pcie_rstn_sync <= 2'b00;
        else                 pcie_rstn_sync <= {pcie_rstn_sync[0], 1'b1};
    wire w_pcie_rstn = pcie_rstn_sync[1];

    // Assigns
    assign w_cpu_clk  = w_cpu_pll_clkout;
    assign w_cpu_rstn = r_cpu_rstn_sync[1];

    assign O_USER_LED0 = w_ddr4_init_done;
    assign O_USER_LED1 = w_pcie_link_up;
    assign O_USER_LED2 = w_ddr4_cal_success;
    assign O_USER_LED3 = r_heartbeat_cnt[26];

    always @(posedge w_cpu_clk)
        r_heartbeat_cnt <= r_heartbeat_cnt + 27'd1;

    always @(posedge w_cpu_clk or negedge w_cpu_pll_locked)
        if (!w_cpu_pll_locked) r_cpu_rstn_sync <= 2'b00;
        else                   r_cpu_rstn_sync <= {r_cpu_rstn_sync[0], w_ddr4_init_done};

    reg [26:0] ddr_calib_wdog   = 27'd0;
    reg        ddr_calib_fail_r = 1'b0;
    always @(posedge w_cpu_clk or negedge w_cpu_pll_locked) begin
        if (!w_cpu_pll_locked) begin
            ddr_calib_wdog   <= 27'd0;
            ddr_calib_fail_r <= 1'b0;
        end else if (!w_ddr4_init_done) begin
            if (&ddr_calib_wdog) ddr_calib_fail_r <= 1'b1;
            else                 ddr_calib_wdog <= ddr_calib_wdog + 27'd1;
        end
    end

    // CPU PLL — 100 MHz → 100 MHz (altera_pll, Arria 10 Pro)
    cpu_pll_0 u_cpu_pll (
        .refclk   ( I_CLK_100MHZ    ),
        .rst      ( 1'b0            ),
        .outclk_0 ( w_cpu_pll_clkout),
        .locked   ( w_cpu_pll_locked)
    );

    // DDR4 EMI IP (generated: ddr4_0, DDR4-1600, 128-bit, ~200 MHz user clk)
    ddr4_0 u_ddr4 (
        .global_reset_n      ( I_USER_PB0            ),
        .soft_reset_n        ( 1'b1                  ),
        .phy_clk             ( w_ddr4_phy_clk        ),
        .local_init_done     ( w_ddr4_init_done      ),
        .local_cal_success   ( w_ddr4_cal_success    ),
        .local_ready         ( w_ddr_local_ready     ),
        .local_address       ( w_ddr_local_address   ),
        .local_be            ( w_ddr_local_be        ),
        .local_size          ( w_ddr_local_size      ),
        .local_burstbegin    ( w_ddr_local_burstbegin),
        .local_read_req      ( w_ddr_local_read_req  ),
        .local_write_req     ( w_ddr_local_write_req ),
        .local_rdata         ( w_ddr_local_rdata     ),
        .local_rdata_valid   ( w_ddr_local_rdata_valid),
        .local_wdata         ( w_ddr_local_wdata     ),
        .mem_a               ( O_DDR4_ADDR           ),
        .mem_ba              ( O_DDR4_BA             ),
        .mem_bg              ( O_DDR4_BG             ),
        .mem_cas_n           ( O_DDR4_CAS_N          ),
        .mem_cke             ( O_DDR4_CKE            ),
        .mem_ck              ( O_DDR4_CK_P           ),
        .mem_ck_n            ( O_DDR4_CK_N           ),
        .mem_cs_n            ( O_DDR4_CS_N           ),
        .mem_dm_n            ( O_DDR4_DM_N           ),
        .mem_dq              ( O_DDR4_DQ             ),
        .mem_dqs             ( O_DDR4_DQS_P          ),
        .mem_dqs_n           ( O_DDR4_DQS_N          ),
        .mem_odt             ( O_DDR4_ODT            ),
        .mem_ras_n           ( O_DDR4_RAS_N          ),
        .mem_reset_n         ( O_DDR4_RESET_N        ),
        .mem_we_n            ( O_DDR4_WE_N           ),
        .mem_act_n           ( O_DDR4_ACT_N          )
    );

    // PCIe Gen2 x4 Hard IP (generated: pcie_0, 128-bit Avalon-ST)
    pcie_0 u_pcie (
        .refclk              ( I_PCIE_REFCLK_P            ),
        .refclk_n            ( I_PCIE_REFCLK_N            ),
        .npor                ( I_PCIE_PERST_N             ),
        .pin_perst           ( I_PCIE_PERST_N             ),
        .coreclkout_hip      ( w_core_clk                 ),
        .currentspeed        (                            ),
        .ltssmstate          ( w_pcie_ltssm              ),
        .lane_act            (                            ),
        .dlup                ( w_pcie_link_up             ),
        .ev128ns             (                            ),
        .ev1us               (                            ),
        .hotrst_exit         (                            ),
        .int_status          (                            ),
        .l2_exit             (                            ),
        .app_int_sts         ( 1'b0                       ),
        .app_msi_num         ( 5'd0                       ),
        .app_msi_req         ( 1'b0                       ),
        .app_msi_tc          ( 3'd0                       ),
        .rx_st_data          ( w_pcie_rx_data             ),
        .rx_st_eop           ( w_pcie_rx_eop              ),
        .rx_st_err           ( w_pcie_rx_err              ),
        .rx_st_sop           ( w_pcie_rx_sop              ),
        .rx_st_valid         ( w_pcie_rx_valid            ),
        .rx_st_empty         ( w_pcie_rx_empty            ),
        .rx_st_ready         ( w_pcie_rx_ready            ),
        .rx_st_bardec        (                            ),
        .tx_st_data          ( w_pcie_tx_data             ),
        .tx_st_eop           ( w_pcie_tx_eop              ),
        .tx_st_err           ( w_pcie_tx_err              ),
        .tx_st_sop           ( w_pcie_tx_sop              ),
        .tx_st_valid         ( w_pcie_tx_valid            ),
        .tx_st_ready         ( w_pcie_tx_ready            ),
        .tx_cred_datafccp    (                            ),
        .tx_cred_datafcnp    (                            ),
        .tx_cred_datafcp     (                            ),
        .tx_cred_fchipcons   (                            ),
        .tx_cred_hdrfccp     (                            ),
        .tx_cred_hdrfcnp     (                            ),
        .tx_cred_hdrfcp      (                            ),
        .hip_rst_n           (                            ),
        .hpg_ctrler          ( 5'd0                       ),
        .rx_in0              ( I_PCIE_RX_P[0]            ),
        .rx_in1              ( I_PCIE_RX_P[1]            ),
        .rx_in2              ( I_PCIE_RX_P[2]            ),
        .rx_in3              ( I_PCIE_RX_P[3]            ),
        .rx_in0n             ( I_PCIE_RX_N[0]            ),
        .rx_in1n             ( I_PCIE_RX_N[1]            ),
        .rx_in2n             ( I_PCIE_RX_N[2]            ),
        .rx_in3n             ( I_PCIE_RX_N[3]            ),
        .tx_out0             ( O_PCIE_TX_P[0]            ),
        .tx_out1             ( O_PCIE_TX_P[1]            ),
        .tx_out2             ( O_PCIE_TX_P[2]            ),
        .tx_out3             ( O_PCIE_TX_P[3]            ),
        .tx_out0n            ( O_PCIE_TX_N[0]            ),
        .tx_out1n            ( O_PCIE_TX_N[1]            ),
        .tx_out2n            ( O_PCIE_TX_N[2]            ),
        .tx_out3n            ( O_PCIE_TX_N[3]            )
    );

    // Async bridge: CPU clock domain → DDR4 EMI clock domain
    ddr_local_async_bridge u_ddr_bridge (
        .i_src_clk           ( w_cpu_clk                  ),
        .i_src_rst_n         ( w_cpu_rstn                 ),
        .i_src_address       ( w_avalon_mm_address        ),
        .i_src_read          ( w_avalon_mm_read           ),
        .i_src_write         ( w_avalon_mm_write          ),
        .i_src_byteenable    ( w_avalon_mm_byteenable     ),
        .i_src_size          ( w_avalon_mm_size           ),
        .i_src_burstbegin    ( w_avalon_mm_burst          ),
        .i_src_writedata     ( w_avalon_mm_write_data     ),
        .o_src_ready         ( w_avalon_mm_ready          ),
        .o_src_readdata      ( w_avalon_mm_read_data      ),
        .o_src_readdatavalid ( w_avalon_mm_read_data_valid),
        .i_dst_clk           ( w_ddr4_phy_clk             ),
        .i_dst_rst_n         ( w_ddr4_init_done           ),
        .o_dst_address       ( w_ddr_local_address        ),
        .o_dst_be            ( w_ddr_local_be             ),
        .o_dst_size          ( w_ddr_local_size           ),
        .o_dst_burstbegin    ( w_ddr_local_burstbegin     ),
        .o_dst_read_req      ( w_ddr_local_read_req       ),
        .o_dst_write_req     ( w_ddr_local_write_req      ),
        .o_dst_wdata         ( w_ddr_local_wdata          ),
        .i_dst_ready         ( w_ddr_local_ready          ),
        .i_dst_rdata         ( w_ddr_local_rdata          ),
        .i_dst_rdata_valid   ( w_ddr_local_rdata_valid    )
    );

    // PCIe BAR0 loopback scratchpad (128-bit Avalon-ST)
    pcie_bar0_loopback_avst #(
        .BAR0_BASE ( 32'hFE00_0000 ),
        .BAR0_BITS ( 12            )
    ) u_bar0_lb (
        .clk         ( w_core_clk          ),
        .rstn        ( w_pcie_rstn         ),
        .rx_data     ( w_pcie_rx_data      ),
        .rx_valid    ( w_pcie_rx_valid     ),
        .rx_sop      ( w_pcie_rx_sop       ),
        .rx_eop      ( w_pcie_rx_eop       ),
        .rx_err      ( w_pcie_rx_err       ),
        .rx_empty    ( w_pcie_rx_empty     ),
        .rx_ready    ( w_pcie_rx_ready     ),
        .tx_data     ( w_pcie_tx_data      ),
        .tx_valid    ( w_pcie_tx_valid     ),
        .tx_sop      ( w_pcie_tx_sop       ),
        .tx_eop      ( w_pcie_tx_eop       ),
        .tx_err      ( w_pcie_tx_err       ),
        .tx_ready    ( w_pcie_tx_ready     ),
        .fwd_data    ( bar0_fwd_data       ),
        .fwd_valid   ( bar0_fwd_valid      ),
        .fwd_sop     ( bar0_fwd_sop        ),
        .fwd_eop     ( bar0_fwd_eop        ),
        .fwd_err     ( bar0_fwd_err        ),
        .fwd_empty   ( bar0_fwd_empty      ),
        .fwd_ready   ( bar0_fwd_ready      ),
        .ddr_tx_data  ( bar0_ddr_tx_data   ),
        .ddr_tx_valid ( bar0_ddr_tx_valid  ),
        .ddr_tx_sop   ( bar0_ddr_tx_sop   ),
        .ddr_tx_eop   ( bar0_ddr_tx_eop   ),
        .ddr_tx_err   ( bar0_ddr_tx_err   ),
        .ddr_tx_ready ( bar0_ddr_tx_ready )
    );

    // DDR4 arbiter — CPU I-bus + CPU D-bus + PCIe DMA
    ddr_arb u_ddr_arb (
        .clk               ( w_cpu_clk                                          ),
        .rstn              ( w_cpu_rstn                                          ),
        .instr_HSEL        ( w_cpu_i_HSEL && (w_cpu_i_HADDR[31:16] != 16'h1FC0)),
        .instr_HWRITE      ( w_cpu_i_HWRITE      ),
        .instr_HTRANS      ( w_cpu_i_HTRANS      ),
        .instr_HSIZE       ( w_cpu_i_HSIZE       ),
        .instr_HPROT       ( w_cpu_i_HPROT       ),
        .instr_HADDR       ( w_cpu_i_HADDR       ),
        .instr_HWDATA      ( w_cpu_i_HWDATA      ),
        .instr_HRDATA      ( w_ddr_instr_HRDATA  ),
        .instr_HREADY      ( w_ddr_instr_HREADY  ),
        .cpu_HSEL          ( w_cpu_d_HSEL        ),
        .cpu_HWRITE        ( w_cpu_d_HWRITE      ),
        .cpu_HTRANS        ( w_cpu_d_HTRANS      ),
        .cpu_HSIZE         ( w_cpu_d_HSIZE       ),
        .cpu_HADDR         ( w_cpu_d_HADDR       ),
        .cpu_HWDATA        ( w_cpu_d_HWDATA      ),
        .cpu_HRDATA        ( w_cpu_d_HRDATA      ),
        .cpu_HREADY        ( w_cpu_d_HREADY      ),
        .pcie_rx_data      ( bar0_fwd_data       ),
        .pcie_rx_valid     ( bar0_fwd_valid      ),
        .pcie_rx_sop       ( bar0_fwd_sop        ),
        .pcie_rx_eop       ( bar0_fwd_eop        ),
        .pcie_rx_err       ( bar0_fwd_err        ),
        .pcie_rx_ready     ( bar0_fwd_ready      ),
        .pcie_tx_data      ( bar0_ddr_tx_data    ),
        .pcie_tx_valid     ( bar0_ddr_tx_valid   ),
        .pcie_tx_sop       ( bar0_ddr_tx_sop     ),
        .pcie_tx_eop       ( bar0_ddr_tx_eop     ),
        .pcie_tx_err       ( bar0_ddr_tx_err     ),
        .pcie_tx_ready     ( bar0_ddr_tx_ready   ),
        .avl_address       ( w_avalon_mm_address      ),
        .avl_read          ( w_avalon_mm_read         ),
        .avl_write         ( w_avalon_mm_write        ),
        .avl_byteenable    ( w_avalon_mm_byteenable   ),
        .avl_size          ( w_avalon_mm_size         ),
        .avl_burstbegin    ( w_avalon_mm_burst        ),
        .avl_writedata     ( w_avalon_mm_write_data   ),
        .avl_ready         ( w_avalon_mm_ready        ),
        .avl_readdata      ( w_avalon_mm_read_data    ),
        .avl_readdatavalid ( w_avalon_mm_read_data_valid)
    );

    // Peripheral subsystem
    periph_top #(.A(32), .D(32)) u_periph (
        .clk        ( w_cpu_clk      ),
        .rstn       ( w_cpu_rstn     ),
        .HSEL       ( w_cpu_p_HSEL   ),
        .HWRITE     ( w_cpu_p_HWRITE ),
        .HTRANS     ( w_cpu_p_HTRANS ),
        .HSIZE      ( w_cpu_p_HSIZE  ),
        .HADDR      ( w_cpu_p_HADDR  ),
        .HWDATA     ( w_cpu_p_HWDATA ),
        .HRDATA     ( w_cpu_p_HRDATA ),
        .HREADY     ( w_cpu_p_HREADY ),
        .gpio_out   ( w_gpio_out     ),
        .gpio_oe    ( w_gpio_oe      ),
        .gpio_in    ( w_gpio_in      ),
        .uart0_txd  ( O_UART0_TXD   ),
        .uart0_rxd  ( I_UART0_RXD   ),
        .uart0_irq  ( w_uart0_irq   ),
        .timer0_irq ( w_timer0_irq  ),
        .cpu_irq    ( w_cpu_irq     )
    );

    // Boot ROM (0x1FC0_0000..0x1FC0_FFFF)
    boot_rom_ahb #(.A(32), .D(32), .HEX_FILE("boot_rom.hex")) u_boot_rom (
        .clk    ( w_cpu_clk           ),
        .rstn   ( w_cpu_rstn          ),
        .HSEL   ( w_i_boot_live       ),
        .HWRITE ( w_cpu_i_HWRITE      ),
        .HTRANS ( w_cpu_i_HTRANS      ),
        .HSIZE  ( w_cpu_i_HSIZE       ),
        .HADDR  ( w_cpu_i_HADDR       ),
        .HWDATA ( w_cpu_i_HWDATA      ),
        .HRDATA ( w_boot_instr_HRDATA ),
        .HREADY (                     )
    );

    // MIPS32 CPU complex (4 cores, Arria 10 GX 1150)
    mips32_1x2 #(.NUM_CORES(4), .A(32), .D(32), .O(5)) u_cpu (
        .cpu_clk  ( w_cpu_clk      ),
        .cpu_rstn ( w_cpu_rstn     ),
        .core_enable ( 4'b1111     ),
        .i_HSEL   ( w_cpu_i_HSEL   ),
        .i_HWRITE ( w_cpu_i_HWRITE ),
        .i_HTRANS ( w_cpu_i_HTRANS ),
        .i_HSIZE  ( w_cpu_i_HSIZE  ),
        .i_HPROT  ( w_cpu_i_HPROT  ),
        .i_HADDR  ( w_cpu_i_HADDR  ),
        .i_HWDATA ( w_cpu_i_HWDATA ),
        .i_HRDATA ( w_cpu_i_HRDATA ),
        .i_HREADY ( w_cpu_i_HREADY ),
        .d_HSEL   ( w_cpu_d_HSEL   ),
        .d_HWRITE ( w_cpu_d_HWRITE ),
        .d_HTRANS ( w_cpu_d_HTRANS ),
        .d_HSIZE  ( w_cpu_d_HSIZE  ),
        .d_HADDR  ( w_cpu_d_HADDR  ),
        .d_HWDATA ( w_cpu_d_HWDATA ),
        .d_HRDATA ( w_cpu_d_HRDATA ),
        .d_HREADY ( w_cpu_d_HREADY ),
        .p_HSEL   ( w_cpu_p_HSEL   ),
        .p_HWRITE ( w_cpu_p_HWRITE ),
        .p_HTRANS ( w_cpu_p_HTRANS ),
        .p_HSIZE  ( w_cpu_p_HSIZE  ),
        .p_HADDR  ( w_cpu_p_HADDR  ),
        .p_HWDATA ( w_cpu_p_HWDATA ),
        .p_HRDATA ( w_cpu_p_HRDATA ),
        .p_HREADY ( w_cpu_p_HREADY ),
        .hw_irq   ( w_cpu_irq      )
    );

endmodule
