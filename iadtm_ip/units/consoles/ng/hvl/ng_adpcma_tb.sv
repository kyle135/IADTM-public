// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_adpcma. sw/ng_adpcma_gen.py writes a 256 KiB V ROM, a
//  script of register writes and, from its own model, the left and right sums and the
//  end flags of every sample; this bench plays the script against a V ROM model and
//  compares every sample. i_ce runs every third master clock, as from ng_clkgen. Named
//  checks:
//    adpcma_samples every left and right sum equals the reference: each channel alone
//                   and all six together, rising, falling, ringing and random data, every
//                   pan, total and channel level sweeps, key off and key on mid-sample,
//                   restarts, the 20-bit end compare, and random register traffic
//    adpcma_flags   the end flags after every sample, masked and reset through port A $1C
//    adpcma_tick    one sample every 432 YM2610 clocks (1,296 master clocks)
//    adpcma_vrom    at most 6 V ROM reads a sample, one at a time
//    adpcma_port    the V ROM answers each read after a random 1-198 clocks (Gate 7;
//                   +VROM_LAT=<n> fixes it), two samples in 16 all at 198, with junk
//                   on its bus otherwise: every latency seen, no sample late
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_adpcma_tb;

    localparam int MAX_WRITES  = 8192;
    localparam int MAX_SAMPLES = 1 << 17;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce = 1'b0;
    logic        wr_b = 1'b0, wr_flag = 1'b0;
    logic [ 7:0] adr_b = 8'd0, wdat = 8'd0;
    logic [ 5:0] flags;
    logic        vrom_req, late;
    logic        vrom_ack = 1'b0;
    logic [ 7:0] vrom_q, vrom_junk = 8'h00;
    logic [23:0] vrom_adr;
    logic [ 7:0] vrom_dat;
    logic        tick;
    logic signed [18:0] l, r;

    always #20.69 clk = ~clk;

    ng_adpcma dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce ( ce ),
        .i_wr_b ( wr_b ), .i_adr_b ( adr_b ), .i_wr_flag ( wr_flag ), .i_dat ( wdat ),
        .o_flags ( flags ), .o_vrom_req ( vrom_req ), .o_vrom_adr ( vrom_adr ),
        .i_vrom_ack ( vrom_ack ), .i_vrom_dat ( vrom_dat ), .o_late ( late ),
        .o_tick ( tick ), .o_l ( l ), .o_r ( r ));

    ng_rom_model #(.AW(18), .DW(8), .INIT_FILE("sw/out/ng_adpcma_vrom.hex")) u_vrom (
        .i_clk ( clk ), .i_adr ( vrom_adr[17:0] ), .o_dat ( vrom_q ));

    logic [43:0] writes [0:MAX_WRITES-1];       // TTTTTTPRRDD
    logic [47:0] expect_s [0:MAX_SAMPLES-1];    // left, right, flags
    int          n_writes, n_samples;
    int          failures = 0;
    int          ph = 0;
    int          clk_n = 0;
    int          reads_this = 0, max_reads = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_adpcma_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom (or $urandom_range); a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    //-----------------------------------------------------------------------------------
    // V ROM port: each read is answered a random 1 to MAX_LAT clocks later (a third
    // at 1), samples 0 and 1 of every 16 (both nibble phases) all at MAX_LAT, the
    // budget; +VROM_LAT=<n> fixes the latency. The data bus carries junk except in
    // the acknowledge clock.
    //-----------------------------------------------------------------------------------
    localparam int MAX_LAT = 198;
    int          lat_fixed = 0, t_cur = 0;
    int          vrom_left = 0, n_req = 0, n_late = 0, lat_this = 0, worst_lat = 0;
    bit          lat_seen [1:1024];

    assign vrom_dat = vrom_ack ? vrom_q : vrom_junk;

    always @(posedge clk) begin : PORT
        int lat;
        bit ack_next;
        ack_next = 1'b0;
        vrom_junk <= 8'(urand());
        if (rst_n) begin
            if (late) n_late++;
            if (vrom_req) begin
                check(vrom_left == 0, "adpcma_vrom", "a read before the last one's acknowledge");
                if (lat_fixed != 0)       lat = lat_fixed;
                else if (t_cur % 16 < 2)  lat = MAX_LAT;
                else if (urand() % 3 == 0) lat = 1;
                else                      lat = $urandom_range(1, MAX_LAT);
                lat_seen[lat] = 1;
                vrom_left = lat;
                lat_this += lat;
                reads_this++;
                n_req++;
            end
            if (vrom_left != 0) begin
                vrom_left--;
                ack_next = (vrom_left == 0);
            end
        end
        vrom_ack <= ack_next;
    end : PORT

    always @(negedge clk) begin : CE_GEN
        ce = rst_n && (ph == 0);
        ph = (ph == 2) ? 0 : ph + 1;
    end : CE_GEN

    always @(posedge clk) begin : COUNT
        clk_n++;
    end : COUNT

    // Apply every write for sample t, one per master clock, before that sample.
    int wi = 0;
    task automatic apply_writes(input int t);
        while (wi < n_writes && int'(writes[wi][43:20]) == t) begin
            @(negedge clk);
            wr_b    = (writes[wi][19:16] == 4'd0);
            wr_flag = (writes[wi][19:16] == 4'd1);
            adr_b   = writes[wi][15:8];
            wdat    = writes[wi][7:0];
            wi++;
        end
        @(negedge clk);
        wr_b = 0; wr_flag = 0;
    endtask

    initial begin : RUN
        int t, last_tick, bad_s = 0, bad_f = 0;
        logic signed [18:0] wl, wrr;
        for (int i = 0; i < MAX_WRITES; i++) writes[i] = '1;
        for (int i = 0; i < MAX_SAMPLES; i++) expect_s[i] = '1;
        $readmemh("sw/out/ng_adpcma_writes.hex", writes);
        $readmemh("sw/out/ng_adpcma_expect.hex", expect_s);
        n_writes = 0;
        while (n_writes < MAX_WRITES && writes[n_writes] !== '1) n_writes++;
        n_samples = 0;
        while (n_samples < MAX_SAMPLES && expect_s[n_samples] !== '1) n_samples++;
        $display("[ng_adpcma_tb] %0d writes, %0d samples", n_writes, n_samples);
        void'($value$plusargs("VROM_LAT=%d", lat_fixed));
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
                    check(clk_n - last_tick == 1296, "adpcma_tick",
                          $sformatf("samples %0d master clocks apart", clk_n - last_tick));
                last_tick = clk_n;
                max_reads = (reads_this > max_reads) ? reads_this : max_reads;
                check(reads_this <= 6, "adpcma_vrom", $sformatf("%0d V ROM reads in a sample", reads_this));
                reads_this = 0;
                worst_lat = (lat_this > worst_lat) ? lat_this : worst_lat;
                lat_this = 0;
                wl  = expect_s[t][46:28];
                wrr = expect_s[t][26:8];
                if (l !== wl || r !== wrr) begin
                    bad_s++;
                    if (bad_s <= 10) check(0, "adpcma_samples",
                        $sformatf("sample %0d: %0d / %0d, want %0d / %0d", t, l, r, wl, wrr));
                end
                if (flags !== expect_s[t][5:0]) begin
                    bad_f++;
                    if (bad_f <= 10) check(0, "adpcma_flags",
                        $sformatf("sample %0d: flags %b, want %b", t, flags, expect_s[t][5:0]));
                end
                t++;
                t_cur = t;
                apply_writes(t);
            end
        end
        $display("[ng_adpcma_tb] check adpcma_samples: %0d samples, %0d differ", n_samples, bad_s);
        $display("[ng_adpcma_tb] check adpcma_flags: %0d samples, %0d differ", n_samples, bad_f);
        $display("[ng_adpcma_tb] check adpcma_vrom: at most %0d reads a sample", max_reads);
        begin
            int n_seen;
            n_seen = 0;
            for (int i = 1; i <= MAX_LAT; i++) n_seen += lat_seen[i];
            $display("[ng_adpcma_tb] check adpcma_port: %0d reads, %0d of %0d latencies seen, worst sample %0d clocks of latency, %0d late",
                     n_req, n_seen, MAX_LAT, worst_lat, n_late);
            check(n_late == 0, "adpcma_port", $sformatf("%0d late samples", n_late));
            check(lat_fixed != 0 || (n_seen == MAX_LAT && worst_lat >= 6 * MAX_LAT), "adpcma_port",
                  "too few latencies, or no sample at the full budget");
        end
        if (failures != 0) $fatal(1, "[ng_adpcma_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_adpcma_tb] PASS: adpcma_samples, adpcma_flags, adpcma_tick, adpcma_vrom, adpcma_port");
        $finish;
    end : RUN

endmodule : ng_adpcma_tb
`default_nettype wire
