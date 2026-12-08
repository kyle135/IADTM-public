`timescale 1ns/1ps
`default_nettype none

// tg16_sd_disc against modelled cards (hvl/tg16_sd_card_model.sv, pattern contents), asked
// as tg16_cd_drive asks: a request, then the next only after the last byte.
//   card 0: SDHC (block addresses): the header, then 40 sectors at random LBAs up to
//           500,000 (a 99-minute disc's 445,500 and past), each byte checked; a sector's
//           time at 5.37 MHz; then 6 asked back to back (each in the clock after the last
//           byte of the one before, while its last block is still being read), as CD
//           audio asks
//   card 1: v1 (byte addresses, which must be multiples of 512): the header and 8 sectors
//   card 2: one block fails (R1 error): that request still gives 2352 bytes (zeros from
//           the failed block on), o_err with code 5, and the next request reads correctly
//   card 3: no card: o_present stays low, o_err with code 1
module tg16_sd_disc_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;                       // 21.477 MHz

    int pass_count = 0, fail_count = 0;
    task automatic check(input string what, input bit ok, input string detail = "");
        if (ok) pass_count++;
        else begin fail_count++; $display("FAIL: %s %s", what, detail); end
    endtask

    function automatic logic [7:0] pattern(input int b, input int i);
        return 8'(b * 29 + i * 3 + (i >> 7) + (b >> 8));
    endfunction

    localparam int FAIL_LBA = 1234;                 // Card 2: its third block fails
    localparam int N = 4;
    logic [N-1:0] req = '0, hdr = '0;
    logic [19:0]  lba [N];
    wire  [N-1:0] cs, sclk, mosi, miso, present, valid, busy, err;
    wire  [7:0]   data [N];
    wire  [2:0]   code [N];
    int           reads [N], bad_adr [N];

    for (genvar k = 0; k < N; k++) begin : CARD
        tg16_sd_disc #(.HALF_SLOW(8)) dut (
            .i_clk(clk), .i_rst_n(rst_n), .o_cs(cs[k]), .o_sclk(sclk[k]), .o_mosi(mosi[k]),
            .i_miso(miso[k]), .i_slow(1'b0), .o_v2(), .o_hc(), .o_present(present[k]), .i_req(req[k]), .i_hdr(hdr[k]),
            .i_lba(lba[k]), .o_valid(valid[k]), .o_data(data[k]), .o_busy(busy[k]),
            .o_err(err[k]), .o_err_code(code[k]));
        tg16_sd_card_model #(.V1(k == 1), .ABSENT(k == 3),
                             .FAIL_BLOCK(k == 2 ? 1 + 5 * FAIL_LBA + 2 : -1)) card (
            .cs(cs[k]), .sclk(sclk[k]), .mosi(mosi[k]), .miso(miso[k]),
            .o_reads(reads[k]), .o_bad_adr(bad_adr[k]));
    end

    // Bytes received by each, in order
    logic [7:0] got [N][$];
    always @(posedge clk) for (int k = 0; k < N; k++) if (valid[k]) got[k].push_back(data[k]);

    // One request; returns the clocks it took. Waits a while past the last byte for strays.
    task automatic ask(input int k, input bit is_hdr, input int l, output int clocks);
        int n0, want;
        want = is_hdr ? 512 : 2352;
        got[k].delete();
        @(posedge clk); req[k] <= 1'b1; hdr[k] <= is_hdr; lba[k] <= 20'(l);
        @(posedge clk); req[k] <= 1'b0;
        clocks = 1;
        while (got[k].size() < want && clocks < 2000000) begin @(posedge clk); clocks++; end
        if (!back_to_back) begin
            wait (!busy[k]);
            repeat (50) @(posedge clk);
        end
    endtask
    bit back_to_back = 0;                           // The next request as soon as the bytes are in

    task automatic check_bytes(input int k, input string what, input bit is_hdr, input int l,
                               input int zero_from = 99999);
        int bad = 0, want = is_hdr ? 512 : 2352;
        check({what, ": byte count"}, got[k].size() == want, $sformatf("%0d", got[k].size()));
        for (int i = 0; i < got[k].size() && i < want; i++) begin
            int b = is_hdr ? 0 : 1 + 5 * l + i / 512;
            logic [7:0] e = (i >= zero_from) ? 8'h00 : pattern(b, i % 512);
            if (got[k][i] !== e) begin
                if (bad < 3) $display("  %s byte %0d = %02x, expected %02x", what, i, got[k][i], e);
                bad++;
            end
        end
        check({what, ": bytes"}, bad == 0, $sformatf("%0d wrong", bad));
    endtask

    initial begin
        int t, tmax = 0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        wait (present[0] && present[1] && present[2]);
        fork begin wait (err[3]); end begin repeat (200000) @(posedge clk); end join_any
        disable fork;
        check("card 3 (none): no disc", !present[3]);
        check("card 3 (none): error 1", err[3] && code[3] == 3'd1, $sformatf("%0d %0d", err[3], code[3]));

        // Card 0: SDHC
        ask(0, 1, 0, t);
        check_bytes(0, "SDHC header", 1, 0);
        for (int n = 0; n < 40; n++) begin
            int l = (n < 3) ? n : (n == 3) ? 499999 : $urandom_range(499998, 3);
            ask(0, 0, l, t);
            if (t > tmax) tmax = t;
            check_bytes(0, $sformatf("SDHC sector %0d", l), 0, l);
        end
        $display("tg16_sd_disc_tb: longest sector %0d clocks (%.2f ms)", tmax, tmax * 46.56e-6);
        check("SDHC: a sector within the drive's 16 ms", tmax < 280000, $sformatf("%0d clocks", tmax));
        check("SDHC: 5 reads a sector", reads[0] == 1 + 5 * 40, $sformatf("%0d", reads[0]));
        // Back to back, as CD audio asks: each request in the clock after the last byte
        back_to_back = 1;
        for (int n = 0; n < 6; n++) begin
            ask(0, 0, 2000 + n, t);
            check_bytes(0, $sformatf("back-to-back sector %0d", 2000 + n), 0, 2000 + n);
        end
        back_to_back = 0;
        wait (!busy[0]); repeat (50) @(posedge clk);
        check("SDHC: back to back, 5 reads a sector", reads[0] == 1 + 5 * 46, $sformatf("%0d", reads[0]));
        check("SDHC: no error", !err[0]);

        // Card 1: v1
        ask(1, 1, 0, t);
        check_bytes(1, "v1 header", 1, 0);
        for (int n = 0; n < 8; n++) begin
            int l = $urandom_range(80000);
            ask(1, 0, l, t);
            check_bytes(1, $sformatf("v1 sector %0d", l), 0, l);
        end
        check("v1: byte addresses aligned", bad_adr[1] == 0, $sformatf("%0d", bad_adr[1]));
        check("v1: no error", !err[1]);

        // Card 2: a failing block
        ask(2, 0, 7, t);
        check_bytes(2, "card 2 sector 7", 0, 7);
        check("card 2: no error yet", !err[2]);
        ask(2, 0, FAIL_LBA, t);
        check_bytes(2, "failing sector", 0, FAIL_LBA, 1024);
        check("failing sector: error 5", err[2] && code[2] == 3'd5, $sformatf("%0d %0d", err[2], code[2]));
        ask(2, 0, 8, t);
        check_bytes(2, "card 2 sector 8 after the error", 0, 8);

        $display("tg16_sd_disc_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_sd_disc_tb failed");
        $finish;
    end

    initial begin #5s; $fatal(1, "tg16_sd_disc_tb: timeout"); end
endmodule
`default_nettype wire
