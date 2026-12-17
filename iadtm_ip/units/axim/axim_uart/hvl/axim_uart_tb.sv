// =============================================================================
// Copyright (c) 2025 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
// File:    axim_uart_tb.sv
// Module:  axim_uart_tb
// Purpose: Self-checking directed testbench for the axim_uart TOP-LEVEL unit
//          (AXI4 register file + TX/RX UART composition).
//
//   REWORK (2026-10-07): the previous version of this file instantiated a
//   module named `axim_uart_transmitter`, which does not exist anywhere in
//   the repository (the real shared IP is `uart_transmitter`), so this TB
//   could never have compiled. It also only ever exercised the bare
//   transmitter sub-IP directly, bypassing the AXI register file entirely
//   (which, at the time, did not exist). Now that `axim_uart.sv` implements
//   a real AXI4 slave register file (see its own header comment for the
//   register map), this TB drives the DUT exclusively through its AXI4
//   slave port, as a real AXI master would.
//
//   What is tested:
//     T01  Reset state: STATUS reads tx_ready=1, rx_valid=0, rx_overrun=0.
//     T02  BAUD register write-then-readback of a rate above 65535, and byte
//          writes that change only their own byte lanes.
//     T03  CTRL register write-then-readback (oversampling/stop/data count).
//     T04  TXDATA write triggers a transmission: STATUS.tx_ready drops while
//          busy, TxD falls (start bit) shortly after, and tx_ready returns
//          once the (independently-verified, see uart_transmitter_tb) frame
//          completes.
//     T05  RX: drive RxD with a manually bit-banged 8N1 frame at the BAUD
//          register's rate (the timing generator's bit period), confirm
//          STATUS.rx_valid sets, RXDATA reads the correct byte, and reading
//          RXDATA clears rx_valid.
//     T06  RX overrun: two back-to-back RX bytes without an intervening
//          RXDATA read set STATUS.rx_overrun; writing CTRL[9]=1 clears it.
//     T07  SLVERR: writing/reading an out-of-range register address returns
//          RESP_SLVERR with no register side effect.
//     T08  CTRL parity bits (CTRL[5:4]) write-then-readback.
//     T09  TX framing matrix: every combination of 5-8 data bits, 1 or 2 stop
//          bits, and no/even/odd parity. A bit-level monitor on TxD samples each
//          bit at mid-bit and checks start, data (LSB first), parity, stop, and
//          the total frame length (from the transmitter's busy falling edge).
//     T10  TX framing in the 13x oversampling mode (different bit period).
//     T11  RX framing matrix: 5-8 data bits x none/even/odd parity at 16x,
//          plus 13x frames; RX follows BAUD and CTRL like TX.
//     T12  RX error frames (low stop bit, wrong parity) are dropped, and the
//          next clean frame is received.
//
//   Method:
//     Local AXI4 single-beat helper tasks (axi_write/axi_read) drive the
//     DUT's AXI4 slave port using poll loops on the handshake signals
//     (awready/wready/bvalid, arready/rvalid) rather than fixed cycle counts,
//     so the tasks are robust to the DUT's internal FSM latency. A #1 settle
//     delay follows every `@(posedge clk)` before any DUT-driven signal is
//     sampled, avoiding the classic same-edge NBA/read race.
//
//     Bit-level UART framing is checked here by a monitor on TxD (T09/T10); the
//     shared uart_transmitter_tb.sv checks the bare transmitter independently.
// =============================================================================
`default_nettype none
`timescale 1ns / 1ps

