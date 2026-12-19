// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Unit bench for ng_cart's cartridge types (FEAT-092): the standard latch, and Metal
//  Slug 3's two SMA chips. The expected window bases and bit orders are MAME 0.242's
//  (prot_sma.cpp, mslug3_bank_base and mslug3a_bank_base), kept here in its form: byte
//  offsets from $100000, by number, the number's bits taken from the written word. Named
//  checks:
//    sma_bank     every value of the word written to $2FFFE4, on both SMA types: the
//                 window's first, last and a random word; on a standard cartridge the
//                 write does nothing
//    sma_latch    the $2FFFF0-$2FFFFF latch, all 8 banks, on every type
//    sma_decode   writes to 20,000 random other window addresses change nothing
//    sma_fixed    $000000-$0FFFFF never moves, whatever the bank
//    sma_check    $2FE446 reads $9A37 on the SMA types and the P ROM on a standard
//                 cartridge; its neighbours read the P ROM on all
//    sma_reset    reset gives bank 0 on every type
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_sma_tb;

    localparam logic [23:0] OFF_G [0:48] = '{
        24'h000000, 24'h020000, 24'h040000, 24'h060000, 24'h070000, 24'h090000, 24'h0B0000,
        24'h0D0000, 24'h0E0000, 24'h0F0000, 24'h120000, 24'h130000, 24'h140000, 24'h150000,
        24'h180000, 24'h190000, 24'h1A0000, 24'h1B0000, 24'h1E0000, 24'h1F0000, 24'h200000,
        24'h210000, 24'h240000, 24'h250000, 24'h260000, 24'h270000, 24'h2A0000, 24'h2B0000,
        24'h2C0000, 24'h2D0000, 24'h300000, 24'h310000, 24'h320000, 24'h330000, 24'h360000,
        24'h370000, 24'h380000, 24'h390000, 24'h3C0000, 24'h3D0000, 24'h400000, 24'h410000,
        24'h440000, 24'h450000, 24'h460000, 24'h470000, 24'h4A0000, 24'h4B0000, 24'h4C0000};
    localparam int BITS_G [0:5] = '{9, 3, 6, 15, 12, 14};
    localparam logic [23:0] OFF_W [0:48] = '{
        24'h000000, 24'h030000, 24'h040000, 24'h070000, 24'h080000, 24'h0A0000, 24'h0C0000,
        24'h0E0000, 24'h0F0000, 24'h100000, 24'h130000, 24'h140000, 24'h150000, 24'h160000,
        24'h190000, 24'h1A0000, 24'h1B0000, 24'h1C0000, 24'h1F0000, 24'h200000, 24'h210000,
        24'h220000, 24'h250000, 24'h260000, 24'h270000, 24'h280000, 24'h2B0000, 24'h2C0000,
        24'h2D0000, 24'h2E0000, 24'h310000, 24'h320000, 24'h330000, 24'h340000, 24'h370000,
        24'h380000, 24'h390000, 24'h3A0000, 24'h3D0000, 24'h3E0000, 24'h400000, 24'h410000,
        24'h440000, 24'h450000, 24'h460000, 24'h470000, 24'h4A0000, 24'h4B0000, 24'h4C0000};
    localparam int BITS_W [0:5] = '{11, 12, 6, 1, 3, 15};

    logic        clk = 1'b0, rst_n = 1'b0;
    logic        rd = 1'b0, wr = 1'b0, ack = 1'b0;
    logic [23:1] adr = '0;
    logic [15:0] wdat = '0, pdat = '0;
    logic [ 1:0] ctype = 2'd0;
    wire         ready, req;
    wire  [15:0] dat;
    wire  [ 2:0] bank;
    wire  [23:1] padr;

    always #5 clk = ~clk;

    ng_cart dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_rd ( rd ), .i_adr ( adr ),
        .i_pbank_wr ( wr ), .i_wdat ( wdat ), .i_type ( ctype ),
        .o_ready ( ready ), .o_dat ( dat ), .o_bank ( bank ),
        .o_prom_req ( req ), .o_prom_adr ( padr ), .i_prom_ack ( ack ), .i_prom_dat ( pdat ));

    int          failures = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_sma_tb] FAIL %s: %s (type %0d)", name, msg, ctype);
        end
    endtask

    function automatic logic [23:0] want_base(input logic [1:0] t, input logic [15:0] w);
        int n = 0;
        for (int i = 0; i < 6; i++) n = 2 * n + int'(w[(t == 2'd2) ? BITS_W[i] : BITS_G[i]]);
        if (n >= $size(OFF_G)) return 24'h100000;
        return 24'h100000 + ((t == 2'd2) ? OFF_W[n] : OFF_G[n]);
    endfunction

    task automatic write(input logic [23:0] a, input logic [15:0] d);
        @(negedge clk);
        adr = a[23:1]; wdat = d; wr = 1'b1;
        @(negedge clk);
        wr = 1'b0;
    endtask

    // The window's base, seen at its first and last words and at a random one
    task automatic window(input logic [23:0] base, input string name, input string msg);
        logic [19:0] o;
        for (int i = 0; i < 3; i++) begin
            o = (i == 0) ? 20'h00000 : (i == 1) ? 20'hFFFFE : 20'($urandom);
            adr = 23'((24'h200000 | 24'(o)) >> 1);
            #1;
            check({padr, 1'b0} == base + {4'd0, o[19:1], 1'b0}, name,
                  $sformatf("%s: $%06h reads $%06h, window base $%06h", msg, {adr, 1'b0}, {padr, 1'b0}, base));
        end
    endtask

    // A read cycle; the P ROM answers with its own address's low bits
    task automatic read(input logic [23:0] a, output logic [15:0] d);
        @(negedge clk);
        adr = a[23:1]; rd = 1'b1;
        #1 check(req, "sma_check", "no request");
        @(negedge clk);
        ack = 1'b1; pdat = padr[16:1] ^ 16'h5A5A;
        @(negedge clk);
        ack = 1'b0;
        check(ready, "sma_check", "not ready after the acknowledge");
        d = dat;
        rd = 1'b0;
        @(negedge clk);
    endtask

    initial begin : RUN
        logic [15:0] d, w;
        logic [23:0] a, base;
        int          n_moved;
        void'($urandom(32'h4E47_5A37));
        for (int t = 0; t < 3; t++) begin
            ctype = 2'(t);
            rst_n = 1'b0; repeat (3) @(negedge clk); rst_n = 1'b1;
            window(24'h100000, "sma_reset", "after reset");

            for (int b = 0; b < 8; b++) begin
                write(24'h2FFFF0 + 24'($urandom_range(0, 7) * 2), 16'($urandom & ~7) | 16'(b));
                base = 24'h100000 * 24'(b + 1);
                window(base, "sma_latch", $sformatf("bank %0d", b));
                check(bank == 3'(b), "sma_latch", $sformatf("o_bank %0d, want %0d", bank, b));
            end
            $display("[ng_sma_tb] check sma_latch: type %0d, 8 banks", t);

            n_moved = 0;
            for (int i = 0; i < 65536; i++) begin
                w = 16'(i);
                write(24'h2FFFE4, w);
                if (t != 0) begin
                    n_moved += int'(want_base(ctype, w) != base);
                    base = want_base(ctype, w);
                end
                window(base, "sma_bank", $sformatf("$%04h to $2FFFE4", w));
            end
            $display("[ng_sma_tb] check sma_bank: type %0d, 65536 words, %0d moved the window", t, n_moved);
            check((t == 0) == (n_moved == 0), "sma_bank", "wrong number of moves");

            for (int i = 0; i < 20000; i++) begin
                a = (i < 64) ? 24'h2FFF80 + 24'(2 * i) : 24'h200000 + 24'($urandom_range(0, 524287) * 2);
                if (a >= 24'h2FFFF0 || a == 24'h2FFFE4) continue;
                write(a, 16'($urandom));
                window(base, "sma_decode", $sformatf("a write to $%06h", a));
            end

            for (int i = 0; i < 64; i++) begin
                write(24'h2FFFE4, 16'($urandom));
                adr = 23'($urandom_range(0, 524287));
                #1 check(padr == adr, "sma_fixed", $sformatf("$%06h reads $%06h", {adr, 1'b0}, {padr, 1'b0}));
            end

            for (int i = -2; i <= 2; i++) begin
                a = 24'(32'h2FE446 + 2 * i);
                read(a, d);
                check(d == ((t != 0 && i == 0) ? 16'h9A37 : (padr[16:1] ^ 16'h5A5A)), "sma_check",
                      $sformatf("$%06h reads $%04h", a, d));
                read(a - 24'h200000, d);
                check(d == (padr[16:1] ^ 16'h5A5A), "sma_check", $sformatf("$%06h reads $%04h", a - 24'h200000, d));
            end
        end
        if (failures != 0) $fatal(1, "[ng_sma_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_sma_tb] PASS: sma_bank, sma_latch, sma_decode, sma_fixed, sma_check, sma_reset");
        $finish;
    end : RUN

endmodule : ng_sma_tb
`default_nettype wire
