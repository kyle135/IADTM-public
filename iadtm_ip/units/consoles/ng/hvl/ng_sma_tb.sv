// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Unit bench for ng_cart's cartridge types (FEAT-092, FEAT-097): the standard latch,
//  Metal Slug 3's two SMA chips, Garou's, and Metal Slug X's question and answer chip. The
//  expected window bases and bit orders are MAME 0.242's (prot_sma.cpp, mslug3_bank_base,
//  mslug3a_bank_base and garou_bank_base), kept here in its form: byte offsets from
//  $100000, by number, the number's bits taken from the written word. Named checks:
//    sma_bank     every value of the word written to $2FFFE4 ($2FFFC0 on Garou's type), on
//                 the SMA types: the window's first, last and a random word; on the other
//                 types the write does nothing
//    sma_latch    the $2FFFF0-$2FFFFF latch, all 8 banks, on every type
//    sma_decode   writes to 20,000 random other window addresses change nothing
//    sma_fixed    $000000-$0FFFFF never moves, whatever the bank
//    sma_check    $2FE446 reads $9A37 on the SMA types and the P ROM on a standard
//                 cartridge; its neighbours read the P ROM on all
//    sma_random   Garou's $2FFFCC and $2FFFF0: 70,000 reads against MAME's generator, with
//                 other reads between; on the other types they read the P ROM
//    sma_reset    reset gives bank 0 on every type
//    msx_start    Metal Slug X's start-up test as the game's code makes it: question 0,
//                 then 1,057 answer bits, random data written meanwhile
//    msx_play     its checks during play: 40 rounds of a random question and 1,024 to
//                 2,048 answer bits. The table is random but for the last five bits of
//                 each question, which are the game's
//    msx_other    on the other types $2FFFE8 reads the P ROM, whatever was written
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

    localparam logic [23:0] OFF_K [0:54] = '{
        24'h000000, 24'h100000, 24'h200000, 24'h300000, 24'h280000, 24'h380000, 24'h2d0000,
        24'h3d0000, 24'h2f0000, 24'h3f0000, 24'h400000, 24'h500000, 24'h420000, 24'h520000,
        24'h440000, 24'h540000, 24'h498000, 24'h598000, 24'h4a0000, 24'h5a0000, 24'h4a8000,
        24'h5a8000, 24'h4b0000, 24'h5b0000, 24'h4b8000, 24'h5b8000, 24'h4c0000, 24'h5c0000,
        24'h4c8000, 24'h5c8000, 24'h4d0000, 24'h5d0000, 24'h458000, 24'h558000, 24'h460000,
        24'h560000, 24'h468000, 24'h568000, 24'h470000, 24'h570000, 24'h478000, 24'h578000,
        24'h480000, 24'h580000, 24'h488000, 24'h588000, 24'h490000, 24'h590000, 24'h5d0000,
        24'h5d8000, 24'h5e0000, 24'h5e8000, 24'h5f0000, 24'h5f8000, 24'h600000};
    localparam int BITS_K [0:5] = '{12, 14, 6, 7, 9, 5};
    // The last five bits of Metal Slug X's questions
    localparam logic [4:0] TAIL [0:7] = '{5'h00, 5'h14, 5'h1B, 5'h12, 5'h0B, 5'h08, 5'h07, 5'h13};
    localparam int         TABLE_AT = 'hDEDD2;

    logic        clk = 1'b0, rst_n = 1'b0;
    logic        rd = 1'b0, wr = 1'b0, ack = 1'b0;
    logic [23:1] adr = '0;
    logic [15:0] wdat = '0, pdat = '0;
    logic [ 2:0] ctype = 3'd0;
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

    function automatic logic [23:0] want_base(input logic [2:0] t, input logic [15:0] w);
        int n = 0;
        for (int i = 0; i < 6; i++)
            n = 2 * n + int'(w[(t == 3'd3) ? BITS_K[i] : (t == 3'd2) ? BITS_W[i] : BITS_G[i]]);
        if (n >= ((t == 3'd3) ? $size(OFF_K) : $size(OFF_G))) return 24'h100000;
        return 24'h100000 + ((t == 3'd3) ? OFF_K[n] : (t == 3'd2) ? OFF_W[n] : OFF_G[n]);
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

    // Metal Slug X's table, in the P ROM
    logic [7:0]  tab [0:4095];
    function automatic logic [15:0] rom_word(input logic [23:1] a);
        int b = int'({a, 1'b0}) - TABLE_AT;
        if (ctype == 3'd4 && b >= 0 && b < 4096) return {tab[b], tab[b + 1]};
        return a[16:1] ^ 16'h5A5A;
    endfunction
    function automatic logic tab_bit(input int i);
        return tab[i / 8][7 - i % 8];
    endfunction

    // A read cycle; the P ROM answers with its own address's low bits, but for the table
    task automatic read(input logic [23:0] a, output logic [15:0] d);
        @(negedge clk);
        adr = a[23:1]; rd = 1'b1;
        #1 check(req, "sma_check", "no request");
        @(negedge clk);
        ack = 1'b1; pdat = rom_word(padr);
        @(negedge clk);
        ack = 1'b0;
        check(ready, "sma_check", "not ready after the acknowledge");
        d = dat;
        rd = 1'b0;
        @(negedge clk);
    endtask

    // MAME's random_r
    logic [15:0] rng;
    function automatic logic [15:0] random_r();
        logic [15:0] old = rng;
        logic        nb = ^(old & 16'b1001_1000_1110_1100);
        rng = {old[14:0], nb};
        return old;
    endfunction

    // The game's accesses to Metal Slug X's chip: a data bit, a pulse on each strobe, a read
    task automatic msx_pulse(input logic [23:0] a, input logic [15:0] d);
        write(a, d);
        write(a, 16'h0000);
    endtask
    task automatic msx_step(input logic [15:0] data, input logic [15:0] one, output logic [15:0] d);
        write(24'h2FFFE0, data);
        msx_pulse(24'h2FFFE2, one);
        msx_pulse(24'h2FFFE4, one);
        read(24'h2FFFE8, d);
    endtask
    task automatic msx_random_table();
        for (int i = 0; i < 4096; i++) tab[i] = 8'($urandom);
        for (int b = 0; b < 8; b++) tab[512 * b + 255][4:0] = TAIL[b];
    endtask

    initial begin : RUN
        logic [15:0] d, w;
        logic [23:0] a, base;
        int          n_moved;
        void'($urandom(32'h4E47_5A37));
        for (int t = 0; t < 5; t++) begin
            ctype = 3'(t);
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
                write((t == 3) ? 24'h2FFFC0 : 24'h2FFFE4, w);
                if (t inside {1, 2, 3}) begin
                    n_moved += int'(want_base(ctype, w) != base);
                    base = want_base(ctype, w);
                end
                window(base, "sma_bank", $sformatf("$%04h to the bank register", w));
            end
            $display("[ng_sma_tb] check sma_bank: type %0d, 65536 words, %0d moved the window", t, n_moved);
            check((t inside {0, 4}) == (n_moved == 0), "sma_bank", "wrong number of moves");

            for (int i = 0; i < 20000; i++) begin
                a = (i < 64) ? 24'h2FFF80 + 24'(2 * i) : 24'h200000 + 24'($urandom_range(0, 524287) * 2);
                if (a >= 24'h2FFFF0 || a == ((t == 3) ? 24'h2FFFC0 : 24'h2FFFE4)) continue;
                write(a, 16'($urandom));
                window(base, "sma_decode", $sformatf("a write to $%06h", a));
            end

            for (int i = 0; i < 64; i++) begin
                write((t == 3) ? 24'h2FFFC0 : 24'h2FFFE4, 16'($urandom));
                adr = 23'($urandom_range(0, 524287));
                #1 check(padr == adr, "sma_fixed", $sformatf("$%06h reads $%06h", {adr, 1'b0}, {padr, 1'b0}));
            end

            for (int i = -2; i <= 2; i++) begin
                a = 24'(32'h2FE446 + 2 * i);
                read(a, d);
                check(d == ((t inside {1, 2, 3} && i == 0) ? 16'h9A37 : (padr[16:1] ^ 16'h5A5A)), "sma_check",
                      $sformatf("$%06h reads $%04h", a, d));
                read(a - 24'h200000, d);
                check(d == (padr[16:1] ^ 16'h5A5A), "sma_check", $sformatf("$%06h reads $%04h", a - 24'h200000, d));
            end

            rst_n = 1'b0; repeat (3) @(negedge clk); rst_n = 1'b1;
            rng = 16'h2345;
            for (int i = 0; i < ((t == 3) ? 70000 : 50); i++) begin
                a = ($urandom_range(0, 1) == 1) ? 24'h2FFFCC : 24'h2FFFF0;
                read(a, d);
                w = (t == 3) ? random_r() : (padr[16:1] ^ 16'h5A5A);
                check(d == w, "sma_random", $sformatf("read %0d, $%06h: $%04h, want $%04h", i, a, d, w));
                if ($urandom_range(0, 7) == 0) begin
                    a = 24'h2FFFCC ^ (24'd2 << $urandom_range(0, 5));
                    if (a != 24'h2FFFE8) begin
                        read(a, d);
                        check(d == (padr[16:1] ^ 16'h5A5A), "sma_random", $sformatf("$%06h reads $%04h", a, d));
                    end
                end
            end

            if (t == 4) begin : MSX
                int b, n;
                msx_random_table();
                write(24'h2FFFEA, 16'h0050);
                write(24'h2FFFEA, 16'h00A0);
                for (int i = 0; i < 4; i++) write(24'h2FFFE0 + 24'(2 * i), 16'h0000);
                for (int i = 0; i < 2048; i++) msx_step(tab_bit(i) ? 16'h00FF : 16'h0000, 16'h0001, d);
                msx_pulse(24'h2FFFE6, 16'h0001);
                for (int i = 0; i < 1057; i++) begin
                    msx_step(16'($urandom), 16'h0001, d);
                    check(d == 16'(tab_bit(2048 + i)), "msx_start", $sformatf("answer bit %0d: $%04h", i, d));
                end
                msx_pulse(24'h2FFFE6, 16'h0001);
                for (int k = 0; k < 40; k++) begin
                    if (k % 8 == 7) msx_random_table();
                    b = (k < 8) ? k : $urandom_range(0, 7);
                    for (int i = 0; i < 2048; i++) msx_step({16{tab_bit(4096 * b + i)}}, 16'h0FFF, d);
                    msx_pulse(24'h2FFFE6, 16'h00FF);
                    n = $urandom_range(1024, 2048);
                    for (int i = 0; i < n; i++) begin
                        msx_step(16'h0000, 16'h0FFF, d);
                        check(d == 16'(tab_bit(4096 * b + 2048 + i)), "msx_play",
                              $sformatf("question %0d, answer bit %0d: $%04h", b, i, d));
                    end
                end
                $display("[ng_sma_tb] check msx_start, msx_play: 41 questions");
            end : MSX
            else begin
                write(24'h2FFFE0, 16'h0001);
                msx_pulse(24'h2FFFE2, 16'h0FFF);
                msx_pulse(24'h2FFFE6, 16'h0001);
                read(24'h2FFFE8, d);
                check(d == (padr[16:1] ^ 16'h5A5A) && padr[19:1] == 19'(24'h0FFFE8 >> 1), "msx_other", $sformatf("$%04h", d));
            end
        end
        if (failures != 0) $fatal(1, "[ng_sma_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_sma_tb] PASS: sma_bank, sma_latch, sma_decode, sma_fixed, sma_check, sma_random, sma_reset, msx_start, msx_play, msx_other");
        $finish;
    end : RUN

endmodule : ng_sma_tb
`default_nettype wire