module axim_uart_tb;

    // -------------------------------------------------------------------------
    // Simulation / DUT parameters
    // -------------------------------------------------------------------------
    localparam int CLK_HALF  = 5;            // 100 MHz system clock (10 ns period)
    localparam int CLK_FREQ  = 16_000_000;   // Nominal 16 MHz fed to the DUT -> fast RX/TX bit periods in sim
    localparam int AXA = 32;
    localparam int AXL =  8;
    localparam int AXS =  3;
    localparam int AXT =  2;
    localparam int AXD = 32;
    localparam int AXB = AXD/8;
    localparam int AXR =  2;

    localparam [5:0] ADDR_TXDATA = 6'h00;
    localparam [5:0] ADDR_BAUD   = 6'h04;
    localparam [5:0] ADDR_CTRL   = 6'h08;
    localparam [5:0] ADDR_STATUS = 6'h0C;
    localparam [5:0] ADDR_RXDATA = 6'h10;
    localparam [5:0] ADDR_BOGUS  = 6'h3F;   // not decoded -> SLVERR

    localparam [AXR-1:0] RESP_OKAY   = 2'b00;
    localparam [AXR-1:0] RESP_SLVERR = 2'b10;

    localparam int TX_BAUD         = 160_000;            // BAUD register value used for the TX tests: 100 clocks
                                                         // per bit, a rate that needs more than 16 bits of BAUD

    // -------------------------------------------------------------------------
    // DUT ports
    // -------------------------------------------------------------------------
    logic             clk;
    logic             rst_n;

    logic [AXA-1:0]   awaddr;
    logic [AXL-1:0]   awlen  = '0;
    logic [AXS-1:0]   awsize = '0;
    logic [AXT-1:0]   awburst = '0;
    logic             awvalid;
    wire              awready;

    logic [AXD-1:0]   wdata;
    logic [AXB-1:0]   wstrb;
    logic             wlast;
    logic             wvalid;
    wire              wready;

    wire [AXR-1:0]    bresp;
    wire              bvalid;
    logic             bready;

    logic [AXA-1:0]   araddr;
    logic [AXL-1:0]   arlen  = '0;
    logic [AXS-1:0]   arsize = '0;
    logic [AXT-1:0]   arburst = '0;
    logic             arvalid;
    wire              arready;

    wire [AXD-1:0]    rdata;
    wire [AXR-1:0]    rresp;
    wire              rvalid;
    wire              rlast;
    logic             rready;

    wire              TxD;
    logic             RxD = 1'b1;   // idle-high (mark)

    // -------------------------------------------------------------------------
    // Test counters
    // -------------------------------------------------------------------------
    int fail_count = 0;
    int pass_count = 0;

    // -------------------------------------------------------------------------
    // DUT instantiation
    // -------------------------------------------------------------------------
    axim_uart
    #( .CLK_FREQ ( CLK_FREQ ),
       .AXA      ( AXA      ),
       .AXL      ( AXL      ),
       .AXS      ( AXS      ),
       .AXT      ( AXT      ),
       .AXD      ( AXD      ),
       .AXB      ( AXB      ),
       .AXR      ( AXR      ))
    u_DUT (
        .s_axim_clk      ( clk      ),
        .s_axim_rst_n    ( rst_n    ),
        .s_axim_awaddr   ( awaddr   ),
        .s_axim_awlen    ( awlen    ),
        .s_axim_awsize   ( awsize   ),
        .s_axim_awburst  ( awburst  ),
        .s_axim_awvalid  ( awvalid  ),
        .s_axim_awready  ( awready  ),
        .s_axim_wdata    ( wdata    ),
        .s_axim_wstrb    ( wstrb    ),
        .s_axim_wlast    ( wlast    ),
        .s_axim_wvalid   ( wvalid   ),
        .s_axim_wready   ( wready   ),
        .s_axim_bresp    ( bresp    ),
        .s_axim_bvalid   ( bvalid   ),
        .s_axim_bready   ( bready   ),
        .s_axim_araddr   ( araddr   ),
        .s_axim_arlen    ( arlen    ),
        .s_axim_arsize   ( arsize   ),
        .s_axim_arburst  ( arburst  ),
        .s_axim_arvalid  ( arvalid  ),
        .s_axim_arready  ( arready  ),
        .s_axim_rdata    ( rdata    ),
        .s_axim_rresp    ( rresp    ),
        .s_axim_rvalid   ( rvalid   ),
        .s_axim_rlast    ( rlast    ),
        .s_axim_rready   ( rready   ),
        .TxD             ( TxD      ),
        .RxD             ( RxD      )
    );

    // -------------------------------------------------------------------------
    // Clock generation
    // -------------------------------------------------------------------------
    initial clk = 1'b1;
    always  #(CLK_HALF) clk = ~clk;

    // -------------------------------------------------------------------------
    // Timeout
    // -------------------------------------------------------------------------
    initial begin
        #5ms;
        $display("[TEST][ERROR] Timeout at %t", $realtime);
        $finish;
    end

    // =========================================================================
    // AXI4 single-beat helper tasks.
    //
    // Handshakes are detected AT the clock edge (before the DUT's non-blocking
    // updates land), which is where the DUT samples them; the DUT drops its
    // ready/valid on that same edge, so sampling 1 ns after the edge would miss
    // the handshake and hang. Stimulus changes 1 ns after the edge.
    // =========================================================================
    task automatic axi_write(input [AXA-1:0] a_addr, input [AXD-1:0] a_data,
                              input [AXB-1:0] a_strb, output [AXR-1:0] o_bresp);
        begin
            @(posedge clk); #1;
            awaddr  = a_addr;
            awvalid = 1'b1;
            wdata   = a_data;
            wstrb   = a_strb;
            wlast   = 1'b1;
            wvalid  = 1'b1;
            bready  = 1'b0;

            do @(posedge clk); while (!(awvalid && awready));
            #1 awvalid = 1'b0;

            do @(posedge clk); while (!(wvalid && wready));
            #1 wvalid = 1'b0;
            wlast  = 1'b0;
            bready = 1'b1;

            do @(posedge clk); while (!(bvalid && bready));
            o_bresp = bresp;
            #1 bready = 1'b0;
        end
    endtask

    task automatic axi_read(input [AXA-1:0] a_addr, output [AXD-1:0] o_rdata, output [AXR-1:0] o_rresp);
        begin
            @(posedge clk); #1;
            araddr  = a_addr;
            arvalid = 1'b1;
            rready  = 1'b1;

            do @(posedge clk); while (!(arvalid && arready));
            #1 arvalid = 1'b0;

            do @(posedge clk); while (!(rvalid && rready));
            o_rdata = rdata;
            o_rresp = rresp;
            #1 rready = 1'b0;
        end
    endtask

    // The bit period in system clocks: the timing generator's average rate is
    // exact, so a bit is CLK_FREQ / baud clocks at 16x and 13x alike.
    function automatic int gen_bit_clks(input int baud);
        gen_bit_clks = (CLK_FREQ + baud / 2) / baud;
    endfunction

    // Drive one frame onto RxD, LSB first: start, nbits data, optional parity
    // (pmode 0 none, 1 even, 2 odd; bad_par inverts it), one stop bit at stop_lvl.
    task automatic send_rx_frame(input [7:0] a_byte, input int nbits, input int pmode,
                                 input logic bad_par, input logic stop_lvl, input int bclks);
        logic par;
        begin
            par = ((pmode == 2) ? 1'b1 : 1'b0) ^ (^(a_byte & (8'hFF >> (8 - nbits)))) ^ bad_par;
            RxD = 1'b0;                                   // start bit
            repeat (bclks) @(posedge clk);
            for (int b = 0; b < nbits; b++) begin
                RxD = a_byte[b];
                repeat (bclks) @(posedge clk);
            end
            if (pmode != 0) begin
                RxD = par;                                // parity bit
                repeat (bclks) @(posedge clk);
            end
            RxD = stop_lvl;                               // stop bit
            repeat (bclks) @(posedge clk);
            RxD = 1'b1;
            repeat (bclks) @(posedge clk);
        end
    endtask

    // One 8N1 byte at the BAUD rate the RX tests run at (TX_BAUD, 16x).
    task automatic send_rx_byte(input [7:0] a_byte);
        send_rx_frame(a_byte, 8, 0, 1'b0, 1'b1, gen_bit_clks(TX_BAUD));
    endtask

    // Send one clean frame in the given format and check that RXDATA gets it.
    task automatic rx_frame_test(input string what, input [7:0] data, input int nbits,
                                 input int pmode, input logic osr13);
        logic [AXD-1:0] st, rd;
        logic [AXR-1:0] rr, wr;
        begin
            axi_write(ADDR_CTRL, {26'd0, (pmode == 2), (pmode != 0), 2'(nbits - 5), 1'b0, osr13}, 4'b0001, wr);
            repeat (100) @(posedge clk);          // timing generator switches to the new rate
            send_rx_frame(data, nbits, pmode, 1'b0, 1'b1, gen_bit_clks(TX_BAUD));
            axi_read(ADDR_STATUS, st, rr);
            check_eq(11, {what, " rx_valid"}, st[0], 1'b1);
            axi_read(ADDR_RXDATA, rd, rr);
            check_eq(11, {what, " RXDATA"}, rd[7:0], data & (8'hFF >> (8 - nbits)));
        end
    endtask

    task automatic check_eq(input int tnum, input string what, input logic [63:0] got, input logic [63:0] exp);
        begin
            if (got !== exp) begin
                $display("[T%0d][FAIL] %s: got=0x%0h expected=0x%0h", tnum, what, got, exp);
                fail_count++;
            end else begin
                $display("[T%0d][PASS] %s: 0x%0h", tnum, what, got);
                pass_count++;
            end
        end
    endtask

    // =========================================================================
    // TX frame monitor. Armed by the test, it triggers on the start bit (falling
    // edge of TxD) and samples every bit at mid-bit, so it decodes the frame the
    // way a receiver would.
    // =========================================================================
    int          cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;

    // End of frame = the transmitter FSM returning to idle (the line is high for the
    // stop bits, so the end of the last stop bit cannot be seen on TxD itself).
    int          busy_fall_cyc = 0;
    always @(negedge u_DUT.w_tx_busy) busy_fall_cyc = cyc;

    logic        mon_arm = 1'b0, mon_done = 1'b0, mon_par_en = 1'b0;
    int          mon_bit_clks = 100, mon_nbits = 8, mon_stops = 1, mon_t0 = 0;
    logic [7:0]  mon_data = '0;
    logic        mon_start = 1'b1, mon_par = 1'b0, mon_stop_ok = 1'b0;

    always @(negedge TxD) begin
        if (mon_arm) begin
            mon_arm     = 1'b0;
            mon_done    = 1'b0;
            mon_stop_ok = 1'b1;
            mon_data    = '0;
            mon_t0      = cyc;
            repeat (mon_bit_clks / 2) @(posedge clk);
            mon_start = TxD;
            for (int i = 0; i < mon_nbits; i++) begin
                repeat (mon_bit_clks) @(posedge clk);
                mon_data[i] = TxD;
            end
            if (mon_par_en) begin
                repeat (mon_bit_clks) @(posedge clk);
                mon_par = TxD;
            end
            for (int s = 0; s < mon_stops; s++) begin
                repeat (mon_bit_clks) @(posedge clk);
                if (TxD !== 1'b1) mon_stop_ok = 1'b0;
            end
            mon_done = 1'b1;
        end
    end

    // Send one byte with the given line format and check the whole frame. The bit
    // period is CLK_FREQ / TX_BAUD clocks (gen_bit_clks) at either oversampling rate.
    task automatic tx_frame_test(input string what, input [7:0] data, input int nbits,
                                  input logic par_en, input logic par_odd,
                                  input int stops, input logic osr13);
        logic [7:0]  mask, exp_data;
        logic        exp_par;
        logic [AXD-1:0] st;
        logic [AXR-1:0] rr, wr;
        int          bit_clks, exp_clks, t_ready;
        begin
            bit_clks = gen_bit_clks(TX_BAUD);
            mask     = 8'hFF >> (8 - nbits);
            exp_data = data & mask;
            exp_par  = par_odd ^ (^exp_data);

            axi_write(ADDR_CTRL, {26'd0, par_odd, par_en, 2'(nbits - 5), (stops == 2), osr13}, 4'b0001, wr);
            repeat (100) @(posedge clk);          // timing generator switches to the new rate

            mon_bit_clks = bit_clks;
            mon_nbits    = nbits;
            mon_par_en   = par_en;
            mon_stops    = stops;
            mon_done     = 1'b0;
            mon_arm      = 1'b1;
            axi_write(ADDR_TXDATA, {24'd0, data}, 4'b0001, wr);
            wait (mon_done);

            check_eq(9, {what, " start bit"}, mon_start, 1'b0);
            check_eq(9, {what, " data"},      mon_data & mask, exp_data);
            if (par_en) check_eq(9, {what, " parity"}, mon_par, exp_par);
            check_eq(9, {what, " stop bit(s)"}, mon_stop_ok, 1'b1);

            // tx_ready returns once the transmitter has finished the frame (incl. every stop bit)
            do axi_read(ADDR_STATUS, st, rr); while (!st[3]);
            t_ready  = busy_fall_cyc - mon_t0;
            exp_clks = (1 + nbits + (par_en ? 1 : 0) + stops) * bit_clks;
            check_eq(9, {what, " frame length within a quarter bit"},
                     (t_ready >= exp_clks - bit_clks / 4) && (t_ready <= exp_clks + bit_clks / 4), 1'b1);
            check_eq(9, {what, " idle-high after frame"}, TxD, 1'b1);
        end
    endtask

    // =========================================================================
    // Main stimulus
    // =========================================================================
    logic [AXD-1:0] rdval;
    logic [AXR-1:0] rrval;
    logic [AXR-1:0] wrval;

    initial begin
        $timeformat(-9, 3, " ns", 0);
        $dumpfile("axim_uart_tb.vcd");
        $dumpvars(0, axim_uart_tb);
        $dumpon;

        rst_n   = 1'b0;
        awaddr  = '0; awvalid = 1'b0;
        wdata   = '0; wstrb = '0; wlast = 1'b0; wvalid = 1'b0;
        bready  = 1'b0;
        araddr  = '0; arvalid = 1'b0;
        rready  = 1'b0;
        RxD     = 1'b1;
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        repeat (5) @(posedge clk);

        // --- T01: reset state ---------------------------------------------
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(1, "STATUS resp", rrval, RESP_OKAY);
        // Bit 1 (clk_en) is the free-running tick strobe, so any one read of it is arbitrary.
        check_eq(1, "STATUS after reset (tx_ready=1,rx_valid=0,rx_overrun=0)",
                 {rdval[3:2], rdval[0]}, 3'b100);

        // --- T02: BAUD register write/readback -----------------------------
        axi_write(ADDR_BAUD, 32'd115_200, 4'b1111, wrval);     // a 16-bit BAUD stored 49664
        check_eq(2, "BAUD write resp", wrval, RESP_OKAY);
        axi_read(ADDR_BAUD, rdval, rrval);
        check_eq(2, "BAUD readback above 16 bits", rdval, 32'd115_200);
        axi_write(ADDR_BAUD, 32'hA5A5_4800, 4'b0011, wrval);   // WSTRB writes only its byte lanes
        axi_read(ADDR_BAUD, rdval, rrval);
        check_eq(2, "BAUD bytes 0-1 alone keep bytes 2-3", rdval, 32'h0001_4800);
        axi_write(ADDR_BAUD, 32'hFFFF_FFFF, 4'b1000, wrval);
        axi_read(ADDR_BAUD, rdval, rrval);
        check_eq(2, "BAUD byte 3 alone", rdval, 32'hFF01_4800);

        // Restore a BAUD fast enough to keep the TX test's frame short in sim.
        axi_write(ADDR_BAUD, TX_BAUD, 4'b1111, wrval);
        check_eq(2, "BAUD restore resp", wrval, RESP_OKAY);

        // --- T03: CTRL register write/readback ------------------------------
        // oversampling_mode=1, stop_count=1, data_count=2'b11
        axi_write(ADDR_CTRL, 32'h0000_000F, 4'b0001, wrval);
        check_eq(3, "CTRL write resp", wrval, RESP_OKAY);
        axi_read(ADDR_CTRL, rdval, rrval);
        check_eq(3, "CTRL readback", rdval[3:0], 4'hF);

        // Put CTRL back to 8N1 / 16x oversampling for the rest of the test.
        axi_write(ADDR_CTRL, 32'h0000_000C, 4'b0001, wrval);
        check_eq(3, "CTRL restore resp", wrval, RESP_OKAY);

        // --- T04: TXDATA write triggers a transmission -----------------------
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(4, "STATUS tx_ready before TX", rdval[3], 1'b1);

        axi_write(ADDR_TXDATA, 32'h0000_00A5, 4'b0001, wrval);
        check_eq(4, "TXDATA write resp", wrval, RESP_OKAY);

        // The wrapper latches busy immediately on the write; confirm that,
        // then let the frame run to completion and confirm tx_ready returns
        // and TxD is back to idle-high (if the transmitter never actually
        // started, r_tx_busy would latch forever and this would correctly
        // fail/timeout rather than false-pass). Precise mid-frame TxD sampling
        // is intentionally not attempted here -- see uart_transmitter_tb.sv
        // for bit-exact 8N1 framing verification of the shared sub-IP.
        repeat (2) @(posedge clk);
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(4, "STATUS tx_busy during TX", rdval[3], 1'b0);

        // Wait generously for the (independently-verified) frame to finish,
        // then confirm tx_ready returns and TxD is back to idle-high.
        repeat (2000) @(posedge clk);
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(4, "STATUS tx_ready after TX", rdval[3], 1'b1);
        check_eq(4, "TxD idle-high after TX", TxD, 1'b1);

        // --- T05: RX capture + read-clears-valid -----------------------------
        send_rx_byte(8'h3C);
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(5, "STATUS rx_valid after RX", rdval[0], 1'b1);
        axi_read(ADDR_RXDATA, rdval, rrval);
        check_eq(5, "RXDATA value", rdval[7:0], 8'h3C);
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(5, "STATUS rx_valid clears after RXDATA read", rdval[0], 1'b0);

        // --- T06: RX overrun --------------------------------------------------
        send_rx_byte(8'h11);
        send_rx_byte(8'h22);   // arrives before T06's first byte is read -> overrun
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(6, "STATUS rx_overrun set", rdval[2], 1'b1);
        // Clear the overrun flag (CTRL[9], upper byte strobe) without disturbing
        // the lower CTRL byte (oversampling/stop/data count).
        axi_write(ADDR_CTRL, 32'h0000_0200, 4'b0010, wrval);
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(6, "STATUS rx_overrun cleared", rdval[2], 1'b0);
        axi_read(ADDR_RXDATA, rdval, rrval);   // drain the pending byte for cleanliness

        // --- T07: SLVERR on out-of-range address -------------------------------
        axi_write(ADDR_BOGUS, 32'hDEAD_BEEF, 4'b1111, wrval);
        check_eq(7, "Out-of-range write resp == SLVERR", wrval, RESP_SLVERR);
        axi_read(ADDR_BOGUS, rdval, rrval);
        check_eq(7, "Out-of-range read resp == SLVERR", rrval, RESP_SLVERR);

        // --- T08: CTRL parity bits readback ---------------------------------------
        axi_write(ADDR_CTRL, 32'h0000_0030, 4'b0001, wrval);   // parity_odd=1, parity_en=1
        axi_read(ADDR_CTRL, rdval, rrval);
        check_eq(8, "CTRL parity bits readback", rdval[5:0], 6'h30);
        axi_write(ADDR_CTRL, 32'h0000_0010, 4'b0001, wrval);   // parity_odd=0, parity_en=1
        axi_read(ADDR_CTRL, rdval, rrval);
        check_eq(8, "CTRL parity_en alone readback", rdval[5:0], 6'h10);

        // --- T09: TX framing matrix (5-8 data bits x 1/2 stop bits x none/even/odd) --
        for (int nb = 5; nb <= 8; nb++) begin
            for (int sb = 1; sb <= 2; sb++) begin
                for (int pm = 0; pm < 3; pm++) begin   // 0 none, 1 even, 2 odd
                    tx_frame_test($sformatf("%0db/%0ds/%s", nb, sb, (pm == 0) ? "N" : (pm == 1) ? "E" : "O"),
                                  8'hA5 ^ 8'(nb * 37 + sb * 11 + pm * 5), nb, (pm != 0), (pm == 2), sb, 1'b0);
                end
            end
        end

        // --- T10: TX framing in 13x oversampling mode -------------------------------
        tx_frame_test("13x 8b/1s/N", 8'h5A, 8, 1'b0, 1'b0, 1, 1'b1);
        tx_frame_test("13x 7b/2s/O", 8'h2D, 7, 1'b1, 1'b1, 2, 1'b1);

        // --- T11: RX framing matrix (5-8 data bits x none/even/odd, 16x and 13x) ----
        for (int nb = 5; nb <= 8; nb++)
            for (int pm = 0; pm < 3; pm++)
                rx_frame_test($sformatf("RX %0db/%s", nb, (pm == 0) ? "N" : (pm == 1) ? "E" : "O"),
                              8'h96 ^ 8'(nb * 29 + pm * 7), nb, pm, 1'b0);
        rx_frame_test("RX 13x 8b/N", 8'hC5, 8, 0, 1'b1);
        rx_frame_test("RX 13x 7b/O", 8'h3A, 7, 2, 1'b1);

        // --- T12: RX error frames are dropped -----------------------------------------
        axi_write(ADDR_CTRL, 32'h0000_001C, 4'b0001, wrval);   // 16x, 8 data bits, even parity
        repeat (100) @(posedge clk);
        send_rx_frame(8'h81, 8, 1, 1'b1, 1'b1, gen_bit_clks(TX_BAUD));   // wrong parity
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(12, "parity-error frame dropped", rdval[0], 1'b0);
        send_rx_frame(8'h42, 8, 1, 1'b0, 1'b0, gen_bit_clks(TX_BAUD));   // low stop bit
        axi_read(ADDR_STATUS, rdval, rrval);
        check_eq(12, "framing-error frame dropped", rdval[0], 1'b0);
        send_rx_frame(8'h24, 8, 1, 1'b0, 1'b1, gen_bit_clks(TX_BAUD));
        axi_read(ADDR_RXDATA, rdval, rrval);
        check_eq(12, "clean frame after errors", rdval[7:0], 8'h24);

        // --- Summary ------------------------------------------------------------
        if (fail_count == 0)
            $display("[TEST][PASS] All %0d checks passed.", pass_count);
        else
            $display("[TEST][FAIL] %0d failure(s) (%0d passed).", fail_count, pass_count);

        $finish;
    end

endmodule : axim_uart_tb
`default_nettype wire
