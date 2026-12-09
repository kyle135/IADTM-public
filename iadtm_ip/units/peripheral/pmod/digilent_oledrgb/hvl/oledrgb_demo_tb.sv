//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        oledrgb_demo_tb.sv
// Module:      oledrgb_demo_tb
// Description: Self-checking bench for oledrgb_demo driving a Pmod OLEDrgb (SSD1331).
//              The demo runs with CLK_HZ = 1 MHz so 1 ms = 1,000 clocks. An SSD1331
//              SPI model captures every byte (MSB first, sampled on SCK rising, D/C
//              read with the byte) and rebuilds each 96 x 64 RGB565 frame.
//               T1 power-up order and delays: PMODEN, 20 ms, RES# low >= 1 ms, 2 ms,
//                  init with VCCEN low, >= 5 ms, VCCEN, >= 25 ms, display on, >= 100 ms;
//               T2 the init command bytes, then display-on, then the frame window;
//               T3 SPI: SCK idle low, MOSI never changes on a rising SCK edge, D/C stable
//                  through a byte, no partial bytes, CS# high between frames;
//               T4 pattern 0: colour bars and the grey ramp, pixel for pixel;
//               T5 pattern 1: red ramp across, green ramp down, blue constant per frame;
//               T6 pattern 2: 8 x 8 checkerboard that moves one pixel per frame;
//               T7 pattern 3: one 12 x 12 box of one colour that moves, and SW2 freezes it;
//               T8 SW[6:3] sets the master current byte; SW7 slows SCK from 10 to 40 clocks;
//               T9 BTN0: display off, VCCEN drops, 400 ms later PMODEN drops, stays off
//                  while held, and a full power-up follows the release;
//               T10 LEDs show PMODEN, RES#, VCCEN and streaming.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module oledrgb_demo_tb;

    localparam int MS = 1000;                  // clocks per ms at CLK_HZ = 1 MHz
    localparam int NPIX = 96 * 64;

    logic       clk = 0;
    logic [7:0] sw  = 8'h00;
    logic       btn0 = 0;
    wire        cs_n, mosi, sck, dc, res_n, vccen, pmoden, dp;
    wire  [7:0] led;
    wire  [6:0] seg;
    wire  [3:0] an;

    always #10 clk = ~clk;

    oledrgb_demo #(.CLK_HZ(1_000_000)) dut (
        .mclk(clk), .sw(sw), .btn0(btn0),
        .oled_cs_n(cs_n), .oled_mosi(mosi), .oled_sck(sck), .oled_dc(dc), .oled_res_n(res_n),
        .oled_vccen(vccen), .oled_pmoden(pmoden), .led(led), .seg(seg), .dp(dp), .an(an));

    int errors = 0;
    int checks = 0;
    task automatic check(input string name, input bit cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    // ------------------------------------------------------------------ clock count, edges
    longint cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;

    longint t_pmoden_up [$], t_pmoden_dn [$], t_res_dn [$], t_res_up [$], t_vcc_up [$], t_vcc_dn [$];
    // The DUT's outputs start from declared values; that X-to-0/1 change at time 0 is an
    // edge in Questa and would put a bogus first entry in each list. The DUT moves these
    // pins only on a clock edge, so nothing real happens at time 0.
    always @(posedge pmoden) if ($time > 0) t_pmoden_up.push_back(cyc);
    always @(negedge pmoden) if ($time > 0) t_pmoden_dn.push_back(cyc);
    always @(negedge res_n)  if ($time > 0) t_res_dn.push_back(cyc);
    always @(posedge res_n)  if ($time > 0) t_res_up.push_back(cyc);
    always @(posedge vccen)  if ($time > 0) t_vcc_up.push_back(cyc);
    always @(negedge vccen)  if ($time > 0) t_vcc_dn.push_back(cyc);

    // ------------------------------------------------------------------ SSD1331 SPI model
    logic [7:0] sr;
    int         bitc = 0, partial = 0, dc_unstable = 0, spi_bad = 0, cs_gap_bad = 0;
    logic       dc0;
    logic [7:0] bytes [$];
    bit         dcs   [$];
    longint     tb    [$];                    // clock count when the byte's last bit was sampled
    int         sck_min = 1 << 30, sck_max = 0;
    longint     t_last_rise = 0;
    logic       vcc_at_byte [$];

    always @(posedge sck) if (!cs_n) begin
        if (bitc == 0) dc0 = dc;
        else begin
            if (dc != dc0) dc_unstable++;
            if (cyc - t_last_rise < sck_min) sck_min = int'(cyc - t_last_rise);
            if (cyc - t_last_rise > sck_max) sck_max = int'(cyc - t_last_rise);
        end
        t_last_rise = cyc;
        sr = {sr[6:0], mosi};
        bitc++;
        if (bitc == 8) begin
            bytes.push_back(sr); dcs.push_back(dc0); tb.push_back(cyc); vcc_at_byte.push_back(vccen);
            take_byte(sr, dc0);
            bitc = 0;
        end
    end
    always @(posedge cs_n) begin
        if (bitc != 0) partial++;
        bitc = 0;
    end

    // SCK idle low with CS# high; MOSI not changing at a rising SCK edge
    logic p_sck = 0, p_mosi = 0;
    always @(negedge clk) begin
        if (cs_n && sck) spi_bad++;
        if (sck && !p_sck && mosi !== p_mosi) spi_bad++;
        p_sck  = sck;
        p_mosi = mosi;
    end

    // ------------------------------------------------------------------ frame assembly
    // A frame is 12,288 data bytes after the window commands 15 00 5F 75 00 3F 87 <lvl>.
    logic [15:0] fb_cur [NPIX];
    logic [15:0] fb     [NPIX];
    int          nframes = 0, ndata = 0, frame_bad = 0;
    logic [7:0]  hist [8];
    logic [7:0]  lvl_cur = 0, lvl = 0;
    logic [7:0]  hi;

    function automatic void take_byte(input logic [7:0] b, input bit d);
        if (!d) begin
            if (ndata != 0) begin frame_bad++; $display("[MODEL] t=%0d command inside a frame after %0d bytes", cyc, ndata); end
            ndata = 0;
            for (int i = 0; i < 7; i++) hist[i] = hist[i+1];
            hist[7] = b;
        end else begin
            if (ndata == 0) begin
                if (!(hist[0] == 8'h15 && hist[1] == 8'h00 && hist[2] == 8'h5F && hist[3] == 8'h75 &&
                      hist[4] == 8'h00 && hist[5] == 8'h3F && hist[6] == 8'h87)) begin
                    frame_bad++; $display("[MODEL] t=%0d pixel data without the window commands", cyc);
                end
                lvl_cur = hist[7];
            end
            if (ndata % 2 == 0) hi = b;
            else fb_cur[ndata / 2] = {hi, b};
            ndata++;
            if (ndata == 2 * NPIX) begin
                fb      = fb_cur;
                lvl     = lvl_cur;
                ndata   = 0;
                nframes++;
            end
        end
    endfunction

    // CS# high periods: none shorter than 40 clocks (the frame gap is 50)
    longint t_cs_up = 0;
    always @(posedge cs_n) t_cs_up = cyc;
    always @(negedge cs_n) if (cyc - t_cs_up < 40) cs_gap_bad++;

    function automatic logic [15:0] px(input int x, input int y); return fb[y * 96 + x]; endfunction

    task automatic next_frames(input int n);
        int n0 = nframes;
        wait (nframes >= n0 + n);
    endtask

    // ------------------------------------------------------------------ expected init bytes
    logic [7:0] init_exp [44] = '{
        8'hFD, 8'h12, 8'hAE, 8'hA0, 8'h72, 8'hA1, 8'h00, 8'hA2, 8'h00, 8'hA4, 8'hA8, 8'h3F,
        8'hAD, 8'h8E, 8'hB0, 8'h0B, 8'hB1, 8'h31, 8'hB3, 8'hF0, 8'h8A, 8'h64, 8'h8B, 8'h78,
        8'h8C, 8'h64, 8'hBB, 8'h3A, 8'hBE, 8'h3E, 8'h87, 8'h06, 8'h81, 8'h91, 8'h82, 8'h50,
        8'h83, 8'h7D, 8'h2E, 8'h25, 8'h00, 8'h00, 8'h5F, 8'h3F};

    // Checks power-up number k and the 44 init bytes starting at byte index b0.
    task automatic check_powerup(input string tag, input int b0, input int k);
        int bad = 0;
        int b_on;
        wait (bytes.size() >= b0 + 46);
        for (int i = 0; i < 44; i++) if (bytes[b0+i] !== init_exp[i] || dcs[b0+i] !== 1'b0) bad++;
        check($sformatf("%s 44 init command bytes as expected (%0d wrong)", tag, bad), bad == 0);
        bad = 0;
        for (int i = 0; i < 44; i++) if (vcc_at_byte[b0+i] !== 1'b0) bad++;
        check($sformatf("%s VCCEN low through init (%0d bytes with it high)", tag, bad), bad == 0);
        b_on = b0 + 44;
        check($sformatf("%s display on ($AF) after init ($%h)", tag, bytes[b_on]), bytes[b_on] === 8'hAF && !dcs[b_on]);
        check($sformatf("%s RES# low after PMODEN >= 20 ms (%0d)", tag, t_res_dn[k] - t_pmoden_up[k]),
              t_res_dn[k] - t_pmoden_up[k] >= 20 * MS - 2 && t_res_dn[k] - t_pmoden_up[k] <= 21 * MS);
        check($sformatf("%s RES# low >= 1 ms (%0d)", tag, t_res_up[k] - t_res_dn[k]),
              t_res_up[k] - t_res_dn[k] >= 1 * MS - 2 && t_res_up[k] - t_res_dn[k] <= 2 * MS);
        check($sformatf("%s first byte >= 2 ms after RES# (%0d)", tag, tb[b0] - t_res_up[k]),
              tb[b0] - t_res_up[k] >= 2 * MS - 2 && tb[b0] - t_res_up[k] <= 3 * MS);
        check($sformatf("%s VCCEN >= 5 ms after the last init byte (%0d)", tag, t_vcc_up[k] - tb[b0+43]),
              t_vcc_up[k] - tb[b0+43] >= 5 * MS - 2 && t_vcc_up[k] - tb[b0+43] <= 6 * MS);
        check($sformatf("%s display on >= 25 ms after VCCEN (%0d)", tag, tb[b_on] - t_vcc_up[k]),
              tb[b_on] - t_vcc_up[k] >= 25 * MS - 2 && tb[b_on] - t_vcc_up[k] <= 26 * MS);
        check($sformatf("%s window commands >= 100 ms after display on (%0d)", tag, tb[b_on+1] - tb[b_on]),
              tb[b_on+1] - tb[b_on] >= 100 * MS - 2 && tb[b_on+1] - tb[b_on] <= 101 * MS);
    endtask

    // ------------------------------------------------------------------ pattern checks
    task automatic check_pattern0();
        logic [15:0] bars [8] = '{16'hFFFF, 16'hFFE0, 16'h07FF, 16'h07E0, 16'hF81F, 16'hF800, 16'h001F, 16'h0000};
        int bad = 0;
        for (int y = 0; y < 64; y++)
            for (int x = 0; x < 96; x++) begin
                logic [15:0] e;
                logic [4:0]  r = 5'(x / 3);
                e = (y >= 48) ? {r, r, r[4], r} : bars[x / 12];
                if (px(x, y) !== e) begin
                    if (bad < 4) $display("  (%0d,%0d) $%h exp $%h", x, y, px(x, y), e);
                    bad++;
                end
            end
        check($sformatf("T4 pattern 0 colour bars and grey ramp (%0d pixels wrong)", bad), bad == 0);
    endtask

    task automatic check_pattern1();
        int bad = 0;
        logic [15:0] p00 = px(0, 0);
        for (int y = 0; y < 64; y++)
            for (int x = 0; x < 96; x++)
                if (px(x, y) !== {5'(x / 3), 6'(y), p00[4:0]}) bad++;
        check($sformatf("T5 pattern 1 R = x/3, G = y, B constant (%0d wrong)", bad), bad == 0);
    endtask

    // Offset a (0..127) of the checkerboard in the latest frame, or -1.
    function automatic int checker_offset();
        for (int a = 0; a < 128; a++) begin
            int bad = 0;
            for (int y = 0; y < 64 && bad == 0; y++)
                for (int x = 0; x < 96 && bad == 0; x++) begin
                    logic [6:0] cx = 7'(x - a);
                    logic [5:0] cy = 6'(y - a);
                    if (px(x, y) !== ((cx[3] ^ cy[3]) ? 16'hFFFF : 16'h0010)) bad++;
                end
            if (bad == 0) return a;
        end
        return -1;
    endfunction

    // Box in the latest frame: top-left corner, lit pixel count, pixels breaking the rule
    // (other colours, or holes in the 12 x 12 square), and the colour.
    task automatic measure_box(output int bx, output int by, output int cnt, output int bad, output logic [15:0] col);
        bx = 999; by = 999; cnt = 0; bad = 0; col = 16'h0000;
        for (int y = 0; y < 64; y++)
            for (int x = 0; x < 96; x++)
                if (px(x, y) !== 16'h0000) begin
                    if (cnt == 0) col = px(x, y);
                    else if (px(x, y) !== col) bad++;
                    cnt++;
                    if (x < bx) bx = x;
                    if (y < by) by = y;
                end
        for (int y = by; y < by + 12 && y < 64; y++)
            for (int x = bx; x < bx + 12 && x < 96; x++)
                if (px(x, y) === 16'h0000) bad++;
    endtask

    function automatic bit step1(input int a, input int b); return (a - b <= 1) && (b - a <= 1); endfunction

    task automatic check_box();
        int x0, y0, n0, b0, x1, y1, n1, b1;
        logic [15:0] c0, c1;
        sw = 8'h03; next_frames(2);
        measure_box(x0, y0, n0, b0, c0);
        next_frames(1);
        measure_box(x1, y1, n1, b1, c1);
        check($sformatf("T7 one 12 x 12 box of one colour (%0d pixels, %0d bad, $%h)", n0, b0, c0),
              n0 == 144 && b0 == 0 && c0 !== 16'h0000);
        check($sformatf("T7 box moves by one pixel (%0d,%0d)->(%0d,%0d)", x0, y0, x1, y1),
              n1 == 144 && b1 == 0 && step1(x0, x1) && step1(y0, y1) && !(x0 == x1 && y0 == y1));
        sw = 8'h07; next_frames(2);
        measure_box(x0, y0, n0, b0, c0);
        next_frames(1);
        measure_box(x1, y1, n1, b1, c1);
        check($sformatf("T7 SW2 freezes the box (%0d,%0d)->(%0d,%0d)", x0, y0, x1, y1),
              n1 == 144 && x0 == x1 && y0 == y1 && c0 === c1);
    endtask

    task automatic check_powerdown();
        int nb;
        btn0 = 1;
        wait (t_vcc_dn.size() >= 1);
        nb = bytes.size();
        check($sformatf("T9 last byte before VCCEN drops is display off ($%h, dc %0d)", bytes[nb-1], dcs[nb-1]),
              bytes[nb-1] === 8'hAE && dcs[nb-1] === 1'b0);
        check("T9 display off is sent between frames", ndata == 0);
        wait (t_pmoden_dn.size() >= 1);
        check($sformatf("T9 PMODEN drops 400 ms after VCCEN (%0d)", t_pmoden_dn[0] - t_vcc_dn[0]),
              t_pmoden_dn[0] - t_vcc_dn[0] >= 400 * MS - 2 && t_pmoden_dn[0] - t_vcc_dn[0] <= 401 * MS);
        check("T9 nothing sent after display off", bytes.size() == nb);
        repeat (50 * MS) @(negedge clk);
        check("T9 stays off while BTN0 is held", pmoden === 1'b0 && vccen === 1'b0 && bytes.size() == nb);
        check($sformatf("T10 LEDs dark while off (%b)", led[3:0]), led[3:0] === 4'b0000);
        btn0 = 0;
        wait (t_pmoden_up.size() >= 2);
        check($sformatf("T9 PMODEN back about 20 ms after the release (%0d)", cyc),
              t_pmoden_up[1] - t_pmoden_dn[0] >= 50 * MS);
        check_powerup("T9", nb, 1);
        next_frames(1);
        check("T9 frames resume after the power-up", 1'b1);
    endtask

    // ------------------------------------------------------------------ stimulus
    initial begin
        // T1/T2 power-up
        repeat (19 * MS) @(negedge clk);
        check("T1 PMODEN low for the first 20 ms", pmoden === 1'b0 && bytes.size() == 0);
        wait (t_pmoden_up.size() >= 1);
        check_powerup("T1", 0, 0);

        // T4 pattern 0 and the default master current
        next_frames(1);
        check($sformatf("T8 master current byte $%h for SW[6:3] = 0", lvl), lvl === 8'h0F);
        check_pattern0();
        check($sformatf("T10 LEDs: PMODEN, RES#, VCCEN, streaming (%b)", led[3:0]), led[3:0] === 4'b1111);

        // T5 pattern 1
        sw = 8'h01; next_frames(2);
        check_pattern1();

        // T6 pattern 2
        sw = 8'h02; next_frames(2);
        begin
            int a0, a1;
            a0 = checker_offset();
            next_frames(1);
            a1 = checker_offset();
            check($sformatf("T6 pattern 2 is the 8 x 8 checkerboard (offsets %0d, %0d)", a0, a1), a0 >= 0 && a1 >= 0);
            check("T6 checkerboard moves one pixel per frame", a1 == ((a0 + 1) % 128));
        end

        // T7 pattern 3
        check_box();

        // T8 master current and SCK speed
        sw = 8'b0_1010_000;
        next_frames(1);
        sck_min = 1 << 30; sck_max = 0;
        next_frames(1);
        check($sformatf("T8 master current byte $%h for SW[6:3] = 10", lvl), lvl === 8'h05);
        check($sformatf("T8 SCK period 10 clocks (min %0d max %0d)", sck_min, sck_max), sck_min == 10 && sck_max == 10);
        sw = 8'b1_0000_000;
        repeat (2000) @(negedge clk);
        sck_min = 1 << 30; sck_max = 0;
        repeat (20000) @(negedge clk);
        check($sformatf("T8 SW7 SCK period 40 clocks (min %0d max %0d)", sck_min, sck_max), sck_min == 40 && sck_max == 40);
        sw = 8'h00;
        next_frames(2);

        // T9 BTN0 power-down and power-up again
        check_powerdown();

        // T3 SPI rules over the whole run
        check($sformatf("T3 SCK idle low, MOSI stable at SCK rising (%0d bad)", spi_bad), spi_bad == 0);
        check($sformatf("T3 D/C stable through each byte (%0d bad)", dc_unstable), dc_unstable == 0);
        check($sformatf("T3 no partial bytes (%0d)", partial), partial == 0);
        check($sformatf("T3 no CS# high period under 40 clocks (%0d)", cs_gap_bad), cs_gap_bad == 0);
        check($sformatf("T2 frames framed by the window commands (%0d bad)", frame_bad), frame_bad == 0);

        $display("oledrgb_demo_tb: %0d checks, %0d errors, %0d frames", checks, errors, nframes);
        if (errors == 0) $display("[oledrgb_demo_tb] SIMULATION PASS");
        else begin
            $display("[oledrgb_demo_tb] SIMULATION FAIL");
            $fatal(1, "oledrgb_demo_tb: %0d checks failed", errors);
        end
        $finish;
    end

    initial begin
        #2_000_000_000;
        #2_000_000_000;
        $display("[oledrgb_demo_tb] SIMULATION FAIL: timeout");
        $fatal(1, "oledrgb_demo_tb: timeout");
    end

endmodule : oledrgb_demo_tb

`default_nettype wire
