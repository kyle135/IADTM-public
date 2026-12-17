// Author: Kyle D. Gilsdorf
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
//  - A third with PLL_ENA and FRAME_CLKS 487 (the TurboDuo's 44.1 kHz): R0 0x0E, the PLL's
//    6 bytes in one write (M 487, N 100, R 4, X 1, fractional, on), no write for
//    WAIT_CLKS while the PLL locks, R0 0x0F, then the other 20; LRCLK every 487 clocks,
//    64 BCLKs a frame with half periods of 3 or 4 clocks, LRCLK changing as BCLK falls,
//    and the frame averages of constants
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

    // The PLL instance, with its own codec model
    logic signed [15:0] p_left = 16'sd0, p_right = 16'sd0;
    wire p_bclk, p_lrclk, p_sdata, p_scl_oen, p_sda_oen, p_ready, p_error, p_ack_low;
    wire p_sda = p_sda_oen & ~p_ack_low;
    adau1761_out #(.WAIT_CLKS(200), .SCL_DIV(8), .FRAME_CLKS(487), .PLL_ENA(1'b1),
                   .PLL_X(1), .PLL_R(4), .PLL_N(100), .PLL_M(487)) dut_pll (
        .i_clk(clk), .i_rst_n(rst_n), .i_left(p_left), .i_right(p_right),
        .o_bclk(p_bclk), .o_lrclk(p_lrclk), .o_sdata(p_sdata),
        .o_scl_oen(p_scl_oen), .i_scl(p_scl_oen), .o_sda_oen(p_sda_oen), .i_sda(p_sda),
        .o_ready(p_ready), .o_error(p_error));
    adau1761_tb_i2c p_i2c (.clk(clk), .scl(p_scl_oen), .sda(p_sda), .ack_low(p_ack_low));
    adau1761_tb_i2s p_i2s (.clk(clk), .bclk(p_bclk), .lrclk(p_lrclk), .sdata(p_sdata));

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

        // The PLL instance
        wait (p_ready || p_error);
        check("PLL: ready", p_ready && !p_error);
        check("PLL: 23 writes", p_i2c.writes.size() == 23, $sformatf("%0d", p_i2c.writes.size()));
        if (p_i2c.writes.size() == 23) begin
            check("PLL: R0 core off, PLL, 1024 fs", p_i2c.writes[0] == 72'h76_40_00_0E,
                  $sformatf("%h", p_i2c.writes[0]));
            check("PLL: 0x4002 = 01E7 0064 23 01 in one write",
                  p_i2c.writes[1] == 72'h76_40_02_01_E7_00_64_23_01 && p_i2c.lens[1] == 9,
                  $sformatf("%h (%0d bytes)", p_i2c.writes[1], p_i2c.lens[1]));
            check("PLL: lock wait before R0", p_i2c.starts[2] - p_i2c.ends[1] >= 200,
                  $sformatf("%0d clocks", p_i2c.starts[2] - p_i2c.ends[1]));
            check("PLL: R0 core on", p_i2c.writes[2] == 72'h76_40_00_0F,
                  $sformatf("%h", p_i2c.writes[2]));
            for (int i = 1; i < 21; i++)
                check($sformatf("PLL: setup write %0d", i + 2),
                      p_i2c.writes[i + 2] == {40'd0, 8'h76, 8'h40, expected[i]},
                      $sformatf("%h, expected 7640%04h", p_i2c.writes[i + 2], expected[i]));
        end
        repeat (3) @(posedge p_lrclk);
        check("PLL: LRCLK every 487 clocks", p_i2s.t_lr - p_i2s.t_lr_prev2 == 487,
              $sformatf("%0d", p_i2s.t_lr - p_i2s.t_lr_prev2));
        check("PLL: 64 BCLKs a frame", p_i2s.bclks_frame == 64, $sformatf("%0d", p_i2s.bclks_frame));
        check("PLL: BCLK halves of 3 or 4 clocks", p_i2s.half_min >= 3 && p_i2s.half_max <= 4,
              $sformatf("%0d-%0d", p_i2s.half_min, p_i2s.half_max));
        check("PLL: LRCLK changes as BCLK falls", p_i2s.bad_lr == 0, $sformatf("%0d times not", p_i2s.bad_lr));
        p_left = 16'sh1234; p_right = -16'sh0567;
        repeat (3) @(posedge p_lrclk);
        check("PLL: constants left", p_i2s.last_l() == 16'sh1234, $sformatf("%0d", p_i2s.last_l()));
        check("PLL: constants right", p_i2s.last_r() == -16'sh0567, $sformatf("%0d", p_i2s.last_r()));
        p_left = 16'sh7FFF; p_right = -16'sh8000;
        repeat (3) @(posedge p_lrclk);
        check("PLL: extremes left", p_i2s.last_l() == 16'sh7FFF, $sformatf("%0d", p_i2s.last_l()));
        check("PLL: extremes right", p_i2s.last_r() == -16'sh8000, $sformatf("%0d", p_i2s.last_r()));

        // The absent codec
        wait (n_ready || n_error);
        check("absent codec: o_error", n_error && !n_ready);

        $display("adau1761_out_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "adau1761_out_tb failed");
        $finish;
    end

    initial begin #200ms; $fatal(1, "adau1761_out_tb: timeout"); end
endmodule

// A codec's I2C side: acknowledges address 0x3B, records each write (up to 9 bytes, first
// byte in the top of 72 bits... right-aligned), its length and the clocks it began and ended
module adau1761_tb_i2c (input wire clk, input wire scl, input wire sda, output logic ack_low);
    logic [71:0] writes [$];
    int          lens [$];
    longint      starts [$], ends [$];
    logic [7:0]  bytes [$];
    bit in_txn = 0, ack_phase = 0, addr_ok = 0;
    int bitcnt = 0;
    logic [7:0] shreg;
    longint n = 0, t_start = 0;
    initial ack_low = 1'b0;
    always @(posedge clk) n++;
    always @(negedge sda) if (scl) begin in_txn = 1; bitcnt = 0; ack_phase = 0; bytes.delete(); t_start = n; end
    always @(posedge sda) if (scl && in_txn) begin
        logic [71:0] w;
        in_txn = 0;
        if (bytes.size() != 0) begin
            w = '0;
            foreach (bytes[i]) w = {w[63:0], bytes[i]};
            writes.push_back(w); lens.push_back(bytes.size()); starts.push_back(t_start); ends.push_back(n);
        end
    end
    always @(posedge scl) if (in_txn && !ack_phase && bitcnt < 8) begin
        shreg = {shreg[6:0], sda}; bitcnt++;
    end
    always @(negedge scl) if (in_txn) begin
        if (ack_phase) begin
            ack_low = 0; ack_phase = 0; bitcnt = 0;
        end else if (bitcnt == 8) begin
            if (bytes.size() == 0) addr_ok = (shreg == 8'h76);
            bytes.push_back(shreg);
            ack_low = addr_ok;
            ack_phase = 1;
        end
    end
endmodule

// A codec's I2S side: words (MSB one BCLK after the LRCLK edge, left while low), and the
// clocks' timing measured in i2s clocks
module adau1761_tb_i2s (input wire clk, input wire bclk, input wire lrclk, input wire sdata);
    logic signed [15:0] rx_l [$], rx_r [$];
    logic [31:0] sh = 0;
    logic lr_q = 0;
    int nbits = 0;
    always @(posedge bclk) begin
        if (lrclk != lr_q) begin
            if (nbits == 32) begin
                if (lr_q == 0) rx_l.push_back(sh[30:15]);
                else           rx_r.push_back(sh[30:15]);
            end
            nbits = 0; lr_q = lrclk;
        end
        sh = {sh[30:0], sdata}; nbits++;
    end
    function automatic logic signed [15:0] last_l(); return rx_l.size() ? rx_l[$] : 16'sh5555; endfunction
    function automatic logic signed [15:0] last_r(); return rx_r.size() ? rx_r[$] : 16'sh5555; endfunction

    longint n = 0, t_edge = -1, t_lr = -1, t_lr_prev = -1, t_lr_prev2 = -1;
    int bad_lr = 0, half_min = 1000, half_max = 0, bclks = 0, bclks_frame = 0, frames = 0;
    logic bclk_q = 0, lrclk_q = 0;
    always @(posedge clk) begin
        n++;
        if (bclk != bclk_q) begin
            if (t_edge >= 0 && frames >= 1) begin
                if (n - t_edge < half_min) half_min = int'(n - t_edge);
                if (n - t_edge > half_max) half_max = int'(n - t_edge);
            end
            t_edge = n;
            if (bclk) bclks++;
        end
        if (lrclk != lrclk_q) begin
            t_lr_prev2 = t_lr_prev; t_lr_prev = t_lr; t_lr = n;
            if (!(bclk_q && !bclk)) bad_lr++;
            if (!lrclk) begin frames++; bclks_frame = bclks; bclks = 0; end
        end
        bclk_q = bclk; lrclk_q = lrclk;
    end
endmodule
`default_nettype wire
