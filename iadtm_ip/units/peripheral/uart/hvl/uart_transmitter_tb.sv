//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        uart_transmitter_tb.sv
// Module:      uart_transmitter_tb
// Description: Directed, self-checking testbench for the uart_transmitter core
//              (hvl/uart_receiver_tb.sv covers the receiver).
//
//              tx_clk is the module's oversample tick; one bit period is
//              w_oversample_div ticks (16 in mode 0). The TB drives tx_clk,
//              starts a frame, samples TxD at mid-bit for 10 bit periods
//              (start + 8 data LSB-first + stop) and checks the framing and
//              payload (T1-T3), then times the start bit at four phases of
//              `transmit` against tx_clk in 16x and 13x mode (T4).
//              Runs under Verilator (`make verilator_all`).
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module uart_transmitter_tb;

    localparam int D          = 8;
    localparam int OVERSAMPLE = 16;   // ticks per bit in mode 0

    logic         clk = 1'b0;
    logic         rst_n;
    logic         oversampling_mode;
    logic [31:0]  baud_rate;
    logic         stop_count;
    logic [1:0]   data_count;
    logic         transmit;
    logic [D-1:0] parallel_in;
    logic         parallel_in_valid;
    wire          TxD;
    wire          o_busy;

    int pass_count = 0;
    int fail_count = 0;

    always #5 clk = ~clk;

    // tx_clk oversample tick: rising edge every 4 core clocks.
    logic [1:0] td = 2'd0;
    always @(posedge clk) td <= td + 2'd1;
    wire tx_clk = td[1];

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    uart_transmitter #(.D(D)) dut (
        .clk(clk), .rst_n(rst_n),
        .oversampling_mode(oversampling_mode), .baud_rate(baud_rate),
        .stop_count(stop_count), .data_count(data_count),
        .parity_en(1'b0), .parity_odd(1'b0),
        .transmit(transmit), .parallel_in(parallel_in),
        .parallel_in_valid(parallel_in_valid), .tx_clk(tx_clk),
        .TxD(TxD), .o_busy(o_busy)
    );

    task automatic check(input string name, input logic cond);
        if (cond) begin pass_count++; $display("[PASS] %s", name); end
        else      begin fail_count++; $display("[FAIL] %s", name); end
    endtask

    // Send one byte and reconstruct the serialized frame. Align to the actual
    // start bit (TxD falling from idle-mark to space), then sample TxD at the
    // middle of each of the 10 bit periods (start + 8 data + stop) - i.e. how a
    // real UART receiver oversamples. Robust to the transmit->frame start delay.
    task automatic send_and_capture(input [D-1:0] byte_in, output logic [9:0] frame);
        int i;
        @(negedge clk);
        parallel_in       = byte_in;
        parallel_in_valid = 1'b1;
        transmit          = 1'b1;
        @(negedge clk);
        transmit          = 1'b0;
        parallel_in_valid = 1'b0;                    // one-shot: P2S re-latches while valid&ready
        wait (TxD == 1'b0);                          // start bit begins
        repeat (OVERSAMPLE/2) @(posedge tx_clk);     // to middle of start bit
        frame[0] = TxD;
        for (i = 1; i < 10; i++) begin
            repeat (OVERSAMPLE) @(posedge tx_clk);   // step one full bit period
            frame[i] = TxD;
        end
        @(negedge clk);
        parallel_in_valid = 1'b0;
        wait (o_busy == 1'b0);                       // let the frame finish
        repeat (4) @(negedge clk);
    endtask

    // Send 0xA5 (bit 0 is 1, so TxD rises where the start bit ends) with `transmit`
    // landing `phase` core clocks after a tx_clk rising edge; return how long TxD stays low.
    task automatic start_bit_time(input int phase, output real t_low);
        real t0;
        @(posedge tx_clk);
        repeat (phase) @(negedge clk);
        @(negedge clk);
        parallel_in       = 8'hA5;
        parallel_in_valid = 1'b1;
        transmit          = 1'b1;
        @(negedge clk);
        transmit          = 1'b0;
        parallel_in_valid = 1'b0;
        wait (TxD == 1'b0);
        t0 = $realtime;
        wait (TxD == 1'b1);
        t_low = $realtime - t0;
        wait (o_busy == 1'b0);
        repeat (4) @(negedge clk);
    endtask

    logic [9:0]   frame;
    logic [D-1:0] recon;
    int           i;
    real          t_low;

    initial begin
        rst_n = 1'b0; transmit = 1'b0; parallel_in = '0; parallel_in_valid = 1'b0;
        oversampling_mode = 1'b0;          // 16x
        baud_rate = 32'd1; stop_count = 1'b0; data_count = 2'd3;  // 8 data, 1 stop
        repeat (6) @(negedge clk);

        // T1 - idle line + not busy
        check("T1 idle: TxD marks high", TxD === 1'b1);
        check("T1 idle: o_busy low",     o_busy === 1'b0);
        rst_n = 1'b1;
        repeat (4) @(negedge clk);

        // T2 - transmit 0x5A
        send_and_capture(8'h5A, frame);
        recon = '0;
        for (i = 0; i < 8; i++) recon[i] = frame[1+i];   // LSB-first
        check("T2 start bit == 0",  frame[0] === 1'b0);
        check("T2 stop  bit == 1",  frame[9] === 1'b1);
        check("T2 payload == 0x5A", recon === 8'h5A);
        check("T2 o_busy low after frame", o_busy === 1'b0);

        // T3 - transmit 0xC3 (different pattern)
        send_and_capture(8'hC3, frame);
        recon = '0;
        for (i = 0; i < 8; i++) recon[i] = frame[1+i];
        check("T3 start bit == 0",  frame[0] === 1'b0);
        check("T3 stop  bit == 1",  frame[9] === 1'b1);
        check("T3 payload == 0xC3", recon === 8'hC3);

        // T4 - the start bit lasts one full bit period, whatever the phase of `transmit`
        for (int ph = 0; ph < 4; ph++) begin
            start_bit_time(ph, t_low);
            check($sformatf("T4 16x start bit is 16 ticks (640 ns), phase %0d: %0.0f ns", ph, t_low),
                  t_low > 639.5 && t_low < 640.5);
        end
        oversampling_mode = 1'b1;
        for (int ph = 0; ph < 4; ph++) begin
            start_bit_time(ph, t_low);
            check($sformatf("T4 13x start bit is 13 ticks (520 ns), phase %0d: %0.0f ns", ph, t_low),
                  t_low > 519.5 && t_low < 520.5);
        end
        oversampling_mode = 1'b0;

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[uart_transmitter_tb] SIMULATION PASS");
        else                 $display("[uart_transmitter_tb] SIMULATION FAIL");
        if (fail_count != 0) $fatal(1, "uart_transmitter_tb: %0d checks failed", fail_count);
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "uart_transmitter_tb: timeout (no completion)");
    end

endmodule : uart_transmitter_tb
`default_nettype wire
