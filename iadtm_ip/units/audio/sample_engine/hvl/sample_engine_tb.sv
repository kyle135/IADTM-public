//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sample_engine_tb.sv
//  Module:      sample_engine_tb
//  Description:
//      The sample engine with a memory whose answers come late and unevenly. A model works out each
//      pair of samples from the voices' settings alone, in whole samples and with no idea of words,
//      rounds or places; every pair must be the same to the bit.
//
//      Cases by hand: a sound as it was recorded, halfway between samples, a loop, sliding volumes, an end, too loud
//      (limited), keys on and off in one period, the registers, another sound at the same place, a memory that is too slow,
//      one that answers with an error. Then random: all voices with any pitch, length, loop and volume, changed as they play.
//
//      +ROUNDS=<n> random periods (6000), +SEED=<n>.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sample_engine_tb;
    localparam int VOICES = 16, PERIOD = 2048, HALVES = 1 << 16;
    logic               clk = 1'b0, rst_n = 1'b0;
    logic               psel = 0, penable = 0, pwrite = 0;
    logic [11:0]        paddr = 0;
    logic [31:0]        pwdata = 0;
    logic [3:0]         pstrb = 4'hF;
    wire                pready, pslverr;
    wire  [31:0]        prdata, araddr;
    wire                arvalid, rready, valid;
    logic               arready = 0, rvalid = 0;
    logic [63:0]        rdata = 0;
    logic [1:0]         rresp = 0;
    wire signed [15:0]  left, right;
    always #5 clk = !clk;

    sample_engine #( .VOICES ( VOICES ), .PERIOD ( PERIOD ) ) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_psel ( psel ), .i_penable ( penable ), .i_pwrite ( pwrite ), .i_paddr ( paddr ), .i_pwdata ( pwdata ),
        .i_pstrb ( pstrb ), .o_pready ( pready ), .o_prdata ( prdata ), .o_pslverr ( pslverr ),
        .o_araddr ( araddr ), .o_arvalid ( arvalid ), .i_arready ( arready ), .i_rdata ( rdata ), .i_rresp ( rresp ),
        .i_rvalid ( rvalid ), .o_rready ( rready ), .o_left ( left ), .o_right ( right ), .o_valid ( valid ));

    int checks = 0, failed = 0;
    task automatic check(input int got, input int want, input string what);
        checks++;
        if (got !== want) begin
            failed++;
            if (failed < 20) $display("[FAIL] %s: %0d, not %0d, at %0t", what, got, want, $time);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Memory
    //-----------------------------------------------------------------------------------
    logic signed [15:0] mem [0:HALVES-1];
    int                 latency = 25, jitter = 8, reads = 0, worst = 0;
    bit                 bad = 0;
    longint             now = 0;
    typedef struct { int at; longint due; } read_t;
    read_t              q [$];
    logic               held = 0;
    logic [31:0]        held_adr;
    always @(posedge clk) begin : MEMORY
        read_t r;
        bit    answer;
        now = now + 1;
        if (held && (!arvalid || araddr != held_adr)) check(1, 0, "an address was taken back");
        held     <= arvalid && !arready;
        held_adr <= araddr;
        if (arvalid && arready) begin
            check(int'(araddr[2:0]), 0, "a read of whole words");
            check(int'(araddr < 2 * HALVES), 1, "a read inside the sounds");
            r.at = int'(araddr[16:3]) * 4; r.due = now + latency + $urandom_range(jitter);
            q.push_back(r); reads++;
            if (q.size() > worst) worst = q.size();
        end
        arready <= $urandom_range(3) != 0;
        answer = (q.size() > 0) && (q[0].due <= now);
        rvalid <= answer;                   // Written once a clock: Questa 2021.1 lost a 1 that came after a 0
        if (answer) begin
            r = q.pop_front();
            rresp  <= bad ? 2'b10 : 2'b00;
            for (int i = 0; i < 4; i++) rdata[16*i +: 16] <= mem[r.at + i];
        end
    end : MEMORY

    //-----------------------------------------------------------------------------------
    // The model
    //-----------------------------------------------------------------------------------
    typedef struct {
        int start, length, first, vl, vr, now_l, now_r;
        bit loop, quiet, on, leaving, key_on, key_off;
        longint pos, step;
    } voice_t;
    voice_t v [VOICES];
    int     rate = 64;

    function automatic int toward(input int a, input int b);
        if (a < b) return (b - a > rate) ? a + rate : b;
        return (a - b > rate) ? a - rate : b;
    endfunction

    function automatic longint floor_div(input longint a, input longint b);
        longint d;
        d = a / b;
        return (a % b != 0 && a < 0) ? d - 1 : d;
    endfunction

    function automatic void model(output int l, output int r);
        longint sl, sr, s, a, b, at, last;
        sl = 0; sr = 0;
        foreach (v[i]) begin
            if (v[i].key_on) begin
                v[i].on = 1; v[i].leaving = 0; v[i].pos = 0;
                v[i].now_l = v[i].quiet ? 0 : v[i].vl; v[i].now_r = v[i].quiet ? 0 : v[i].vr;
            end
            if (v[i].key_off) v[i].leaving = 1;
            v[i].key_on = 0; v[i].key_off = 0;
            if (!v[i].on) continue;
            at   = v[i].pos / 65536; last = longint'(v[i].length) - 1;
            a    = longint'(mem[v[i].start + int'(at)]);
            b    = (at < last) ? longint'(mem[v[i].start + int'(at) + 1]) : v[i].loop ? longint'(mem[v[i].start + v[i].first]) : 0;
            s    = floor_div(a * 65536 + (b - a) * (v[i].pos % 65536), 65536);
            sl  += s * longint'(v[i].now_l);
            sr  += s * longint'(v[i].now_r);
            v[i].now_l = toward(v[i].now_l, v[i].leaving ? 0 : v[i].vl);
            v[i].now_r = toward(v[i].now_r, v[i].leaving ? 0 : v[i].vr);
            v[i].pos += v[i].step;
            if (v[i].pos / 65536 > last) begin
                if (v[i].loop) v[i].pos -= longint'(v[i].length - v[i].first) * 65536;
                else v[i].on = 0;
            end
            if (v[i].leaving && v[i].now_l == 0 && v[i].now_r == 0) v[i].on = 0;
        end
        sl = floor_div(sl, 32768); sr = floor_div(sr, 32768);
        l = (sl > 32767) ? 32767 : (sl < -32768) ? -32768 : int'(sl);
        r = (sr > 32767) ? 32767 : (sr < -32768) ? -32768 : int'(sr);
    endfunction

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    task automatic apb(input bit we, input int adr, input int d, output int got, output bit err);
        @(posedge clk); psel <= 1; penable <= 0; pwrite <= we; paddr <= 12'(adr); pwdata <= d;
        @(posedge clk); penable <= 1;
        do @(posedge clk); while (!pready);
        got = prdata; err = pslverr;
        psel <= 0; penable <= 0;
    endtask
    task automatic put(input int adr, input int d);
        int g; bit e;
        apb(1, adr, d, g, e); check(int'(e), 0, "a write is taken");
    endtask
    task automatic get(input int adr, input int want, input string what);
        int g; bit e;
        apb(0, adr, 0, g, e); check(g, want, what); check(int'(e), 0, "a read is taken");
    endtask
    task automatic refused(input bit we, input int adr, input logic [3:0] strobe);
        int g; bit e;
        pstrb = strobe; apb(we, adr, -1, g, e); pstrb = 4'hF; check(int'(e), 1, "refused");
    endtask
    task automatic sound(input int n, input int start, input int length, input bit loop, input bit quiet, input int first, input int step, input int vl, input int vr);
        v[n].start = start; v[n].length = length; v[n].loop = loop; v[n].quiet = quiet; v[n].first = first;
        v[n].step = longint'(step); v[n].vl = vl; v[n].vr = vr;
        put('h100 + 32 * n, 2 * start); put('h104 + 32 * n, length); put('h108 + 32 * n, {loop, quiet, 6'd0, 24'(first)});
        put('h10C + 32 * n, step); put('h110 + 32 * n, {16'(vl), 16'(vr)});
    endtask
    task automatic volume(input int n, input int vl, input int vr);
        v[n].vl = vl; v[n].vr = vr; put('h110 + 32 * n, {16'(vl), 16'(vr)});
    endtask
    task automatic keys(input logic [15:0] on, input logic [15:0] off);
        foreach (v[i]) begin if (on[i]) begin v[i].key_on = 1; v[i].key_off = 0; end if (off[i]) v[i].key_off = 1; end
        if (on  != 0) put('h28, 32'(on));
        if (off != 0) put('h2C, 32'(off));
    endtask

    // The pair that a period works out goes out at its end. What the program writes counts from the
    // next period on; it writes only after the rounds, so the model knows which period that is.
    int  next_l = 0, next_r = 0, pairs = 0;
    task automatic period(input string what);
        do @(negedge clk); while (!valid);
        check(int'(left),  next_l, {what, ", left"});
        check(int'(right), next_r, {what, ", right"});
        model(next_l, next_r);
        pairs++;
        repeat (20) @(posedge clk);
        while (dut.r_state != 0) @(posedge clk);
    endtask
    task automatic periods(input int n, input string what);
        repeat (n) period(what);
    endtask

    //-----------------------------------------------------------------------------------
    // The test
    //-----------------------------------------------------------------------------------
    initial begin : TEST
        int rounds, seed, n, len, g, reads0, first;
        bit e;
        logic [15:0] playing;
        if (!$value$plusargs("ROUNDS=%d", rounds)) rounds = 6000;
        if (!$value$plusargs("SEED=%d", seed)) seed = 1;
        void'($urandom(seed));
        foreach (mem[i]) mem[i] = 16'($urandom);
        for (int i = 0; i < 64; i++) mem[i] = 16'(1000 * i - 32000);
        for (int i = 64; i < 128; i++) mem[i] = 16'sh7FFF;
        for (int i = 128; i < 192; i++) mem[i] = 16'sh8000;
        repeat (10) @(posedge clk);
        rst_n <= 1'b1;
        repeat (5) @(posedge clk);
        get('h000, "SMPL", "ID"); get('h004, (PERIOD << 16) | VOICES, "CAP"); get('h020, 0, "off at first"); get('h024, 64, "SLIDE");
        refused(0, 'h03C, 4'hF); refused(0, 'h00C, 4'hF); refused(1, 'h300, 4'hF); refused(1, 'h114, 4'hF); refused(1, 'h110, 4'h3);
        for (int i = 0; i < VOICES; i++) sound(i, 0, 64, 0, 0, 0, 65536, 0, 0);
        get('h2E4, 64, "LENGTH of the last voice"); get('h2EC, 65536, "STEP of the last voice");
        do @(negedge clk); while (!valid);
        put('h020, 1);
        do @(negedge clk); while (!valid);              // It begins to work here
        repeat (200) @(posedge clk);

        sound(0, 0, 64, 0, 0, 0, 65536, 'h8000, 'h4000); keys(1, 0);
        period("silence"); period("start");
        check(next_l, -31000, "the second sample as recorded"); check(next_r, -15500, "and half as loud");
        periods(70, "as recorded"); get('h030, 0, "it has ended");
        sound(1, 0, 64, 0, 0, 0, 32768, 'h8000, 'h8000); keys(2, 0); period("half pitch"); period("half pitch");
        check(next_l, -31500, "halfway between two samples"); periods(130, "half pitch");
        sound(2, 5, 37, 1, 1, 3, 65536 * 5 / 3, 'h8000, 'h2000); keys(4, 0); periods(700, "a loop that comes in slowly");
        volume(2, 'h1000, 'h9000); periods(500, "sliding volumes");
        get('h030, 4, "it plays"); keys(0, 4); periods(700, "key off"); get('h030, 0, "it has stopped");
        put('h024, 'h1000); rate = 'h1000;
        for (int i = 0; i < VOICES; i++) sound(i, 64, 60, 1, 0, 0, 65536, 'hFFFF, 'h8000);
        keys(16'hFFFF, 0); periods(3, "all too loud"); check(next_l, 32767, "limited above");
        for (int i = 0; i < VOICES; i++) sound(i, 128, 60, 1, 0, 0, 65536, 'hFFFF, 'hFFFF);
        keys(16'hFFFF, 0); periods(3, "all too loud"); check(next_r, -32768, "limited below");
        keys(0, 16'hFFFF); periods(20, "all off");
        sound(3, 300, 500, 1, 0, 0, 65536, 'h8000, 'h8000);
        keys(8, 8); periods(20, "on, then off"); get('h030, 0, "it has stopped");
        keys(0, 8); keys(8, 0); periods(20, "off, then on"); get('h030, 8, "it plays"); keys(0, 8); periods(20, "off");
        sound(4, 1000, 12, 0, 0, 0, 65536, 'h8000, 'h8000); keys(16, 0); periods(16, "a short sound");
        for (int i = 1000; i < 1012; i++) mem[i] = ~mem[i];
        keys(16, 0); periods(16, "the same place with another sound in it");
        get('h034, 0, "never late, no error");

        for (int k = 0; k < rounds; k++) begin          // Random
            if (k % 500 == 0) begin latency = (k % 1000 == 0) ? 25 : 120; jitter = (k % 1500 == 0) ? 8 : 60; rate = 1 << $urandom_range(15); put('h024, rate); end
            if ($urandom_range(3) == 0) begin
                n = $urandom_range(VOICES - 1); len = ($urandom_range(3) == 0) ? $urandom_range(400, 1) : $urandom_range(60, 17);
                first = $urandom_range(len > 17 ? len - 17 : 0);
                if (!v[n].on) begin
                    sound(n, $urandom_range(HALVES - 401), len, len > 17 ? 1'($urandom) : 1'b0, 1'($urandom), first,
                          ($urandom_range(3) == 0) ? $urandom_range('hFFFFF) : $urandom_range('h28000), $urandom_range('hFFFF), $urandom_range('hFFFF));
                    keys(16'd1 << n, 0);
                end
                else case ($urandom_range(3))
                    0: volume(n, $urandom_range('hFFFF), $urandom_range('hFFFF));
                    1: begin v[n].step = longint'($urandom_range('hFFFFF)); put('h10C + 32 * n, int'(v[n].step)); end
                    2: keys(0, 16'd1 << n);
                    default: keys(16'd1 << n, 0);
                endcase
            end
            period("random");
            if (k % 16 == 0) begin
                foreach (v[i]) playing[i] = v[i].on || v[i].key_on;
                get('h030, 32'(playing), "PLAYING");
            end
        end
        get('h034, 0, "never late, no error");
        get('h038, pairs + 2, "COUNT");
        n = worst;

        latency = 3000; jitter = 0;                     // Too slow, then an error, then all is well again
        for (int i = 0; i < VOICES; i++) sound(i, 200 + 1000 * i, 900, 1, 0, 0, 'hF0000, 'h1000, 'h1000);
        keys(16'hFFFF, 0);
        repeat (6 * PERIOD) @(posedge clk);
        apb(0, 'h034, 0, g, e); check(g, 1, "STATUS: late");
        latency = 25; repeat (3 * PERIOD) @(posedge clk);
        put('h034, 1); bad = 1; repeat (2 * PERIOD) @(posedge clk);
        bad = 0; get('h034, 2, "STATUS: an error"); repeat (200) @(posedge clk);
        put('h020, 0); repeat (2 * PERIOD) @(posedge clk); check(int'(left), 0, "off is silent");
        put('h034, 3); get('h034, 0, "STATUS cleared");
        reads0 = reads; repeat (2 * PERIOD) @(posedge clk); check(reads, reads0, "off reads nothing");

        if (failed == 0) $display("PASS: %0d checks, %0d pairs of samples, %0d reads, at most %0d on their way", checks, pairs, reads, n);
        else             $display("SIMULATION FAIL: %0d of %0d checks", failed, checks);
        $finish;
    end : TEST
endmodule : sample_engine_tb
`default_nettype wire
