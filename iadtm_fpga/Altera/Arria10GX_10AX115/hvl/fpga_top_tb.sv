`timescale 1ns / 1ps
// Top-level testbench stub — DK-DEV-10AX115ES  Arria 10 GX 1150 (10AX115S2F45I1SG)
// Drives board clocks and reset, connects fpga_top for gate-level or post-route sim.
// Differential PCIe/DDR4 pairs are not toggled; this file exists to close the
// compilation loop and to provide a starting point for formal simulation.
`default_nettype none

module fpga_top_tb;

    localparam CLK100_HALF = 5;   // 10 ns  → 100 MHz board ref

    // -----------------------------------------------------------------------
    // Clocks
    // -----------------------------------------------------------------------
    logic clk_100mhz = 1'b0;
    always #CLK100_HALF clk_100mhz = ~clk_100mhz;

    // PCIe reference clock (100 MHz differential — use single-ended in sim)
    logic pcie_refclk_p = 1'b0;
    always #CLK100_HALF pcie_refclk_p = ~pcie_refclk_p;
    logic pcie_refclk_n;
    assign pcie_refclk_n = ~pcie_refclk_p;

    // -----------------------------------------------------------------------
    // DUT stimulus signals
    // -----------------------------------------------------------------------
    logic        pcie_perst_n = 1'b0;
    logic [ 3:0] pcie_rx_p    = 4'h0;
    logic [ 3:0] pcie_rx_n    = 4'hF;
    logic        pb0          = 1'b1;   // active-low, released
    logic        pb1          = 1'b1;

    wire  [ 3:0] pcie_tx_p;
    wire  [ 3:0] pcie_tx_n;
    wire  [ 3:0] led;
    wire         uart_txd;
    logic        uart_rxd     = 1'b1;

    // DDR4 — tri-state buses driven high-Z in simulation
    wire [63:0] ddr4_dq;
    wire [ 7:0] ddr4_dqs_p;
    wire [ 7:0] ddr4_dqs_n;

    // -----------------------------------------------------------------------
    // DUT instance
    // -----------------------------------------------------------------------
    fpga_top u_dut (
        .I_CLK_100MHZ    (clk_100mhz   ),

        // DDR4 (outputs only — no stimulus needed for gate-level clock domain)
        .O_DDR4_ADDR     (             ),
        .O_DDR4_BA       (             ),
        .O_DDR4_BG       (             ),
        .O_DDR4_CAS_N    (             ),
        .O_DDR4_CKE      (             ),
        .O_DDR4_CK_P     (             ),
        .O_DDR4_CK_N     (             ),
        .O_DDR4_CS_N     (             ),
        .O_DDR4_DM_N     (             ),
        .O_DDR4_DQ       (ddr4_dq      ),
        .O_DDR4_DQS_P    (ddr4_dqs_p   ),
        .O_DDR4_DQS_N    (ddr4_dqs_n   ),
        .O_DDR4_ODT      (             ),
        .O_DDR4_RAS_N    (             ),
        .O_DDR4_RESET_N  (             ),
        .O_DDR4_WE_N     (             ),
        .O_DDR4_ACT_N    (             ),

        // PCIe
        .I_PCIE_REFCLK_P (pcie_refclk_p),
        .I_PCIE_REFCLK_N (pcie_refclk_n),
        .I_PCIE_PERST_N  (pcie_perst_n ),
        .I_PCIE_RX_P     (pcie_rx_p    ),
        .I_PCIE_RX_N     (pcie_rx_n    ),
        .O_PCIE_TX_P     (pcie_tx_p    ),
        .O_PCIE_TX_N     (pcie_tx_n    ),

        // User I/O
        .I_USER_PB0      (pb0          ),
        .I_USER_PB1      (pb1          ),
        .O_USER_LED0     (led[0]       ),
        .O_USER_LED1     (led[1]       ),
        .O_USER_LED2     (led[2]       ),
        .O_USER_LED3     (led[3]       ),

        // UART
        .O_UART0_TXD     (uart_txd     ),
        .I_UART0_RXD     (uart_rxd     )
    );

    // -----------------------------------------------------------------------
    // Stimulus
    // -----------------------------------------------------------------------
    initial begin
        // Hold PCIe in reset for 100 ns, then release
        repeat(10) @(posedge clk_100mhz);
        pcie_perst_n = 1'b1;

        // Run for 10 us then quit
        #10_000;
        $display("[fpga_top_tb] Simulation complete at %0t ns", $realtime);
        $finish;
    end

endmodule

`default_nettype wire
