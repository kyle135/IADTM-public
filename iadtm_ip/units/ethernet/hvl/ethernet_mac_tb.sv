// ============================================================================
// File:    ethernet_mac_tb.sv
// Module:  ethernet_mac_tb
// Tests:
//   T1 - Reset: all outputs idle
//   T2 - TX path: drive short 4-byte frame, observe preamble+SFD+payload+FCS on GMII
//   T3 - RX path: inject preamble+SFD+payload on GMII, observe AXI-Stream output
//   T4 - RX error frame: inject error byte, verify DROP
//   T5 - waitrequest-like: axis_tx_tready only in TX_PAYLOAD state
// ============================================================================
`timescale 1ns/1ps

module ethernet_mac_tb;

    localparam integer GMII   = 1;
    localparam integer CRC_EN = 0;  // No CRC for simplicity

    reg        clk;
    reg        rst_n;

    wire [7:0] gmii_txd;
    wire       gmii_tx_en;
    wire       gmii_tx_er;
    reg  [7:0] gmii_rxd;
    reg        gmii_rx_dv;
    reg        gmii_rx_er;
    wire       mdc;
    wire       mdio;

    reg  [7:0] axis_tx_tdata;
    reg        axis_tx_tvalid;
    wire       axis_tx_tready;
    reg        axis_tx_tlast;

    wire [7:0] axis_rx_tdata;
    wire       axis_rx_tvalid;
    reg        axis_rx_tready;
    wire       axis_rx_tlast;

    integer pass_count;
    integer fail_count;
    integer timeout;

    initial clk = 1'b0;
    always #4 clk = ~clk;  // 125 MHz

    ethernet_mac #(.GMII(GMII), .CRC_EN(CRC_EN)) u_dut (
        .clk           (clk           ),
        .rst_n          (rst_n          ),
        .gmii_txd      (gmii_txd      ),
        .gmii_tx_en    (gmii_tx_en    ),
        .gmii_tx_er    (gmii_tx_er    ),
        .gmii_rxd      (gmii_rxd      ),
        .gmii_rx_dv    (gmii_rx_dv    ),
        .gmii_rx_er    (gmii_rx_er    ),
        .mdc           (mdc           ),
        .mdio          (mdio          ),
        .axis_tx_tdata (axis_tx_tdata ),
        .axis_tx_tvalid(axis_tx_tvalid),
        .axis_tx_tready(axis_tx_tready),
        .axis_tx_tlast (axis_tx_tlast ),
        .axis_rx_tdata (axis_rx_tdata ),
        .axis_rx_tvalid(axis_rx_tvalid),
        .axis_rx_tready(axis_rx_tready),
        .axis_rx_tlast (axis_rx_tlast )
    );

    task check_bit;
        input [127:0] lbl;
        input         got;
        input         exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=%0b exp=%0b", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s", lbl);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_byte;
        input [127:0] lbl;
        input [7:0]   got;
        input [7:0]   exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=0x%0h exp=0x%0h", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%0h", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    initial begin
        pass_count      = 0;
        fail_count      = 0;
        rst_n            = 1'b0;
        gmii_rxd        = 8'h00;
        gmii_rx_dv      = 1'b0;
        gmii_rx_er      = 1'b0;
        axis_tx_tdata   = 8'h00;
        axis_tx_tvalid  = 1'b0;
        axis_tx_tlast   = 1'b0;
        axis_rx_tready  = 1'b1;

        // T1 - Reset
        repeat (4) @(posedge clk); #1;
        check_bit("T1_gmii_tx_en_lo", gmii_tx_en, 1'b0);
        check_bit("T1_axis_rx_valid_lo", axis_rx_tvalid, 1'b0);
        @(negedge clk); rst_n = 1'b1;

        // T2 - TX: send 4 byte frame [0xDE, 0xAD, 0xBE, 0xEF]
        // Wait for TX_IDLE then start driving
        @(posedge clk); #1;
        // Begin driving: preamble emitted automatically
        // We wait until axis_tx_tready goes high (TX_PAYLOAD state)
        timeout = 0;
        while (axis_tx_tready !== 1'b1 && timeout < 200) begin
            @(negedge clk);
            axis_tx_tdata  = 8'hDE;
            axis_tx_tvalid = 1'b1;
            axis_tx_tlast  = 1'b0;
            @(posedge clk); #1;
            timeout = timeout + 1;
        end
        // First byte
        check_bit("T2_tready_hi", axis_tx_tready, 1'b1);
        @(negedge clk); axis_tx_tdata = 8'hDE; axis_tx_tvalid = 1'b1; axis_tx_tlast = 1'b0;
        @(posedge clk); #1;
        check_byte("T2_txd_DE", gmii_txd, 8'hDE);
        @(negedge clk); axis_tx_tdata = 8'hAD; axis_tx_tvalid = 1'b1; axis_tx_tlast = 1'b0;
        @(posedge clk); #1;
        check_byte("T2_txd_AD", gmii_txd, 8'hAD);
        @(negedge clk); axis_tx_tdata = 8'hBE; axis_tx_tvalid = 1'b1; axis_tx_tlast = 1'b0;
        @(posedge clk); #1;
        check_byte("T2_txd_BE", gmii_txd, 8'hBE);
        @(negedge clk); axis_tx_tdata = 8'hEF; axis_tx_tvalid = 1'b1; axis_tx_tlast = 1'b1;
        @(posedge clk); #1;
        check_byte("T2_txd_EF", gmii_txd, 8'hEF);
        @(negedge clk); axis_tx_tvalid = 1'b0; axis_tx_tlast = 1'b0;
        // Wait for IFG to complete
        repeat (20) @(posedge clk);

        // T3 - RX: inject preamble + SFD + payload
        axis_rx_tready = 1'b1;
        @(negedge clk);
        // Send 2 preamble bytes + SFD
        gmii_rxd = 8'h55; gmii_rx_dv = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); gmii_rxd = 8'h55;
        @(posedge clk); #1;
        @(negedge clk); gmii_rxd = 8'hD5;  // SFD
        @(posedge clk); #1;
        // payload bytes - RX_PAYLOAD state now
        // On next posedge gmii_rxd=AA is captured -> axis_rx_tdata=AA on the posedge after that
        @(negedge clk); gmii_rxd = 8'hAA;
        @(posedge clk); #1;  // AA captured by DUT -> axis_rx_tdata=AA, tvalid=1
        check_byte("T3_rx_data_AA", axis_rx_tdata, 8'hAA);
        check_bit("T3_rx_valid", axis_rx_tvalid, 1'b1);
        @(negedge clk); gmii_rxd = 8'h00; gmii_rx_dv = 1'b0;
        @(posedge clk); #1;
        check_bit("T3_rx_last", axis_rx_tlast, 1'b1);

        // T4 - RX error frame: inject error, ensure DROP
        @(negedge clk);
        gmii_rxd = 8'h55; gmii_rx_dv = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); gmii_rxd = 8'hD5;
        @(posedge clk); #1;
        @(negedge clk); gmii_rxd = 8'hAA; gmii_rx_er = 1'b1;
        @(posedge clk); #1;
        gmii_rx_er = 1'b0;
        @(negedge clk); gmii_rxd = 8'h00; gmii_rx_dv = 1'b0;
        @(posedge clk); #1;
        // After error, axis_rx_tvalid should go low
        check_bit("T4_rx_valid_drop", axis_rx_tvalid, 1'b0);

        // T5 - tready only high in PAYLOAD state (not idle)
        @(negedge clk); axis_tx_tvalid = 1'b0;
        @(posedge clk); #1;
        check_bit("T5_tready_idle", axis_tx_tready, 1'b0);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule
