//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_adpcmb. sw/ng_adpcmb_gen.py writes a 256 KiB ROM, a
//  script of port A register writes and, from its own model, the left and right outputs
//  and the end flag of every sample; this bench plays the script against a ROM model and
//  compares every sample. i_ce runs every third master clock, as from ng_clkgen. Named
//  checks:
//    adpcmb_samples every left and right output equals the reference: rising, falling,
//                   alternating and random data at Delta-N from 0 to $FFFF, a level
//                   sweep, every pan, repeat, stop, restart while playing, and random
//                   register traffic
//    adpcmb_flag    the end flag after every sample, masked and reset through port A $1C
//    adpcmb_tick    one sample every 144 YM2610 clocks (432 master clocks)
//    adpcmb_rom     at most 1 ROM read a sample
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_adpcmb_tb;

    localparam int MAX_WRITES  = 8192;
    localparam int MAX_SAMPLES = 1 << 18;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce = 1'b0;
    logic        wr = 1'b0;
    logic [ 7:0] adr = 8'd0, wdat = 8'd0;
    logic        flag, rom_rd, tick;
    logic [23:0] rom_adr;
    logic [ 7:0] rom_dat;
    logic signed [15:0] l, r;

    always #20.69 clk = ~clk;

    ng_adpcmb dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce ( ce ),
        .i_wr ( wr ), .i_adr ( adr ), .i_dat ( wdat ), .o_flag ( flag ),
        .o_rom_rd ( rom_rd ), .o_rom_adr ( rom_adr ), .i_rom_dat ( rom_dat ),
        .o_tick ( tick ), .o_l ( l ), .o_r ( r ));

    ng_rom_model #(.AW(18), .DW(8), .INIT_FILE("sw/out/ng_adpcmb_rom.hex")) u_rom (
        .i_clk ( clk ), .i_adr ( rom_adr[17:0] ), .o_dat ( rom_dat ));

    logic [39:0] writes [0:MAX_WRITES-1];       // TTTTTTRRDD
    logic [35:0] expect_s [0:MAX_SAMPLES-1];    // left, right, flag
    int          n_writes, n_samples;
    int          failures = 0;
    int          ph = 0;
    int          clk_n = 0;
    int          reads_this = 0, max_reads = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_adpcmb_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    always @(negedge clk) begin : CE_GEN
        ce = rst_n && (ph == 0);
        ph = (ph == 2) ? 0 : ph + 1;
    end : CE_GEN

    always @(posedge clk) begin : COUNT
        clk_n++;
        if (rom_rd) reads_this++;
    end : COUNT

    // Apply every write for sample t, one per master clock, before that sample.
    int wi = 0;
    task automatic apply_writes(input int t);
        while (wi < n_writes && int'(writes[wi][39:16]) == t) begin
            @(negedge clk);
            wr = 1; adr = writes[wi][15:8]; wdat = writes[wi][7:0];
            wi++;
        end
        @(negedge clk);
        wr = 0;
    endtask

    initial begin : RUN
        int t, last_tick, bad_s = 0, bad_f = 0;
        logic signed [15:0] wl, wrr;
        for (int i = 0; i < MAX_WRITES; i++) writes[i] = '1;
        for (int i = 0; i < MAX_SAMPLES; i++) expect_s[i] = '1;
        $readmemh("sw/out/ng_adpcmb_writes.hex", writes);
        $readmemh("sw/out/ng_adpcmb_expect.hex", expect_s);
        n_writes = 0;
        while (n_writes < MAX_WRITES && writes[n_writes] !== '1) n_writes++;
        n_samples = 0;
        while (n_samples < MAX_SAMPLES && expect_s[n_samples] !== '1) n_samples++;
        $display("[ng_adpcmb_tb] %0d writes, %0d samples", n_writes, n_samples);
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        apply_writes(0);
        last_tick = -1;
        t = 0;
        while (t < n_samples) begin
            @(posedge clk);
            #1;
            if (tick) begin
                if (last_tick >= 0)
                    check(clk_n - last_tick == 432, "adpcmb_tick",
                          $sformatf("samples %0d master clocks apart", clk_n - last_tick));
                last_tick = clk_n;
                max_reads = (reads_this > max_reads) ? reads_this : max_reads;
                check(reads_this <= 1, "adpcmb_rom", $sformatf("%0d ROM reads in a sample", reads_this));
                reads_this = 0;
                wl  = expect_s[t][35:20];
                wrr = expect_s[t][19:4];
                if (l !== wl || r !== wrr) begin
                    bad_s++;
                    if (bad_s <= 10) check(0, "adpcmb_samples",
                        $sformatf("sample %0d: %0d / %0d, want %0d / %0d", t, l, r, wl, wrr));
                end
                if (flag !== expect_s[t][0]) begin
                    bad_f++;
                    if (bad_f <= 10) check(0, "adpcmb_flag",
                        $sformatf("sample %0d: flag %0d, want %0d", t, flag, expect_s[t][0]));
                end
                t++;
                apply_writes(t);
            end
        end
        $display("[ng_adpcmb_tb] check adpcmb_samples: %0d samples, %0d differ", n_samples, bad_s);
        $display("[ng_adpcmb_tb] check adpcmb_flag: %0d samples, %0d differ", n_samples, bad_f);
        $display("[ng_adpcmb_tb] check adpcmb_rom: at most %0d read a sample", max_reads);
        if (failures != 0) $fatal(1, "[ng_adpcmb_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_adpcmb_tb] PASS: adpcmb_samples, adpcmb_flag, adpcmb_tick, adpcmb_rom");
        $finish;
    end : RUN

endmodule : ng_adpcmb_tb
`default_nettype wire
