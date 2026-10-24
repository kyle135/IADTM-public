//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        uart_receiver_tb.sv
// Module:      uart_receiver_tb
// Description: Directed, self-checking testbench for uart_receiver.
//
//              The receiver runs from a real uart_timing_generator, as in
//              apb_uart and axim_uart. The bench bit-bangs frames onto RxD on
//              the falling clock edge, starting each one at a random phase
//              against the oversample ticks, and uses the generator's actual
//              bit period (integer tick period, 2 x half-period, times the
//              oversample factor). A monitor checks every parallel_out_valid
//              pulse, in order, against the expected frames, and each test
//              checks the frame count, so missing and extra frames both fail.
//
//              T01  RxD held low through reset: no frame until the line idles.
//              T02  16x format matrix: 5-8 data bits x none/even/odd parity x
//                   1/2 stop bits x five data patterns.
//              T03  13x oversampling subset.
//              T04  Framing error (low stop bit) is flagged; the next frame
//                   is clean.
//              T05  Parity error is flagged and the data is still delivered.
//              T06  A low glitch shorter than half a bit produces no frame.
//              T07  A break (line low for several frames) gives exactly one
//                   framing-error frame, then the receiver recovers.
//              T08  Back-to-back frames with no idle time between them.
//              T09  Transmitter bit rate +2.5 % and -3.1 % off the receiver's.
//              T10  Loopback from uart_transmitter on the same generator.
//
//              Runs under Verilator (`make verilator_all`).
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module uart_receiver_tb;

    localparam int CLK_FREQ = 1_600_000;      // Nominal frequency given to the generator
    localparam int BAUD     = 10_000;         // 16x: 10-clock tick, 160 clocks per bit
    localparam int MAX_EXP  = 512;            // Expected-frame list depth

    //-----------------------------------------------------------------------------------
    // DUT and stimulus nets
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n;
    logic        oversampling_mode;
    logic [15:0] baud_rate;
    logic        stop_count;
    logic [ 1:0] data_count;
    logic        parity_en;
    logic        parity_odd;
    logic        rxd_drv;                     // Bit-banged RxD
    logic        loopback;                    // 1: RxD comes from the transmitter
    logic        transmit;
    logic [ 7:0] tx_data;
    wire         rx_line;
    wire         tx_clk;
    wire         rx_clk;
    wire         clk_en;
    wire         TxD;
    wire         tx_busy;
    wire [ 7:0]  parallel_out;
    wire         parallel_out_valid;
    wire         frame_error;
    wire         parity_error;

    int          pass_count = 0;
    int          fail_count = 0;

    // Expected frames, consumed in order by the monitor.
    logic [ 7:0] exp_data [0:MAX_EXP-1];
    logic        exp_fe   [0:MAX_EXP-1];
    logic        exp_pe   [0:MAX_EXP-1];
    int          exp_n = 0;
    int          got_n = 0;

    always #5 clk = ~clk;

    assign rx_line = loopback ? TxD : rxd_drv;

    uart_timing_generator #(
        .CLK_FREQ          ( CLK_FREQ           ))
    u_timing (
        .clk               ( clk                ),
        .rst_n             ( rst_n              ),
        .baud_rate         ( baud_rate          ),
        .oversampling_mode ( oversampling_mode  ),
        .tx_clk            ( tx_clk             ),
        .rx_clk            ( rx_clk             ),
        .clk_en            ( clk_en             ));

    uart_receiver #(
        .CLK_FREQ          ( CLK_FREQ           ),
        .D                 ( 8                  ))
    dut (
        .clk               ( clk                ),
        .rst_n             ( rst_n              ),
        .oversampling_mode ( oversampling_mode  ),
        .baud_rate         ( baud_rate          ),
        .stop_count        ( stop_count         ),
        .data_count        ( data_count         ),
        .parity_en         ( parity_en          ),
        .parity_odd        ( parity_odd         ),
        .rx_clk            ( rx_clk             ),
        .RxD               ( rx_line            ),
        .parallel_out      ( parallel_out       ),
        .parallel_out_valid( parallel_out_valid ),
        .o_frame_error     ( frame_error        ),
        .o_parity_error    ( parity_error       ));

    uart_transmitter #(
        .CLK_FREQ          ( CLK_FREQ           ),
        .D                 ( 8                  ))
    u_tx (
        .clk               ( clk                ),
        .rst_n             ( rst_n              ),
        .oversampling_mode ( oversampling_mode  ),
        .baud_rate         ( baud_rate          ),
        .stop_count        ( stop_count         ),
        .data_count        ( data_count         ),
        .parity_en         ( parity_en          ),
        .parity_odd        ( parity_odd         ),
        .transmit          ( transmit           ),
        .parallel_in       ( tx_data            ),
        .parallel_in_valid ( transmit           ),
        .tx_clk            ( tx_clk             ),
        .TxD               ( TxD                ),
        .o_busy            ( tx_busy            ));

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    task automatic check(input string name, input bit cond);
        if (cond) pass_count++;
        else begin fail_count++; $display("[FAIL] %s", name); end
    endtask

    // Monitor: every delivered frame must match the next expected one.
    always @(posedge clk) begin
        if (rst_n && parallel_out_valid) begin
            if (got_n >= exp_n) begin
                fail_count++;
                $display("[FAIL] unexpected frame data=%02h fe=%0b pe=%0b at %0t",
                         parallel_out, frame_error, parity_error, $time);
            end
            else if ((parallel_out !== exp_data[got_n]) || (frame_error !== exp_fe[got_n]) ||
                     (parity_error !== exp_pe[got_n])) begin
                fail_count++;
                $display("[FAIL] frame %0d: got data=%02h fe=%0b pe=%0b, expected data=%02h fe=%0b pe=%0b",
                         got_n, parallel_out, frame_error, parity_error,
                         exp_data[got_n], exp_fe[got_n], exp_pe[got_n]);
            end
            else begin
                pass_count++;
            end
            got_n++;
        end
    end

    function automatic logic [7:0] data_mask(input int nbits);
        data_mask = 8'hFF >> (8 - nbits);
    endfunction

    // The receiver's real bit period in clocks, derived as the generator does it.
    function automatic int bit_clocks(input logic osr13);
        int osr, bp;
        osr        = osr13 ? 13 : 16;
        bp         = CLK_FREQ / (osr * BAUD);
        bit_clocks = osr * 2 * (bp >> 1);
    endfunction

    task automatic expect_frame(input logic [7:0] data, input logic fe, input logic pe);
        exp_data[exp_n] = data;
        exp_fe[exp_n]   = fe;
        exp_pe[exp_n]   = pe;
        exp_n++;
    endtask

    task automatic hold_line(input logic level, input int clocks);
        rxd_drv = level;
        repeat (clocks) @(negedge clk);
    endtask

    // pmode: 0 = none, 1 = even, 2 = odd. Drives one frame and returns the line high.
    task automatic drive_frame(input logic [7:0] data, input int nbits, input int pmode,
                               input int stops, input int bclks,
                               input bit bad_stop, input bit bad_parity);
        logic par;
        par = ((pmode == 2) ? 1'b1 : 1'b0) ^ (^(data & data_mask(nbits)));
        if (bad_parity)
            par = ~par;
        hold_line(1'b0, bclks);                                   // start bit
        for (int b = 0; b < nbits; b++)
            hold_line(data[b], bclks);                            // data, LSB first
        if (pmode != 0)
            hold_line(par, bclks);                                // parity
        hold_line(bad_stop ? 1'b0 : 1'b1, bclks);                 // first stop bit
        if (stops == 2)
            hold_line(1'b1, bclks);                               // second stop bit
        rxd_drv = 1'b1;
    endtask

    task automatic set_format(input int nbits, input int pmode, input int stops, input logic osr13);
        @(negedge clk);
        data_count        = 2'(nbits - 5);
        parity_en         = (pmode != 0);
        parity_odd        = (pmode == 2);
        stop_count        = (stops == 2);
        if (oversampling_mode !== osr13) begin
            oversampling_mode = osr13;
            repeat (100) @(negedge clk);      // generator recomputes its tick period
        end
    endtask

    // Idle for a random fraction of a bit, so frames start at varying tick phases.
    task automatic random_gap(input int bclks);
        hold_line(1'b1, bclks + int'($urandom_range(bclks - 1, 0)));
    endtask

    // Send a clean frame and expect it back.
    task automatic send_good(input logic [7:0] data, input int nbits, input int pmode,
                             input int stops, input int bclks);
        expect_frame(data & data_mask(nbits), 1'b0, 1'b0);
        random_gap(bclks);
        drive_frame(data, nbits, pmode, stops, bclks, 1'b0, 1'b0);
    endtask

    // Let the last frame finish, then check that every expected frame arrived.
    task automatic settle(input string name, input int bclks);
        hold_line(1'b1, 2 * bclks);
        check({name, ": frame count"}, got_n == exp_n);
        if (got_n != exp_n)
            $display("       %s: received %0d frames, expected %0d", name, got_n, exp_n);
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin
        logic [7:0] patterns [0:4];
        int         bc16, bc13, fails_before;

        $dumpfile("uart_receiver_tb.vcd");
        $dumpvars(0, uart_receiver_tb);

        patterns[0] = 8'h00; patterns[1] = 8'hFF; patterns[2] = 8'h5A;
        patterns[3] = 8'hA5; patterns[4] = 8'h3C;
        bc16 = bit_clocks(1'b0);
        bc13 = bit_clocks(1'b1);

        rst_n             = 1'b0;
        oversampling_mode = 1'b0;
        baud_rate         = 16'(BAUD);
        stop_count        = 1'b0;
        data_count        = 2'b11;
        parity_en         = 1'b0;
        parity_odd        = 1'b0;
        loopback          = 1'b0;
        transmit          = 1'b0;
        tx_data           = 8'h00;

        // --- T01: line low through reset --------------------------------------------
        fails_before = fail_count;
        rxd_drv = 1'b0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (100) @(negedge clk);              // generator divides for BAUD
        hold_line(1'b0, 25 * bc16);
        settle("T01 line low through reset", bc16);
        send_good(8'hC3, 8, 0, 1, bc16);
        settle("T01 first frame after idle", bc16);
        $display("[%s] T01 no frame while the line is low from reset",
                 (fail_count == fails_before) ? "PASS" : "FAIL");

        // --- T02: 16x format matrix -------------------------------------------------
        fails_before = fail_count;
        for (int nb = 5; nb <= 8; nb++)
            for (int pm = 0; pm < 3; pm++)
                for (int sb = 1; sb <= 2; sb++) begin
                    set_format(nb, pm, sb, 1'b0);
                    for (int p = 0; p < 5; p++)
                        send_good(patterns[p], nb, pm, sb, bc16);
                    send_good(8'($urandom_range(255, 0)), nb, pm, sb, bc16);
                end
        settle("T02 16x format matrix", bc16);
        $display("[%s] T02 16x format matrix (%0d frames)",
                 (fail_count == fails_before) ? "PASS" : "FAIL", 4 * 3 * 2 * 6);

        // --- T03: 13x oversampling --------------------------------------------------
        fails_before = fail_count;
        for (int nb = 7; nb <= 8; nb++)
            for (int pm = 0; pm < 3; pm += 2)
                for (int sb = 1; sb <= 2; sb++) begin
                    set_format(nb, pm, sb, 1'b1);
                    for (int p = 1; p < 5; p++)
                        send_good(patterns[p], nb, pm, sb, bc13);
                end
        settle("T03 13x oversampling", bc13);
        $display("[%s] T03 13x oversampling (%0d frames, %0d clocks per bit)",
                 (fail_count == fails_before) ? "PASS" : "FAIL", 2 * 2 * 2 * 4, bc13);

        // --- T04: framing error -----------------------------------------------------
        fails_before = fail_count;
        set_format(8, 0, 1, 1'b0);
        expect_frame(8'h96, 1'b1, 1'b0);
        random_gap(bc16);
        drive_frame(8'h96, 8, 0, 1, bc16, 1'b1, 1'b0);
        send_good(8'h69, 8, 0, 1, bc16);
        settle("T04 framing error", bc16);
        $display("[%s] T04 framing error flagged, next frame clean",
                 (fail_count == fails_before) ? "PASS" : "FAIL");

        // --- T05: parity error ------------------------------------------------------
        fails_before = fail_count;
        set_format(8, 1, 1, 1'b0);
        expect_frame(8'h81, 1'b0, 1'b1);
        random_gap(bc16);
        drive_frame(8'h81, 8, 1, 1, bc16, 1'b0, 1'b1);
        set_format(7, 2, 1, 1'b0);
        expect_frame(8'h55, 1'b0, 1'b1);
        random_gap(bc16);
        drive_frame(8'h55, 7, 2, 1, bc16, 1'b0, 1'b1);
        send_good(8'h2A, 7, 2, 1, bc16);
        settle("T05 parity error", bc16);
        $display("[%s] T05 parity error flagged, data delivered",
                 (fail_count == fails_before) ? "PASS" : "FAIL");

        // --- T06: glitch shorter than half a bit ------------------------------------
        fails_before = fail_count;
        set_format(8, 0, 1, 1'b0);
        random_gap(bc16);
        hold_line(1'b0, (3 * bc16) / 16);         // three ticks low
        hold_line(1'b1, 2 * bc16);
        random_gap(bc16);
        hold_line(1'b0, bc16 / 4);                // a quarter bit low
        settle("T06 glitch", bc16);
        send_good(8'hE7, 8, 0, 1, bc16);
        settle("T06 frame after glitch", bc16);
        $display("[%s] T06 glitch rejected", (fail_count == fails_before) ? "PASS" : "FAIL");

        // --- T07: break ---------------------------------------------------------------
        fails_before = fail_count;
        expect_frame(8'h00, 1'b1, 1'b0);
        random_gap(bc16);
        hold_line(1'b0, 30 * bc16);
        settle("T07 break", bc16);
        send_good(8'h7E, 8, 0, 1, bc16);
        settle("T07 recovery after break", bc16);
        $display("[%s] T07 break gives one framing-error frame",
                 (fail_count == fails_before) ? "PASS" : "FAIL");

        // --- T08: back-to-back frames -------------------------------------------------
        fails_before = fail_count;
        random_gap(bc16);
        for (int i = 0; i < 8; i++) begin
            logic [7:0] d;
            d = 8'(8'h11 * (i + 1));
            expect_frame(d, 1'b0, 1'b0);
            drive_frame(d, 8, 0, 1, bc16, 1'b0, 1'b0);
        end
        settle("T08 back-to-back", bc16);
        $display("[%s] T08 eight back-to-back frames", (fail_count == fails_before) ? "PASS" : "FAIL");

        // --- T09: bit-rate mismatch ---------------------------------------------------
        fails_before = fail_count;
        foreach (patterns[p]) begin
            send_good(patterns[p], 8, 0, 1, (bc16 * 1025) / 1000);
            send_good(patterns[p], 8, 0, 1, (bc16 * 969) / 1000);
        end
        set_format(8, 1, 1, 1'b0);
        send_good(8'hB2, 8, 1, 1, (bc16 * 1025) / 1000);
        send_good(8'hB2, 8, 1, 1, (bc16 * 969) / 1000);
        settle("T09 bit-rate mismatch", bc16);
        $display("[%s] T09 +2.5 %% / -3.1 %% bit-rate mismatch", (fail_count == fails_before) ? "PASS" : "FAIL");

        // --- T10: loopback from uart_transmitter ----------------------------------------
        fails_before = fail_count;
        loopback = 1'b1;
        for (int f = 0; f < 4; f++) begin
            int nb, pm, sb;
            logic osr;
            nb  = (f == 2) ? 5 : (f == 1) ? 7 : 8;
            pm  = (f == 1) ? 1 : (f == 2) ? 2 : 0;
            sb  = (f == 1) ? 2 : 1;
            osr = (f == 3);
            set_format(nb, pm, sb, osr);
            for (int p = 0; p < 5; p++) begin
                expect_frame(patterns[p] & data_mask(nb), 1'b0, 1'b0);
                @(negedge clk);
                tx_data  = patterns[p];
                transmit = 1'b1;
                @(negedge clk);
                transmit = 1'b0;
                wait (tx_busy);
                wait (!tx_busy);
                repeat (osr ? bc13 : bc16) @(negedge clk);
            end
        end
        hold_line(1'b1, 2 * bc16);
        check("T10 loopback: frame count", got_n == exp_n);
        loopback = 1'b0;
        $display("[%s] T10 loopback from uart_transmitter (20 frames)",
                 (fail_count == fails_before) ? "PASS" : "FAIL");

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[uart_receiver_tb] SIMULATION PASS");
        if (fail_count != 0) $fatal(1, "uart_receiver_tb: %0d checks failed", fail_count);
        $finish;
    end

endmodule : uart_receiver_tb
`default_nettype wire
