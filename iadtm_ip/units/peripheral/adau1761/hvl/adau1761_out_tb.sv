`timescale 1ns/1ps
`default_nettype none

// adau1761_out against a behavioural codec:
//  - I2C: an open-drain bus with a slave that acknowledges its address (0x3B) and records
//    every write; the 21 setup writes must be 0x40, register, value as listed below
//    (from the Linux adau1761 driver's register map), and o_ready must rise
//  - I2S: BCLK = clk / 8, LRCLK = clk / 512 and changing only as BCLK falls; the words
//    received (MSB one BCLK after the LRCLK edge, left while LRCLK is low) must be the
//    rounded average of the samples over the previous frame: constants, a +/- square
//    wave at the clock rate (average 0), and the extremes
//  - A second instance addressed to an absent codec must give up (o_error) after three
//    attempts, with o_ready low
module adau1761_out_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    int pass_count = 0, fail_count = 0;
    task automatic check(input string what, input bit ok, input string detail = "");
        if (ok) pass_count++;
        else begin fail_count++; $display("FAIL: %s %s", what, detail); end
    endtask

    logic signed [15:0] left = 16'sd0, right = 16'sd0;
    wire bclk, lrclk, sdata, scl_oen, sda_oen, ready, error;
    logic slave_ack_low = 1'b0;
    wire scl = scl_oen;
    wire sda = sda_oen & ~slave_ack_low;

    adau1761_out #(.WAIT_CLKS(200), .SCL_DIV(8)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_left(left), .i_right(right),
        .o_bclk(bclk), .o_lrclk(lrclk), .o_sdata(sdata),
        .o_scl_oen(scl_oen), .i_scl(scl), .o_sda_oen(sda_oen), .i_sda(sda),
        .o_ready(ready), .o_error(error));

    // An instance whose codec never answers (nothing pulls its SDA low)
    wire n_scl_oen, n_sda_oen, n_ready, n_error;
    adau1761_out #(.WAIT_CLKS(200), .SCL_DIV(8)) dut_absent (
        .i_clk(clk), .i_rst_n(rst_n), .i_left(16'sd0), .i_right(16'sd0),
        .o_bclk(), .o_lrclk(), .o_sdata(),
        .o_scl_oen(n_scl_oen), .i_scl(n_scl_oen), .o_sda_oen(n_sda_oen), .i_sda(n_sda_oen),
        .o_ready(n_ready), .o_error(n_error));

    //-----------------------------------------------------------------------------------
    // I2C slave
    //-----------------------------------------------------------------------------------
    logic [7:0] bytes [$];
    logic [31:0] writes [$];                    // {0x76, 0x40, register, value}
    bit in_txn = 0, ack_phase = 0, addr_ok = 0;
    int bitcnt = 0;
    logic [7:0] shreg;

    always @(negedge sda) if (scl) begin in_txn = 1; bitcnt = 0; ack_phase = 0; bytes.delete(); end
    always @(posedge sda) if (scl && in_txn) begin
        in_txn = 0;
        if (bytes.size() == 4) writes.push_back({bytes[0], bytes[1], bytes[2], bytes[3]});
        else if (bytes.size() != 0) $display("FAIL: I2C write of %0d bytes", bytes.size());
    end
    always @(posedge scl) if (in_txn && !ack_phase && bitcnt < 8) begin
        shreg = {shreg[6:0], sda}; bitcnt++;
    end
    always @(negedge scl) if (in_txn) begin
        if (ack_phase) begin
            slave_ack_low = 0; ack_phase = 0; bitcnt = 0;
        end else if (bitcnt == 8) begin
            if (bytes.size() == 0) addr_ok = (shreg == 8'h76);
            bytes.push_back(shreg);
            slave_ack_low = addr_ok;
            ack_phase = 1;
        end
    end

    //-----------------------------------------------------------------------------------
    // I2S receiver
    //-----------------------------------------------------------------------------------
    logic signed [15:0] rx_l [$], rx_r [$];
    logic [31:0] sh = 0;
    logic lr_q = 0;
    int nbits = 0;
    always @(posedge bclk) begin
        if (lrclk != lr_q) begin             // The bit before the change ends the word
            if (nbits == 32) begin
                if (lr_q == 0) rx_l.push_back(sh[30:15]);  // Bits 1-16 after the edge
                else           rx_r.push_back(sh[30:15]);
            end
            nbits = 0; lr_q = lrclk;
        end
        sh = {sh[30:0], sdata}; nbits++;
    end

    // LRCLK and BCLK
    longint n = 0, t_bf = -1, t_bf_prev = -1, t_lr = -1, t_lr_prev = -1;
    int bad_lr = 0;
    logic bclk_q = 0, lrclk_q = 0;
    always @(posedge clk) begin
        n++;
        if (bclk_q && !bclk) begin t_bf_prev = t_bf; t_bf = n; end
        if (lrclk != lrclk_q) begin
            t_lr_prev = t_lr; t_lr = n;
            if (!(bclk_q && !bclk)) bad_lr++;
        end
        bclk_q = bclk; lrclk_q = lrclk;
    end

    //-----------------------------------------------------------------------------------
    // Expected setup writes: {register low byte, value}
    //-----------------------------------------------------------------------------------
    logic [15:0] expected [21] = '{
        16'h00_03, 16'h15_00, 16'h16_00, 16'h17_00, 16'hF8_00, 16'hEB_01,
        16'h1C_21, 16'h1E_41, 16'h20_03, 16'h21_09, 16'h23_E7, 16'h24_E7,
        16'h25_E6, 16'h26_E6, 16'h29_03, 16'h2A_03, 16'hF2_01, 16'hF9_7F,
        16'hFA_03, 16'h36_00, 16'h36_03 };

    // Run k whole frames with the inputs as they are; returns the last word of each side
    task automatic frames(input int k);
        repeat (k) @(posedge lrclk);
    endtask

    task automatic check_words(input string what, input logic signed [15:0] l, input logic signed [15:0] r);
        frames(3);
        check({what, ": left"},  rx_l[$] == l, $sformatf("%0d, expected %0d", rx_l[$], l));
        check({what, ": right"}, rx_r[$] == r, $sformatf("%0d, expected %0d", rx_r[$], r));
    endtask

    initial begin
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        // Setup
        wait (ready || error);
        repeat (10) @(posedge clk);
        check("setup: ready", ready && !error);
        check("setup: 21 writes", writes.size() == 21, $sformatf("%0d", writes.size()));
        for (int i = 0; i < writes.size() && i < 21; i++)
            check($sformatf("setup write %0d", i), writes[i] == {8'h76, 8'h40, expected[i]},
                  $sformatf("%08h, expected 7640%04h", writes[i], expected[i]));

        // I2S clocks
        frames(2);
        check("BCLK: 8 clocks", t_bf - t_bf_prev == 8, $sformatf("%0d", t_bf - t_bf_prev));
        check("LRCLK: 256 clocks a half", t_lr - t_lr_prev == 256, $sformatf("%0d", t_lr - t_lr_prev));
        check("LRCLK changes as BCLK falls", bad_lr == 0, $sformatf("%0d times not", bad_lr));

        // Words
        left = 16'sh1234; right = -16'sh0567;
        check_words("constants", 16'sh1234, -16'sh0567);
        left = 16'sh7FFF; right = -16'sh8000;
        check_words("extremes", 16'sh7FFF, -16'sh8000);
        fork
            begin : square
                forever begin
                    @(posedge clk); left = 16'sd20000; right = -16'sd3000;
                    @(posedge clk); left = -16'sd20000; right = 16'sd3000;
                end
            end
            begin check_words("square wave at the clock rate", 16'sd0, 16'sd0); end
        join_any
        disable square;
        left = 16'sd0; right = 16'sd1;
        check_words("small values", 16'sd0, 16'sd1);

        // The absent codec
        wait (n_ready || n_error);
        check("absent codec: o_error", n_error && !n_ready);

        $display("adau1761_out_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "adau1761_out_tb failed");
        $finish;
    end

    initial begin #200ms; $fatal(1, "adau1761_out_tb: timeout"); end
endmodule
`default_nettype wire
