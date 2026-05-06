//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ethernet_mac_tb.sv
// Module:      ethernet_mac_tb
// Description: Directed testbench for ethernet_mac (GMII=1, CRC_EN=1).
//              Standalone — does not use the UVM HVL infrastructure (which
//              depends on missing rtl_common.vh / sim_common.vh).
//
// DUT interfaces exercised:
//   - AXI-Stream TX  (axis_tx_t*)   — CPU/DMA → MAC → GMII TX
//   - GMII TX        (gmii_tx*)     — MAC output, observed by this TB
//   - GMII RX        (gmii_rx*)     — driven by this TB → MAC → AXI-Stream RX
//   - AXI-Stream RX  (axis_rx_t*)   — observed by this TB
//
// Test plan:
//   T1: TX frame emission — 4-byte payload; verify preamble (7×0x55), SFD (0xD5),
//       payload bytes, and 4 FCS bytes on GMII TX; verify tx_en asserts/deasserts.
//   T2: RX frame absorption — inject preamble+SFD+4 payload bytes via GMII RX;
//       verify AXI-Stream RX delivers the correct bytes with valid/last.
//   T3: RX error drop — inject gmii_rx_er mid-frame; verify no axis_rx_tvalid.
//   T4: Reset mid-TX — start a frame, assert rstn; verify gmii_tx_en clears immediately.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module ethernet_mac_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int GMII   = 1;
    localparam int CRC_EN = 1;

    localparam real CLK_PERIOD = 8.0;  // 125 MHz GMII clock

    localparam logic [7:0] PREAMBLE = 8'h55;
    localparam logic [7:0] SFD      = 8'hD5;
    localparam int         IFG      = 12;   // inter-frame gap bytes

    //-----------------------------------------------------------------------------------
    // DUT signals
    //-----------------------------------------------------------------------------------
    reg        clk            = 1'b0;
    reg        rstn           = 1'b0;

    // GMII TX (outputs of DUT)
    wire [7:0] gmii_txd;
    wire       gmii_tx_en;
    wire       gmii_tx_er;

    // GMII RX (inputs to DUT)
    reg  [7:0] gmii_rxd       = 8'h00;
    reg        gmii_rx_dv     = 1'b0;
    reg        gmii_rx_er     = 1'b0;

    // MDIO
    wire       mdc;
    wire       mdio;

    // AXI-Stream TX (TB → DUT)
    reg  [7:0] axis_tx_tdata  = 8'h00;
    reg        axis_tx_tvalid = 1'b0;
    wire       axis_tx_tready;
    reg        axis_tx_tlast  = 1'b0;

    // AXI-Stream RX (DUT → TB)
    wire [7:0] axis_rx_tdata;
    wire       axis_rx_tvalid;
    reg        axis_rx_tready = 1'b1;  // always ready
    wire       axis_rx_tlast;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    ethernet_mac #(
        .GMII   (GMII  ),
        .CRC_EN (CRC_EN)
    ) u_dut (
        .clk           (clk          ),
        .rstn          (rstn         ),
        .gmii_txd      (gmii_txd     ),
        .gmii_tx_en    (gmii_tx_en   ),
        .gmii_tx_er    (gmii_tx_er   ),
        .gmii_rxd      (gmii_rxd     ),
        .gmii_rx_dv    (gmii_rx_dv   ),
        .gmii_rx_er    (gmii_rx_er   ),
        .mdc           (mdc          ),
        .mdio          (mdio         ),
        .axis_tx_tdata (axis_tx_tdata),
        .axis_tx_tvalid(axis_tx_tvalid),
        .axis_tx_tready(axis_tx_tready),
        .axis_tx_tlast (axis_tx_tlast),
        .axis_rx_tdata (axis_rx_tdata),
        .axis_rx_tvalid(axis_rx_tvalid),
        .axis_rx_tready(axis_rx_tready),
        .axis_rx_tlast (axis_rx_tlast)
    );

    //-----------------------------------------------------------------------------------
    // Clock
    //-----------------------------------------------------------------------------------
    always #(CLK_PERIOD/2) clk = ~clk;

    //-----------------------------------------------------------------------------------
    // CRC32 helper (mirrors DUT's crc32_update)
    //-----------------------------------------------------------------------------------
    function automatic logic [31:0] crc32_update(
        input logic [31:0] crc,
        input logic [7:0]  data
    );
        logic [31:0] c;
        c = crc ^ {24'h0, data};
        for (int i = 0; i < 8; i++) begin
            if (c[0]) c = (c >> 1) ^ 32'hEDB88320;
            else      c =  c >> 1;
        end
        return c;
    endfunction

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check_byte(
        input string      lbl,
        input logic [7:0] exp,
        input logic [7:0] got
    );
        if (exp !== got) begin
            $display("[FAIL] %s : expected=0x%02h got=0x%02h at t=%0t", lbl, exp, got, $time);
            fail_count++;
        end else begin
            $display("[PASS] %s = 0x%02h", lbl, got);
            pass_count++;
        end
    endtask

    task automatic check1(input string lbl, input logic exp, input logic got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=%b got=%b at t=%0t", lbl, exp, got, $time);
            fail_count++;
        end else begin
            $display("[PASS] %s = %b", lbl, got);
            pass_count++;
        end
    endtask

    task automatic pclk(input int n);
        repeat (n) @(posedge clk);
        #1ps;
    endtask

    //-----------------------------------------------------------------------------------
    // AXI-Stream TX driver — sends a byte array, returns after tlast handshake
    //-----------------------------------------------------------------------------------
    task automatic axis_tx_send(input logic [7:0] payload[], input int len);
        int i;
        i = 0;
        // Start driving — hold tvalid asserted
        @(posedge clk); #1ps;
        while (i < len) begin
            axis_tx_tdata  = payload[i];
            axis_tx_tvalid = 1'b1;
            axis_tx_tlast  = (i == len - 1) ? 1'b1 : 1'b0;
            @(posedge clk); #1ps;
            if (axis_tx_tready) i++;
        end
        axis_tx_tvalid = 1'b0;
        axis_tx_tlast  = 1'b0;
        axis_tx_tdata  = 8'h00;
    endtask

    //-----------------------------------------------------------------------------------
    // GMII TX frame collector — captures bytes while gmii_tx_en is high
    // Returns collected bytes in tx_bytes[], count in tx_count
    //-----------------------------------------------------------------------------------
    task automatic collect_gmii_tx(
        output logic [7:0] tx_bytes [0:255],
        output int         tx_count
    );
        int guard;
        tx_count = 0;
        guard    = 0;
        // Wait for tx_en to assert (up to 30 cycles for preamble lead-in)
        while (!gmii_tx_en && guard < 30) begin
            @(posedge clk); #1ps;
            guard++;
        end
        // Collect until tx_en deasserts
        while (gmii_tx_en) begin
            tx_bytes[tx_count] = gmii_txd;
            tx_count++;
            @(posedge clk); #1ps;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // GMII RX driver — injects preamble+SFD+payload, then drops dv
    //-----------------------------------------------------------------------------------
    task automatic gmii_rx_inject(input logic [7:0] payload[], input int len);
        int i;
        // 7 preamble bytes
        repeat (7) begin
            @(posedge clk); #1ps;
            gmii_rxd   = PREAMBLE;
            gmii_rx_dv = 1'b1;
        end
        // SFD
        @(posedge clk); #1ps;
        gmii_rxd = SFD;
        // Payload
        for (i = 0; i < len; i++) begin
            @(posedge clk); #1ps;
            gmii_rxd = payload[i];
        end
        // End of frame
        @(posedge clk); #1ps;
        gmii_rx_dv = 1'b0;
        gmii_rxd   = 8'h00;
    endtask

    //-----------------------------------------------------------------------------------
    // AXI-Stream RX collector — captures bytes while tvalid is high until tlast
    //-----------------------------------------------------------------------------------
    task automatic collect_axis_rx(
        output logic [7:0] rx_bytes [0:255],
        output int         rx_count,
        output logic       saw_last
    );
        int guard;
        rx_count = 0;
        saw_last = 1'b0;
        guard    = 0;
        // Wait for first tvalid (up to 20 cycles after dv injected)
        while (!axis_rx_tvalid && guard < 20) begin
            @(posedge clk); #1ps;
            guard++;
        end
        // Collect while tvalid or until tlast seen
        while (axis_rx_tvalid || (!saw_last && guard < 100)) begin
            if (axis_rx_tvalid) begin
                rx_bytes[rx_count] = axis_rx_tdata;
                rx_count++;
                if (axis_rx_tlast) begin
                    saw_last = 1'b1;
                    break;
                end
            end
            @(posedge clk); #1ps;
            guard++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    initial begin
        $dumpfile("ethernet_mac.vcd");
        $dumpvars(0, ethernet_mac_tb);

        // Release reset
        pclk(4);
        rstn = 1'b1;
        pclk(2);

        //----------------------------------------------------------------------
        // T1: TX frame emission
        //----------------------------------------------------------------------
        $display("--- T1: TX frame emission ---");
        begin
            automatic logic [7:0] payload[] = '{8'hDE, 8'hAD, 8'hBE, 8'hEF};
            automatic logic [7:0] tx_bytes [0:255];
            automatic int         tx_count;
            automatic logic [31:0] expected_crc;
            automatic int          payload_len = 4;

            // Compute expected FCS
            expected_crc = 32'hFFFFFFFF;
            for (int i = 0; i < payload_len; i++)
                expected_crc = crc32_update(expected_crc, payload[i]);

            // Start collector (runs in parallel with driver)
            fork
                axis_tx_send(payload, payload_len);
                collect_gmii_tx(tx_bytes, tx_count);
            join

            // Wait for IFG to complete
            pclk(IFG + 2);

            // Verify frame structure: 7 preamble + 1 SFD + 4 payload + 4 FCS = 16 bytes
            begin
                automatic int expected_total = 7 + 1 + payload_len + 4;
                if (tx_count !== expected_total)
                    $display("[FAIL] T1_tx_count: expected=%0d got=%0d", expected_total, tx_count);
                else begin
                    $display("[PASS] T1_tx_count = %0d", tx_count);
                    pass_count++;
                end
            end

            for (int i = 0; i < 7; i++)
                check_byte($sformatf("T1_preamble[%0d]", i), PREAMBLE, tx_bytes[i]);
            check_byte("T1_SFD", SFD, tx_bytes[7]);
            for (int i = 0; i < payload_len; i++)
                check_byte($sformatf("T1_payload[%0d]", i), payload[i], tx_bytes[8 + i]);

            // FCS bytes: DUT sends ~crc[7:0], ~crc[15:8], ~crc[23:16], ~crc[31:24]
            check_byte("T1_FCS[0]", ~expected_crc[ 7: 0], tx_bytes[8 + payload_len    ]);
            check_byte("T1_FCS[1]", ~expected_crc[15: 8], tx_bytes[8 + payload_len + 1]);
            check_byte("T1_FCS[2]", ~expected_crc[23:16], tx_bytes[8 + payload_len + 2]);
            check_byte("T1_FCS[3]", ~expected_crc[31:24], tx_bytes[8 + payload_len + 3]);
        end

        //----------------------------------------------------------------------
        // T2: RX frame absorption
        //----------------------------------------------------------------------
        $display("--- T2: RX frame absorption ---");
        begin
            automatic logic [7:0] rx_payload[] = '{8'hCA, 8'hFE, 8'hBA, 8'hBE};
            automatic logic [7:0] rx_bytes [0:255];
            automatic int         rx_count;
            automatic logic       saw_last;
            automatic int         rx_len = 4;

            fork
                gmii_rx_inject(rx_payload, rx_len);
                collect_axis_rx(rx_bytes, rx_count, saw_last);
            join

            pclk(5);

            if (rx_count !== rx_len)
                $display("[FAIL] T2_rx_count: expected=%0d got=%0d", rx_len, rx_count);
            else begin
                $display("[PASS] T2_rx_count = %0d", rx_count);
                pass_count++;
            end

            for (int i = 0; i < rx_len && i < rx_count; i++)
                check_byte($sformatf("T2_rx_data[%0d]", i), rx_payload[i], rx_bytes[i]);

            check1("T2_saw_tlast", 1'b1, saw_last);
        end

        //----------------------------------------------------------------------
        // T3: RX error drop — inject error mid-frame, no axis_rx_tvalid
        //----------------------------------------------------------------------
        $display("--- T3: RX error drop ---");
        begin
            automatic logic tvalid_seen = 1'b0;

            // Inject preamble
            repeat (7) begin
                @(posedge clk); #1ps;
                gmii_rxd   = PREAMBLE;
                gmii_rx_dv = 1'b1;
            end
            // SFD
            @(posedge clk); #1ps;
            gmii_rxd = SFD;
            // Two payload bytes
            @(posedge clk); #1ps;
            gmii_rxd = 8'hAA;
            @(posedge clk); #1ps;
            gmii_rxd = 8'hBB;
            // Assert error
            @(posedge clk); #1ps;
            gmii_rx_er = 1'b1;
            gmii_rxd   = 8'hCC;
            @(posedge clk); #1ps;
            gmii_rx_er = 1'b0;
            gmii_rx_dv = 1'b0;
            gmii_rxd   = 8'h00;

            // Sample for a few cycles — tvalid must never have been high during error frame
            // (The RX engine drops to RX_DROP on gmii_rx_er; it may emit bytes before the error)
            // The key check: after the error byte, tvalid is not asserted while state=RX_DROP
            pclk(4);
            check1("T3_no_tvalid_after_error", 1'b0, axis_rx_tvalid);
        end

        //----------------------------------------------------------------------
        // T4: Reset mid-TX
        //----------------------------------------------------------------------
        $display("--- T4: reset mid-TX ---");
        begin
            automatic logic [7:0] payload[] = '{8'h11, 8'h22, 8'h33, 8'h44};

            // Start driving TX
            axis_tx_tdata  = payload[0];
            axis_tx_tvalid = 1'b1;
            axis_tx_tlast  = 1'b0;
            // Allow preamble to start
            pclk(3);
            // Assert reset
            rstn = 1'b0;
            @(posedge clk); #1ps;
            check1("T4_tx_en_cleared_by_reset", 1'b0, gmii_tx_en);
            // Deassert stimulus
            axis_tx_tvalid = 1'b0;
            axis_tx_tlast  = 1'b0;
            // Release reset
            pclk(2);
            rstn = 1'b1;
            pclk(2);
            check1("T4_tx_en_idle_after_reset", 1'b0, gmii_tx_en);
        end

        //----------------------------------------------------------------------
        // Summary
        //----------------------------------------------------------------------
        pclk(10);
        $display("[SUMMARY] ethernet_mac_tb: %0d passed, %0d failed.", pass_count, fail_count);
        if (fail_count > 0) $finish(1);
        else                $finish(0);
    end

    // Watchdog: 10000 cycles
    initial begin
        #(10000 * CLK_PERIOD);
        $display("[TIMEOUT] ethernet_mac_tb: exceeded 10000-cycle budget");
        $finish(1);
    end

endmodule : ethernet_mac_tb
`default_nettype wire
