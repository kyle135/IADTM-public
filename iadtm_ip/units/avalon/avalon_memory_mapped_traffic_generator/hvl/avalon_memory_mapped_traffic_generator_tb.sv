//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        avalon_memory_mapped_traffic_generator_tb.sv
// Module:      avalon_memory_mapped_traffic_generator_tb
// Description: Self-checking testbench for avalon_memory_mapped_traffic_generator and its
//              performance_counter.
//
// Part 1 - performance_counter (`pc_env`, five clock/epoch configurations run in
//   parallel: 100 MHz/100 MHz with the default 10000-cycle epoch, 500 MHz signal clock,
//   40 MHz signal clock slower than the timer, odd EPOCH_LIMIT = 7, minimum EPOCH_LIMIT = 2):
//   P1: Counters are zero in reset and until the first epoch completes.
//   P2: signal_count equals the events seen, every clock (scoreboard); wraps modulo 2**32.
//   P3: signal_average equals the events counted between epoch boundaries, every clock
//       (scoreboard fed by the counter's epoch tick).
//   P4: Epoch timing: first boundary after reset and every following one at
//       EPOCH_LIMIT timer clocks, within one signal clock of CDC jitter.
//   P5: Rates: one event per clock and one per four clocks give the expected average;
//       a quiet epoch gives zero.
//   P6: Reset mid-run clears both outputs at once and restarts the epoch timer.
//
// Part 2 - traffic generator with epochLimit = 500 at a 250 MHz Avalon clock, against a
//   memory slave that takes burst writes, queues burst read commands and returns their
//   beats after a set latency with random gaps, with random waitrequest. A protocol
//   monitor checks every clock: read and write never together; a command held off by
//   waitrequest does not change; burstcount 1..128 and a word-aligned address whenever
//   read or write is high; within a write burst, address and burstcount constant, data =
//   beat index (memory test: the word's address pattern), and no read; one read command per burst, and no command until all its
//   beats have returned.
//   T1: Reset: outputs idle and known, statistics zero.
//   T2: Every cfg_transaction value 0..7: 0 idle; 1 reads only; 2 writes only;
//       3 alternates write, read, write, read ...; 4 writes the test window, then reads
//       it; 5..7 reserved, no traffic.
//   T2b: cfg_transaction changed while enabled: the running burst completes, then the
//       new mode (read, write, idle) takes over.
//   T3: Write bursts for cfg_burst_count 1, 2, 3, 4, 8, 16, 127, 128, and 0 (taken as 1),
//       129 and 255 (taken as 128): burstcount, address, byteenable of every beat, beats
//       per burst, one burst every cfg_burst_count + 1 clocks.
//   T4: Write bursts with 50%, 60% and 80% waitrequest.
//   T5: Read bursts for cfg_burst_count 1, 2, 4, 8, 16, 127, 128, 0 and 200, read latency
//       1 to 7: one command per burst, burstcount beats returned, one burst every
//       cfg_burst_count + latency + 1 clocks.
//   T6: Read bursts with 20% to 80% waitrequest and up to 50% gaps between beats.
//   T9: Write/read traffic: every read beat returns the data that the write burst before
//       it stored (4 and 16 beats, with back-pressure and gaps).
//   T11: Memory test (cfg_transaction 4, a 256-word window = the slave memory): the whole
//       window is written (every word holds its address pattern when the first read
//       starts), read back, then written inverted and read back; bursts of 1, 3 (the
//       last clamped to the window), 16 and 128 beats with back-pressure and gaps;
//       avalon_sts_test_beats = 256 per pass and avalon_sts_test_errors = 0 on a good
//       memory; a stuck data bit gives exactly 256 errors over two passes, an aliased
//       address bit gives errors, one corrupted beat gives exactly 1; a new run clears
//       the counters.
//   T10: cfg_burst_count changed during bursts: each burst keeps the length it started with.
//   Statistics: counts equal accepted write beats and returned read beats every clock;
//       averages equal events per epoch; a write-only or read-only epoch gives a zero
//       average on the other counter; idle freezes the counts and clears the averages.
//   T7: Disable returns the generator to idle; disabled and re-enabled during a read
//       burst, the burst completes first.
//   T8: Reset mid-traffic clears the statistics and traffic resumes, also during a read burst.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

//---------------------------------------------------------------------------------------
// performance_counter environment
//---------------------------------------------------------------------------------------
module pc_env
#(  parameter integer ID          = 0,
    parameter integer EPOCH_LIMIT = 10000,
    parameter real    SIG_NS      = 10.0,
    parameter real    TMR_NS      = 10.0,
    parameter integer EPOCHS      = 3         // epochs per phase
)  (
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    reg  sig_clk = 1'b0;
    reg  tmr_clk = 1'b0;
    reg  rst     = 1'b1;
    reg  ev      = 1'b0;
    wire [31:0] cnt;
    wire [31:0] avg;

    always #(SIG_NS / 2.0) sig_clk = ~sig_clk;
    always #(TMR_NS / 2.0) tmr_clk = ~tmr_clk;

    performance_counter #(.EPOCH_LIMIT(EPOCH_LIMIT)) u_dut
    (   .signal_clk    ( sig_clk ),
        .signal_rst    ( rst     ),
        .signal_event  ( ev      ),
        .signal_count  ( cnt     ),
        .signal_average( avg     ),
        .timer_clk     ( tmr_clk ));

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] pc%0d: %s @%t", ID, lbl, $realtime);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Event source
    //-----------------------------------------------------------------------------------
    integer ev_mode = 0;       // 0 off, 1 every clock, 2 every 4th clock, 3 random, 4 N pulses
    integer ev_pct  = 30;
    integer ev_left = 0;
    integer ph4     = 0;

    always @(posedge sig_clk) begin : SOURCE
        ph4 = ph4 + 1;
        case (ev_mode)
            1:       ev <= 1'b1;
            2:       ev <= ((ph4 % 4) == 0);
            3:       ev <= ($urandom_range(0, 99) < ev_pct);
            4:       begin
                         if (ev_left > 0) begin ev <= 1'b1; ev_left = ev_left - 1; end
                         else             ev <= 1'b0;
                     end
            default: ev <= 1'b0;
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Scoreboard: exact count and per-epoch average, epoch timing
    //-----------------------------------------------------------------------------------
    reg  [31:0] exp_cnt = 32'd0;
    reg  [31:0] exp_avg = 32'd0;
    reg  [31:0] ep_ev   = 32'd0;
    integer     ticks, bad_cnt, bad_avg, bad_gap, bad_first;
    bit         have_tick;
    realtime    t_rel, last_tick_t, dt;

    always @(posedge sig_clk) begin : SCOREBOARD
        if (rst) begin
            exp_cnt   = 32'd0;
            exp_avg   = 32'd0;
            ep_ev     = 32'd0;
            have_tick = 1'b0;
        end else begin
            if (cnt !== exp_cnt) begin
                bad_cnt = bad_cnt + 1;
                if (bad_cnt < 4) $display("[FAIL] pc%0d: count %0d expected %0d @%t", ID, cnt, exp_cnt, $realtime);
            end
            if (avg !== exp_avg) begin
                bad_avg = bad_avg + 1;
                if (bad_avg < 4) $display("[FAIL] pc%0d: average %0d expected %0d @%t", ID, avg, exp_avg, $realtime);
            end
            exp_cnt = exp_cnt + {31'd0, ev};
            if (u_dut.w_epoch_tick === 1'b1) begin
                exp_avg = ep_ev + {31'd0, ev};
                ep_ev   = 32'd0;
                ticks   = ticks + 1;
                if (have_tick) begin
                    dt = $realtime - last_tick_t;
                    if (dt > EPOCH_LIMIT * TMR_NS + SIG_NS + 0.01 || dt < EPOCH_LIMIT * TMR_NS - SIG_NS - 0.01) begin
                        bad_gap = bad_gap + 1;
                        if (bad_gap < 4) $display("[FAIL] pc%0d: epoch gap %f ns expected %f ns @%t", ID, dt, EPOCH_LIMIT * TMR_NS, $realtime);
                    end
                end else begin
                    dt = $realtime - t_rel;
                    if (dt < EPOCH_LIMIT * TMR_NS || dt > (EPOCH_LIMIT + 4) * TMR_NS + 4.0 * SIG_NS) begin
                        bad_first = bad_first + 1;
                        $display("[FAIL] pc%0d: first epoch %f ns after reset, expected about %f ns @%t", ID, dt, EPOCH_LIMIT * TMR_NS, $realtime);
                    end
                end
                last_tick_t = $realtime;
                have_tick   = 1'b1;
            end else begin
                ep_ev = ep_ev + {31'd0, ev};
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    realtime epoch_ns;
    real     epoch_sig;
    integer  t0, g;

    task automatic after_tick();            // wait for an epoch boundary, plus two clocks
        begin
            t0 = ticks;
            g  = 0;
            while (ticks == t0 && g < 3 * (EPOCH_LIMIT * 2 + 100)) begin @(posedge sig_clk); g = g + 1; end
            check("epoch boundary arrives", ticks != t0);
            repeat (2) @(posedge sig_clk);
        end
    endtask

    task automatic release_reset();
        begin
            @(negedge sig_clk);
            rst   = 1'b0;
            t_rel = $realtime;
        end
    endtask

    initial begin : SUITE
        done = 1'b0;
        pass_count = 0;
        fail_count = 0;
        ticks = 0; bad_cnt = 0; bad_avg = 0; bad_gap = 0; bad_first = 0;
        have_tick = 1'b0;
        epoch_ns  = EPOCH_LIMIT * TMR_NS;
        epoch_sig = epoch_ns / SIG_NS;

        //-- P1: reset ---------------------------------------------------------------
        #(5 * SIG_NS);
        check("count is zero in reset",   cnt === 32'd0);
        check("average is zero in reset", avg === 32'd0);
        release_reset();
        #(2.5 * epoch_ns + 4 * TMR_NS + 4 * SIG_NS);
        check("count stays zero without events",   cnt === 32'd0);
        check("average stays zero without events", avg === 32'd0);
        check("epochs run after reset", ticks >= 2);

        //-- P5: rates -----------------------------------------------------------------
        ev_mode = 1;
        after_tick(); after_tick(); after_tick();
        check("one event per clock: average = clocks per epoch",
              (avg + 2.0 >= epoch_sig) && (avg <= epoch_sig + 2.0));
        ev_mode = 2;
        after_tick(); after_tick(); after_tick();
        check("one event per 4 clocks: average = a quarter of the clocks per epoch",
              (avg + 2.0 >= epoch_sig / 4.0) && (avg <= epoch_sig / 4.0 + 2.0));
        ev_mode = 0;
        after_tick(); after_tick(); after_tick();
        check("quiet epoch: average is zero", avg === 32'd0);
        check("count keeps its value when events stop", cnt === exp_cnt);

        //-- P2/P3: random events -------------------------------------------------------
        ev_mode = 3; ev_pct = 30;
        #(EPOCHS * epoch_ns);
        ev_pct = 90;
        #(EPOCHS * epoch_ns);
        ev_pct = 3;
        #(EPOCHS * epoch_ns);
        ev_mode = 0;
        after_tick(); after_tick();

        //-- P6: reset mid-run --------------------------------------------------------
        ev_mode = 3; ev_pct = 50;
        #(1.3 * epoch_ns);
        rst = 1'b1;
        #1;
        check("count cleared by reset",   cnt === 32'd0);
        check("average cleared by reset", avg === 32'd0);
        #(3 * SIG_NS);
        release_reset();
        t0 = ticks;
        #(2.5 * epoch_ns + 4 * TMR_NS + 4 * SIG_NS);
        check("epoch timer restarted after reset", ticks >= t0 + 2);

        //-- Wrap ---------------------------------------------------------------------
        ev_mode = 0;
        #(4 * SIG_NS);
        @(negedge sig_clk);
        force u_dut.r_count = 32'hFFFF_FFF0;
        #0.01;
        release u_dut.r_count;
        exp_cnt = 32'hFFFF_FFF0;
        ev_left = 40;
        ev_mode = 4;
        #(60 * SIG_NS);
        ev_mode = 0;
        #(4 * SIG_NS);
        check("count wraps modulo 2**32", cnt === 32'h0000_0018);

        //-- Totals -------------------------------------------------------------------
        check("signal_count matched the events every clock",       bad_cnt == 0);
        check("signal_average matched the epoch totals every clock", bad_avg == 0);
        check("epoch period within one signal clock",              bad_gap == 0);
        check("first epoch after reset on time",                   bad_first == 0);
        $display("pc%0d (EPOCH_LIMIT=%0d, signal %0.1f ns, timer %0.1f ns): %0d epochs, %0d PASS, %0d FAIL",
                 ID, EPOCH_LIMIT, SIG_NS, TMR_NS, ticks, pass_count, fail_count);
        done = 1'b1;
    end

endmodule : pc_env


//---------------------------------------------------------------------------------------
// Traffic generator test bench
//---------------------------------------------------------------------------------------
module avalon_memory_mapped_traffic_generator_tb;

    localparam integer DW        = 512;
    localparam integer AW        = 32;
    localparam integer MAX_BURST = 128;
    localparam integer BCW       = $clog2(MAX_BURST) + 1;   // burstcount width: 1..MAX_BURST
    localparam integer WORD_B    = DW / 8;                  // bytes per word
    localparam integer MEM_WORDS = 256;                     // slave memory, in words
    localparam integer EPOCH     = 500;           // epochLimit override (timer clocks)
    localparam real    AV_NS     = 4.0;           // Avalon clock period
    localparam real    TM_NS     = 10.0;          // timer clock period
    localparam real    EPOCH_AV  = EPOCH * TM_NS / AV_NS;   // Avalon clocks per epoch
    localparam [DW-1:0] SENTINEL = {(DW / 32) {32'hDEAD_BEEF}};   // slave memory before a write

    localparam [2:0] TXN_IDLE       = 3'd0;
    localparam [2:0] TXN_READ       = 3'd1;
    localparam [2:0] TXN_WRITE      = 3'd2;
    localparam [2:0] TXN_WRITE_READ = 3'd3;
    localparam [2:0] TXN_MEMORY     = 3'd4;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    reg                    clk_10ns   = 1'b0;
    reg                    avalon_clk = 1'b0;
    reg                    cfg_enable = 1'b0;
    reg  [2:0]             cfg_transaction = 3'd0;
    reg  [7:0]             cfg_burst_count = 8'd4;
    reg                    avalon_rst = 1'b1;
    reg                    avalon_mm_waitrequest   = 1'b0;
    reg  [DW-1:0]          avalon_mm_readdata      = '0;
    reg                    avalon_mm_readdatavalid = 1'b0;
    wire [BCW-1:0]         avalon_mm_burstcount;
    wire [DW-1:0]          avalon_mm_writedata;
    wire [AW-1:0]          avalon_mm_address;
    wire                   avalon_mm_write;
    wire                   avalon_mm_read;
    wire [(DW/8)-1:0]      avalon_mm_byteenable;
    wire                   avalon_mm_debugaccess;
    wire [31:0]            avalon_sts_reads_count;
    wire [31:0]            avalon_sts_reads_average;
    wire [31:0]            avalon_sts_writes_count;
    wire [31:0]            avalon_sts_writes_average;
    wire [31:0]            avalon_sts_test_beats;
    wire [31:0]            avalon_sts_test_errors;
    wire [31:0]            avalon_sts_test_passes;

    always #(TM_NS / 2.0) clk_10ns   = ~clk_10ns;
    always #(AV_NS / 2.0) avalon_clk = ~avalon_clk;

    avalon_memory_mapped_traffic_generator
    #(  .dataWidth     ( DW        ),
        .addressWidth  ( AW        ),
        .maxBurstCount ( MAX_BURST ),
        .epochLimit    ( EPOCH     ),
        .memoryTestBytes ( MEM_WORDS * WORD_B ))
    u_dut
    (   .clock_10ns                ( clk_10ns                ),
        .cfg_enable                ( cfg_enable              ),
        .cfg_transaction           ( cfg_transaction         ),
        .cfg_burst_count           ( cfg_burst_count         ),
        .avalon_clk                ( avalon_clk              ),
        .avalon_rst                ( avalon_rst              ),
        .avalon_mm_waitrequest     ( avalon_mm_waitrequest   ),
        .avalon_mm_readdata        ( avalon_mm_readdata      ),
        .avalon_mm_readdatavalid   ( avalon_mm_readdatavalid ),
        .avalon_mm_burstcount      ( avalon_mm_burstcount    ),
        .avalon_mm_writedata       ( avalon_mm_writedata     ),
        .avalon_mm_address         ( avalon_mm_address       ),
        .avalon_mm_write           ( avalon_mm_write         ),
        .avalon_mm_read            ( avalon_mm_read          ),
        .avalon_mm_byteenable      ( avalon_mm_byteenable    ),
        .avalon_mm_debugaccess     ( avalon_mm_debugaccess   ),
        .avalon_sts_reads_count    ( avalon_sts_reads_count  ),
        .avalon_sts_reads_average  ( avalon_sts_reads_average),
        .avalon_sts_writes_count   ( avalon_sts_writes_count ),
        .avalon_sts_writes_average ( avalon_sts_writes_average),
        .avalon_sts_test_beats     ( avalon_sts_test_beats   ),
        .avalon_sts_test_errors    ( avalon_sts_test_errors  ),
        .avalon_sts_test_passes    ( avalon_sts_test_passes  ));

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;
    string  cur_tag    = "init";
    bit     stim_done  = 1'b0;

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] %s: %s @%t", cur_tag, lbl, $realtime);
        end
    endtask

    // Data of write beat k: the beat index repeated across the word
    function automatic [DW-1:0] beat_pattern(input integer k);
        reg [BCW-1:0] b;
        begin
            b            = k;
            beat_pattern = {(DW / BCW) {b}};
        end
    endfunction

    // Memory-test data for word w: 32-bit lanes w ^ (lane x $01010101), inverted on odd passes
    function automatic [DW-1:0] test_word(input integer w, input bit inv);
        reg [DW-1:0] v;
        for (int k = 0; k < DW / 32; k++) v[k*32 +: 32] = 32'(w) ^ (32'h0101_0101 * k) ^ {32{inv}};
        return v;
    endfunction
    // Burst length the generator uses for a cfg_burst_count value
    function automatic integer eff_len(input integer bc);
        eff_len = (bc == 0) ? 1 : ((bc > MAX_BURST) ? MAX_BURST : bc);
    endfunction

    //-----------------------------------------------------------------------------------
    // Avalon slave: a memory with burst writes and burst reads.
    //   wait_pct  percentage of clocks with waitrequest high
    //   rd_lat    clocks from an accepted read command to its first beat (>= 1)
    //   gap_pct   percentage of clocks without a beat while read data is returning
    // The slave queues read commands and returns burstcount beats for each, in order.
    //-----------------------------------------------------------------------------------
    integer      wait_pct = 0;
    integer      rd_lat   = 1;
    integer      gap_pct  = 0;
    integer      fault_bit   = -1;        // >= 0: that read data bit always returns 0
    integer      fault_alias = 0;         // word-address bits the memory ignores (aliasing)
    integer      fault_beat  = -1;        // >= 0: invert the read beat after this many more
    reg [DW-1:0] mem [0:MEM_WORDS-1];
    integer      s_cyc     = 0;
    integer      s_wr_left = 0, s_wr_word = 0;        // write burst being stored
    integer      s_rd_left = 0, s_rd_word = 0;        // read burst being returned
    reg [AW-1:0] rq_addr [0:15];                      // accepted read commands
    integer      rq_len  [0:15];
    integer      rq_cyc  [0:15];
    integer      rq_wp = 0, rq_rp = 0;

    task automatic mem_fill();
        integer k;
        for (k = 0; k < MEM_WORDS; k = k + 1) mem[k] = SENTINEL;
    endtask

    always @(posedge avalon_clk or posedge avalon_rst) begin : SLAVE
        if (avalon_rst) begin
            s_wr_left = 0;
            s_rd_left = 0;
            rq_wp     = 0;
            rq_rp     = 0;
            avalon_mm_readdatavalid <= 1'b0;
            avalon_mm_waitrequest   <= 1'b0;
        end else begin
            s_cyc = s_cyc + 1;
            if (avalon_mm_write === 1'b1 && !avalon_mm_waitrequest) begin
                if (s_wr_left <= 0) begin
                    s_wr_left = avalon_mm_burstcount;
                    s_wr_word = avalon_mm_address / WORD_B;
                end
                mem[(s_wr_word & ~fault_alias) % MEM_WORDS] = avalon_mm_writedata;
                s_wr_word = s_wr_word + 1;
                s_wr_left = s_wr_left - 1;
            end
            if (avalon_mm_read === 1'b1 && !avalon_mm_waitrequest) begin
                rq_addr[rq_wp % 16] = avalon_mm_address;
                rq_len [rq_wp % 16] = avalon_mm_burstcount;
                rq_cyc [rq_wp % 16] = s_cyc;
                rq_wp = rq_wp + 1;
            end
            if (s_rd_left == 0 && rq_rp != rq_wp && s_cyc - rq_cyc[rq_rp % 16] >= rd_lat - 1) begin
                s_rd_left = rq_len[rq_rp % 16];
                s_rd_word = rq_addr[rq_rp % 16] / WORD_B;
                rq_rp     = rq_rp + 1;
            end
            if (s_rd_left > 0 && $urandom_range(0, 99) >= gap_pct) begin
                reg [DW-1:0] d;
                d = mem[(s_rd_word & ~fault_alias) % MEM_WORDS];
                if (fault_bit >= 0) d[fault_bit] = 1'b0;
                if (fault_beat == 0) d = ~d;
                if (fault_beat >= 0) fault_beat = fault_beat - 1;
                avalon_mm_readdatavalid <= 1'b1;
                avalon_mm_readdata      <= d;
                s_rd_word = s_rd_word + 1;
                s_rd_left = s_rd_left - 1;
            end else begin
                avalon_mm_readdatavalid <= 1'b0;
            end
            avalon_mm_waitrequest <= ($urandom_range(0, 99) < wait_pct);
        end
    end

    //-----------------------------------------------------------------------------------
    // Protocol monitor: Avalon-MM master rules and the generator's burst structure.
    // Burst and beat counts for the tests are kept here too, so they are updated in
    // the same process as the burst tracking.
    //-----------------------------------------------------------------------------------
    integer      viol_rw     = 0;     // read and write together
    integer      viol_hold   = 0;     // command changed while waitrequest was high
    integer      viol_bc     = 0;     // burstcount outside 1..MAX_BURST with read or write high
    integer      viol_align  = 0;     // address not word aligned
    integer      viol_wburst = 0;     // address or burstcount changed within a write burst, or a read during one
    integer      viol_wdata  = 0;     // write beat data is not the beat index
    integer      viol_rburst = 0;     // read or write while read beats were outstanding
    integer      viol_rdv    = 0;     // readdatavalid with no beat outstanding
    integer      viol_rdata  = 0;     // read beat differs from what the write burst stored
    integer      viol_debug  = 0;     // debugaccess high
    integer      m_wr_left = 0, m_wr_bc = 0, m_wr_beat = 0;
    reg [AW-1:0] m_wr_addr = '0;
    integer      m_rd_out  = 0, m_rd_beat = 0;
    integer      cnt_wr_bursts = 0, cnt_wr_beats = 0, cnt_rd_cmds = 0, cnt_rd_beats = 0;
    integer      rd_checked  = 0;     // read beats compared with the write pattern
    bit          rd_check_en = 1'b0;
    bit          shape_en    = 1'b0;  // check each beat and command against exp_bc
    integer      exp_bc      = 0;
    integer      shape_bad   = 0;
    reg                  p_cmd = 1'b0, p_read = 1'b0, p_write = 1'b0, p_wait = 1'b0;
    reg  [AW-1:0]        p_addr = '0;
    reg  [DW-1:0]        p_data = '0;
    reg  [BCW-1:0]       p_bc   = '0;
    reg  [(DW/8)-1:0]    p_be   = '0;

    function automatic integer viol_total();
        viol_total = viol_rw + viol_hold + viol_bc + viol_align + viol_wburst + viol_wdata +
                     viol_rburst + viol_rdv + viol_rdata + viol_debug;
    endfunction

    always @(posedge avalon_clk or posedge avalon_rst) begin : PROTOCOL
        if (avalon_rst) begin
            m_wr_left = 0;
            m_rd_out  = 0;
            m_rd_beat = 0;
            p_cmd     = 1'b0;
        end else begin
            if (avalon_mm_read === 1'b1 && avalon_mm_write === 1'b1) viol_rw = viol_rw + 1;
            if (avalon_mm_debugaccess !== 1'b0)                      viol_debug = viol_debug + 1;
            // A command held off by waitrequest must not change
            if (p_cmd && p_wait) begin
                if (avalon_mm_read !== p_read || avalon_mm_write !== p_write || avalon_mm_address !== p_addr ||
                    avalon_mm_burstcount !== p_bc || avalon_mm_byteenable !== p_be ||
                    (p_write && avalon_mm_writedata !== p_data))
                    viol_hold = viol_hold + 1;
            end
            if (avalon_mm_read === 1'b1 || avalon_mm_write === 1'b1) begin
                if (avalon_mm_burstcount < 1 || avalon_mm_burstcount > MAX_BURST) viol_bc = viol_bc + 1;
                if (avalon_mm_address % WORD_B != 0)                               viol_align = viol_align + 1;
                if (m_rd_out > 0)                                                  viol_rburst = viol_rburst + 1;
            end
            if (avalon_mm_read === 1'b1 && m_wr_left > 0) viol_wburst = viol_wburst + 1;
            // Write beats: address and burstcount constant within the burst, data = beat index
            if (avalon_mm_write === 1'b1 && !avalon_mm_waitrequest) begin
                if (m_wr_left <= 0) begin
                    m_wr_left     = (avalon_mm_burstcount > 0) ? avalon_mm_burstcount : 1;
                    m_wr_bc       = avalon_mm_burstcount;
                    m_wr_addr     = avalon_mm_address;
                    m_wr_beat     = 0;
                    cnt_wr_bursts = cnt_wr_bursts + 1;
                end else if (avalon_mm_address !== m_wr_addr || avalon_mm_burstcount !== m_wr_bc) begin
                    viol_wburst = viol_wburst + 1;
                end
                if (avalon_mm_writedata !== beat_pattern(m_wr_beat) &&
                    avalon_mm_writedata !== test_word(m_wr_addr / WORD_B + m_wr_beat, 1'b0) &&
                    avalon_mm_writedata !== test_word(m_wr_addr / WORD_B + m_wr_beat, 1'b1)) viol_wdata = viol_wdata + 1;
                if (shape_en && (avalon_mm_burstcount !== exp_bc || avalon_mm_address !== '0 ||
                                 avalon_mm_byteenable !== {(DW/8){1'b1}}))
                    shape_bad = shape_bad + 1;
                m_wr_beat    = m_wr_beat + 1;
                m_wr_left    = m_wr_left - 1;
                cnt_wr_beats = cnt_wr_beats + 1;
            end
            // Read beats belong to the command before; one command per burst
            if (avalon_mm_readdatavalid === 1'b1) begin
                if (m_rd_out == 0) begin
                    viol_rdv = viol_rdv + 1;
                end else begin
                    if (rd_check_en) begin
                        if (avalon_mm_readdata !== beat_pattern(m_rd_beat)) viol_rdata = viol_rdata + 1;
                        rd_checked = rd_checked + 1;
                    end
                    m_rd_beat    = m_rd_beat + 1;
                    m_rd_out     = m_rd_out - 1;
                    cnt_rd_beats = cnt_rd_beats + 1;
                end
            end
            if (avalon_mm_read === 1'b1 && !avalon_mm_waitrequest) begin
                if (shape_en && (avalon_mm_burstcount !== exp_bc || avalon_mm_address !== '0 ||
                                 avalon_mm_byteenable !== {(DW/8){1'b1}} || avalon_mm_write !== 1'b0))
                    shape_bad = shape_bad + 1;
                m_rd_out    = m_rd_out + avalon_mm_burstcount;
                m_rd_beat   = 0;
                cnt_rd_cmds = cnt_rd_cmds + 1;
            end
            p_cmd   = (avalon_mm_read === 1'b1 || avalon_mm_write === 1'b1);
            p_read  = avalon_mm_read;
            p_write = avalon_mm_write;
            p_wait  = avalon_mm_waitrequest;
            p_addr  = avalon_mm_address;
            p_data  = avalon_mm_writedata;
            p_bc    = avalon_mm_burstcount;
            p_be    = avalon_mm_byteenable;
        end
    end

    //-----------------------------------------------------------------------------------
    // Statistics scoreboard: a read event is a returned beat, a write event an accepted beat
    //-----------------------------------------------------------------------------------
    integer     rd_ev = 0;               // returned read beats
    integer     wr_ev = 0;               // accepted write beats
    integer     bad_rdcnt = 0, bad_wrcnt = 0, bad_rdavg = 0, bad_wravg = 0;
    integer     rd_ticks = 0, wr_ticks = 0;
    reg  [31:0] rd_ep = 32'd0, wr_ep = 32'd0, exp_rdavg = 32'd0, exp_wravg = 32'd0;
    reg  [31:0] rd_total = 32'd0, wr_total = 32'd0;
    bit         rd_hit, wr_hit;

    always @(posedge avalon_clk or posedge avalon_rst) begin : STATS_SB
        if (avalon_rst) begin
            rd_total = 32'd0; wr_total = 32'd0;
            rd_ep = 32'd0; wr_ep = 32'd0; exp_rdavg = 32'd0; exp_wravg = 32'd0;
        end else begin
            // Compare first: the DUT outputs reflect events up to the previous clock
            if (avalon_sts_reads_count    !== rd_total)   bad_rdcnt = bad_rdcnt + 1;
            if (avalon_sts_writes_count   !== wr_total)   bad_wrcnt = bad_wrcnt + 1;
            if (avalon_sts_reads_average  !== exp_rdavg)  bad_rdavg = bad_rdavg + 1;
            if (avalon_sts_writes_average !== exp_wravg)  bad_wravg = bad_wravg + 1;
            rd_hit = (avalon_mm_readdatavalid === 1'b1);
            wr_hit = (avalon_mm_write === 1'b1 && !avalon_mm_waitrequest);
            if (rd_hit) begin
                rd_ev    = rd_ev + 1;
                rd_total = rd_total + 32'd1;
            end
            if (wr_hit) begin
                wr_ev    = wr_ev + 1;
                wr_total = wr_total + 32'd1;
            end
            // Epoch averages, boundaries taken from the counters
            if (u_dut.performance_counter_reads.w_epoch_tick === 1'b1) begin
                exp_rdavg = rd_ep + (rd_hit ? 32'd1 : 32'd0);
                rd_ep     = 32'd0;
                rd_ticks  = rd_ticks + 1;
            end else if (rd_hit) begin
                rd_ep = rd_ep + 32'd1;
            end
            if (u_dut.performance_counter_writes.w_epoch_tick === 1'b1) begin
                exp_wravg = wr_ep + (wr_hit ? 32'd1 : 32'd0);
                wr_ep     = 32'd0;
                wr_ticks  = wr_ticks + 1;
            end else if (wr_hit) begin
                wr_ep = wr_ep + 32'd1;
            end
        end
    end

    // Transaction phases: a read or write run, separated by idle clocks or a change of type
    reg  [1:0]  rec_seq [0:31];
    integer     rec_n    = 0;
    reg  [1:0]  rec_prev = 2'd0;
    bit         rec_en   = 1'b0;

    always @(posedge avalon_clk) begin : PHASE
        reg [1:0] cur;
        cur = (avalon_mm_write === 1'b1) ? 2'd2 : ((avalon_mm_read === 1'b1) ? 2'd1 : 2'd0);
        if (rec_en && cur != 2'd0 && cur != rec_prev) begin
            if (rec_n < 32) rec_seq[rec_n] = cur;
            rec_n = rec_n + 1;
        end
        rec_prev = cur;
    end

    //-----------------------------------------------------------------------------------
    // Stimulus helpers (configuration changes on a clock edge through NBAs)
    //-----------------------------------------------------------------------------------
    task automatic gen_start(input [2:0] v, input [7:0] bc);
        begin
            @(posedge avalon_clk);
            cfg_transaction <= v;
            cfg_burst_count <= bc;
            cfg_enable      <= 1'b1;
        end
    endtask

    // Disable and wait until no command is presented and no read beat is outstanding
    task automatic gen_stop();
        integer q, g;
        begin
            @(posedge avalon_clk);
            cfg_enable <= 1'b0;
            q = 0;
            g = 0;
            while (q < 8 && g < 5000) begin
                @(posedge avalon_clk);
                if (avalon_mm_read === 1'b1 || avalon_mm_write === 1'b1 || m_rd_out != 0) q = 0;
                else                                                                      q = q + 1;
                g = g + 1;
            end
            check("generator idle after disable", q >= 8);
        end
    endtask

    task automatic idle_outputs_ok(input string lbl);
        begin
            check($sformatf("%s: read low", lbl),        avalon_mm_read  === 1'b0);
            check($sformatf("%s: write low", lbl),       avalon_mm_write === 1'b0);
            check($sformatf("%s: address zero", lbl),    avalon_mm_address === '0);
            check($sformatf("%s: burstcount zero", lbl), avalon_mm_burstcount === '0);
            check($sformatf("%s: byteenable zero", lbl), avalon_mm_byteenable === '0);
            check($sformatf("%s: writedata zero", lbl),  avalon_mm_writedata === '0);
        end
    endtask

    task automatic wait_epochs(input integer n);
        begin
            repeat (n) begin
                @(posedge avalon_clk);
                repeat (EPOCH_AV) @(posedge avalon_clk);
            end
        end
    endtask

    // Wait for the next write-statistics epoch boundary, plus two clocks
    task automatic after_wr_tick();
        integer t0, g;
        begin
            t0 = wr_ticks;
            g  = 0;
            while (wr_ticks == t0 && g < 4000) begin @(posedge avalon_clk); g = g + 1; end
            check("epoch boundary arrives", wr_ticks != t0);
            repeat (3) @(posedge avalon_clk);
        end
    endtask

    // Wait for the next read-statistics epoch boundary, plus two clocks
    task automatic after_rd_tick();
        integer t0, g;
        begin
            t0 = rd_ticks;
            g  = 0;
            while (rd_ticks == t0 && g < 4000) begin @(posedge avalon_clk); g = g + 1; end
            check("epoch boundary arrives", rd_ticks != t0);
            repeat (3) @(posedge avalon_clk);
        end
    endtask

    // Clocks for a few bursts of `period` clocks when `stall` percent of clocks are lost
    function automatic integer window(input integer bursts, input integer period, input integer stall);
        window = (bursts * period * 100) / (100 - stall) + 40;
    endfunction

    task automatic encoding_test(input [2:0] v);
        integer d_rd, d_wr, rd0, wr0, i;
        bit     alt_ok, same_w, same_r;
        begin
            cur_tag = $sformatf("T2 cfg_transaction=%0d", v);
            rec_n = 0; rec_prev = 2'd0; rec_en = 1'b1;
            rd0 = rd_ev; wr0 = wr_ev;
            gen_start(v, 8'd4);
            repeat (400) @(posedge avalon_clk);
            rec_en = 1'b0;
            d_rd = rd_ev - rd0;
            d_wr = wr_ev - wr0;
            alt_ok = (rec_n >= 4);
            same_w = (rec_n >= 3);
            same_r = (rec_n >= 3);
            for (i = 0; i < 32 && i < rec_n; i = i + 1) begin
                if (rec_seq[i] != ((i % 2 == 0) ? 2'd2 : 2'd1)) alt_ok = 1'b0;
                if (rec_seq[i] != 2'd2) same_w = 1'b0;
                if (rec_seq[i] != 2'd1) same_r = 1'b0;
            end
            case (v)
                TXN_READ: begin
                    check("reads issued", d_rd > 0);
                    check("no writes", d_wr == 0);
                    check("only read bursts", same_r);
                end
                TXN_WRITE: begin
                    check("writes issued", d_wr > 0);
                    check("no reads", d_rd == 0);
                    check("only write bursts", same_w);
                end
                TXN_WRITE_READ: begin
                    check("writes and reads issued", d_wr > 0 && d_rd > 0);
                    check("alternates write, read, write, read", alt_ok);
                end
                TXN_MEMORY: begin
                    bit seen_rd = 1'b0, wr_after_rd = 1'b0;
                    for (i = 0; i < 32 && i < rec_n; i = i + 1) begin
                        if (rec_seq[i] == 2'd1) seen_rd = 1'b1;
                        if (rec_seq[i] == 2'd2 && seen_rd) wr_after_rd = 1'b1;
                    end
                    check("writes and reads issued", d_wr > 0 && d_rd > 0);
                    check("writes the whole window before the first read", !wr_after_rd && d_wr >= MEM_WORDS);
                end
                default: begin
                    check("no reads", d_rd == 0);
                    check("no writes", d_wr == 0);
                    check("no transaction phases", rec_n == 0);
                end
            endcase
            gen_stop();
        end
    endtask

    // Write bursts with cfg_burst_count = bc and pct % waitrequest
    task automatic write_shape_test(input [7:0] bc, input integer pct);
        integer len, win, per, b0, n0, v0, bursts, beats;
        begin
            len = eff_len(bc);
            per = len + 1;                          // beats plus the idle clock
            cur_tag = $sformatf("T%0d write burst bc=%0d wait=%0d%%", (pct == 0) ? 3 : 4, bc, pct);
            wait_pct = pct;
            exp_bc   = len;
            win      = (pct == 0) ? 4 * per + 8 : window(5, per, pct);
            v0 = viol_total(); b0 = cnt_wr_bursts; n0 = cnt_wr_beats;
            shape_bad = 0; shape_en = 1'b1;
            gen_start(TXN_WRITE, bc);
            repeat (win) @(posedge avalon_clk);
            shape_en = 1'b0;
            bursts = cnt_wr_bursts - b0;
            beats  = cnt_wr_beats  - n0;
            check("several bursts issued", bursts >= 3);
            check($sformatf("burstcount = %0d, address 0, byteenable all ones on every beat", len), shape_bad == 0);
            check("burstcount beats per burst, address and burstcount constant, data = beat index",
                  viol_total() == v0 && beats >= (bursts - 1) * len && beats <= bursts * len);
            if (pct == 0)
                check($sformatf("one burst every %0d clocks", per), bursts >= win / per - 1 && bursts <= win / per + 1);
            gen_stop();
            wait_pct = 0;
        end
    endtask

    // Read bursts with cfg_burst_count = bc, read latency lat, pct % waitrequest, gap % beat gaps
    task automatic read_shape_test(input [7:0] bc, input integer lat, input integer pct, input integer gap);
        integer len, win, per, c0, n0, v0, cmds_win, cmds, beats;
        begin
            len = eff_len(bc);
            per = len + lat + 1;                    // command, latency, beats, idle clock
            cur_tag = $sformatf("T%0d read burst bc=%0d latency=%0d wait=%0d%% gap=%0d%%",
                                (pct == 0 && gap == 0) ? 5 : 6, bc, lat, pct, gap);
            wait_pct = pct;
            rd_lat   = lat;
            gap_pct  = gap;
            exp_bc   = len;
            win      = (pct == 0 && gap == 0) ? 4 * per + 8 : window(5, per, (pct > gap) ? pct : gap);
            v0 = viol_total(); c0 = cnt_rd_cmds; n0 = cnt_rd_beats;
            shape_bad = 0; shape_en = 1'b1;
            gen_start(TXN_READ, bc);
            repeat (win) @(posedge avalon_clk);
            cmds_win = cnt_rd_cmds - c0;
            gen_stop();
            shape_en = 1'b0;
            cmds  = cnt_rd_cmds  - c0;
            beats = cnt_rd_beats - n0;
            check("several bursts issued", cmds_win >= 3);
            check($sformatf("one command per burst: burstcount = %0d, address 0, byteenable all ones", len), shape_bad == 0);
            check("every command returned burstcount beats before the next command",
                  viol_total() == v0 && beats == cmds * len);
            if (pct == 0 && gap == 0)
                check($sformatf("one burst every %0d clocks", per), cmds_win >= win / per - 1 && cmds_win <= win / per + 1);
            wait_pct = 0;
            rd_lat   = 1;
            gap_pct  = 0;
        end
    endtask

    // Write/read traffic: every read beat must return what the write burst before it stored
    task automatic read_data_test(input [2:0] v, input [7:0] bc, input integer lat, input integer pct, input integer gap);
        integer len, win, n0, r0, v0;
        begin
            len = eff_len(bc);
            cur_tag = $sformatf("T9 read data mode=%0d bc=%0d latency=%0d wait=%0d%% gap=%0d%%", v, bc, lat, pct, gap);
            mem_fill();
            wait_pct = pct;
            rd_lat   = lat;
            gap_pct  = gap;
            win      = window(5, 2 * len + lat + 3, (pct > gap) ? pct : gap);
            v0 = viol_total(); r0 = viol_rdata; n0 = rd_checked;
            rd_check_en = 1'b1;
            gen_start(v, bc);
            repeat (win) @(posedge avalon_clk);
            gen_stop();
            rd_check_en = 1'b0;
            check("read beats compared", rd_checked - n0 >= 3 * len);
            check("every read beat returns the data its write burst stored", viol_rdata == r0);
            check("protocol", viol_total() == v0);
            wait_pct = 0;
            rd_lat   = 1;
            gap_pct  = 0;
        end
    endtask

    // Memory test for two passes. exp_err: 0 none, -1 some, else exactly that many.
    task automatic memory_test(input string what, input [7:0] bc, input integer lat, input integer pct,
                               input integer gap, input integer fbit, input integer falias,
                               input integer fbeat, input integer exp_err);
        integer v0, c0, g, bad;
        begin
            cur_tag = $sformatf("T11 memory test, %s, bc=%0d latency=%0d wait=%0d%% gap=%0d%%", what, bc, lat, pct, gap);
            mem_fill();
            wait_pct = pct; rd_lat = lat; gap_pct = gap;
            fault_bit = fbit; fault_alias = falias; fault_beat = fbeat;
            v0 = viol_total();
            c0 = cnt_rd_cmds;
            gen_start(TXN_MEMORY, bc);
            repeat (3) @(posedge avalon_clk);
            check("a new run clears the test counters", avalon_sts_test_beats === 0 && avalon_sts_test_errors === 0 &&
                                                         avalon_sts_test_passes === 0);
            // pass 0: the window is written before the first read command
            g = 0; while (cnt_rd_cmds == c0 && g < 100000) begin @(posedge avalon_clk); g++; end
            if (falias == 0) begin
                bad = 0;
                for (int w = 0; w < MEM_WORDS; w++) if (mem[w] !== test_word(w, 1'b0)) bad++;
                check($sformatf("pass 0 wrote every word's pattern before reading (%0d words wrong)", bad), bad == 0);
            end
            // pass 1: inverted data
            g = 0; while (avalon_sts_test_passes < 1 && g < 200000) begin @(posedge avalon_clk); g++; end
            check($sformatf("pass 0 read back %0d beats", avalon_sts_test_beats), avalon_sts_test_beats == MEM_WORDS);
            c0 = cnt_rd_cmds;
            g = 0; while (cnt_rd_cmds == c0 && g < 100000) begin @(posedge avalon_clk); g++; end
            if (falias == 0) begin
                bad = 0;
                for (int w = 0; w < MEM_WORDS; w++) if (mem[w] !== test_word(w, 1'b1)) bad++;
                check($sformatf("pass 1 wrote the inverted patterns (%0d words wrong)", bad), bad == 0);
            end
            g = 0; while (avalon_sts_test_passes < 2 && g < 200000) begin @(posedge avalon_clk); g++; end
            check($sformatf("two passes, %0d beats compared", avalon_sts_test_beats),
                  avalon_sts_test_passes == 2 && avalon_sts_test_beats == 2 * MEM_WORDS);
            if (exp_err < 0) check($sformatf("errors reported (%0d)", avalon_sts_test_errors), avalon_sts_test_errors > 0);
            else check($sformatf("%0d errors reported, expected %0d", avalon_sts_test_errors, exp_err),
                       avalon_sts_test_errors == exp_err);
            gen_stop();
            check("protocol", viol_total() == v0);
            fault_bit = -1; fault_alias = 0; fault_beat = -1;
            wait_pct = 0; rd_lat = 1; gap_pct = 0;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    integer sv_rdc, sv_wrc, i, v0, c0, n0;
    integer rd_first, wr_first;

    initial begin : STIMULUS
        $timeformat(-9, 3, " ns", 12);
        mem_fill();

        //-- T1: reset ------------------------------------------------------------------
        cur_tag = "T1 reset";
        avalon_rst = 1'b1;
        repeat (6) @(posedge avalon_clk);
        idle_outputs_ok("in reset");
        check("statistics zero in reset", avalon_sts_reads_count === 0 && avalon_sts_writes_count === 0 &&
                                          avalon_sts_reads_average === 0 && avalon_sts_writes_average === 0);
        @(negedge avalon_clk);
        avalon_rst = 1'b0;
        repeat (10) @(posedge avalon_clk);
        idle_outputs_ok("idle");
        check("no X on the Avalon outputs", (^{avalon_mm_read, avalon_mm_write, avalon_mm_address,
                                                 avalon_mm_burstcount, avalon_mm_byteenable}) !== 1'bx);
        check("debugaccess low", avalon_mm_debugaccess === 1'b0);

        //-- T2: every cfg_transaction value ------------------------------------------
        for (i = 0; i < 8; i = i + 1) encoding_test(i[2:0]);

        //-- T2b: change cfg_transaction while enabled ------------------------------------
        cur_tag = "T2b change while enabled";
        gen_start(TXN_READ, 8'd4);
        repeat (100) @(posedge avalon_clk);
        @(posedge avalon_clk);
        cfg_transaction <= TXN_WRITE;
        repeat (30) @(posedge avalon_clk);          // the running burst completes
        rd_first = rd_ev; wr_first = wr_ev;
        repeat (200) @(posedge avalon_clk);
        check("writes after switching to write", wr_ev > wr_first);
        check("no reads after switching to write", rd_ev == rd_first);
        @(posedge avalon_clk);
        cfg_transaction <= TXN_IDLE;
        repeat (30) @(posedge avalon_clk);
        rd_first = rd_ev; wr_first = wr_ev;
        repeat (100) @(posedge avalon_clk);
        check("no traffic after switching to 0", rd_ev == rd_first && wr_ev == wr_first);
        @(posedge avalon_clk);
        cfg_transaction <= TXN_READ;
        repeat (100) @(posedge avalon_clk);
        check("reads after switching back to read", rd_ev > rd_first);
        check("no writes after switching back to read", wr_ev == wr_first);
        gen_stop();

        //-- T3 / T4: write burst shape, cfg_burst_count limits, back-pressure ------------
        write_shape_test(8'd1,   0);
        write_shape_test(8'd2,   0);
        write_shape_test(8'd3,   0);
        write_shape_test(8'd4,   0);
        write_shape_test(8'd8,   0);
        write_shape_test(8'd16,  0);
        write_shape_test(8'd127, 0);
        write_shape_test(8'd128, 0);
        write_shape_test(8'd0,   0);                // taken as 1
        write_shape_test(8'd129, 0);                // taken as 128
        write_shape_test(8'd255, 0);                // taken as 128
        write_shape_test(8'd4,   50);
        write_shape_test(8'd8,   50);
        write_shape_test(8'd3,   80);
        write_shape_test(8'd1,   60);
        write_shape_test(8'd128, 50);

        //-- T5 / T6: read burst shape, latency, back-pressure, beat gaps ---------------
        read_shape_test(8'd1,   1, 0, 0);
        read_shape_test(8'd2,   1, 0, 0);
        read_shape_test(8'd4,   1, 0, 0);
        read_shape_test(8'd8,   3, 0, 0);
        read_shape_test(8'd16,  7, 0, 0);
        read_shape_test(8'd127, 2, 0, 0);
        read_shape_test(8'd128, 1, 0, 0);
        read_shape_test(8'd0,   1, 0, 0);           // taken as 1
        read_shape_test(8'd200, 1, 0, 0);           // taken as 128
        read_shape_test(8'd4,   1, 50, 0);
        read_shape_test(8'd8,   4, 50, 30);
        read_shape_test(8'd3,   2, 80, 50);
        read_shape_test(8'd1,   3, 60, 0);
        read_shape_test(8'd128, 5, 30, 30);
        read_shape_test(8'd255, 2, 20, 20);         // taken as 128

        //-- T9: read data after write --------------------------------------------------
        read_data_test(TXN_WRITE_READ, 8'd4,   1, 0,  0);
        read_data_test(TXN_WRITE_READ, 8'd16,  3, 40, 30);

        //-- T11: memory test ----------------------------------------------------------
        memory_test("good memory",          8'd16,  3, 20, 20, -1, 0,  -1, 0);
        memory_test("good memory",          8'd128, 5, 30, 30, -1, 0,  -1, 0);
        memory_test("good memory",          8'd3,   2, 0,  0,  -1, 0,  -1, 0);
        memory_test("good memory",          8'd1,   1, 40, 0,  -1, 0,  -1, 0);
        memory_test("stuck data bit 77",    8'd16,  2, 10, 10, 77, 0,  -1, MEM_WORDS);
        memory_test("address bit 4 aliased",8'd16,  2, 10, 10, -1, 16, -1, -1);
        memory_test("one corrupted beat",   8'd8,   2, 0,  0,  -1, 0, 300,  1);

        //-- T10: cfg_burst_count changed during a burst ---------------------------------
        cur_tag = "T10 cfg_burst_count changed during a burst";
        v0 = viol_total(); c0 = cnt_rd_cmds; n0 = cnt_wr_bursts;
        wait_pct = 30;
        gap_pct  = 20;
        rd_lat   = 2;
        gen_start(TXN_WRITE_READ, 8'd16);
        for (i = 0; i < 1500; i = i + 1) begin      // a new value every clock
            @(posedge avalon_clk);
            cfg_burst_count <= $urandom_range(1, 24);
        end
        gen_stop();
        wait_pct = 0;
        gap_pct  = 0;
        rd_lat   = 1;
        check("write and read bursts issued", cnt_rd_cmds - c0 >= 20 && cnt_wr_bursts - n0 >= 20);
        check("bursts keep the burstcount they started with", viol_total() == v0);
        idle_outputs_ok("idle afterwards");

        //-- T6: statistics ------------------------------------------------------------
        cur_tag = "T6 statistics";
        gen_start(TXN_WRITE, 8'd8);
        wait_epochs(3);
        after_wr_tick();
        check("write average is non-zero in steady traffic", avalon_sts_writes_average != 0);
        check("write average below one event per clock", avalon_sts_writes_average <= EPOCH_AV + 2.0);
        check("write average at least half the clock count", avalon_sts_writes_average >= EPOCH_AV / 2.0);
        check("read average is zero in a write-only epoch", avalon_sts_reads_average == 0);
        gen_stop();
        gen_start(TXN_READ, 8'd8);
        wait_epochs(3);
        after_rd_tick();
        check("read average counts beats: at least half the clock count", avalon_sts_reads_average >= EPOCH_AV / 2.0);
        check("read average below one event per clock", avalon_sts_reads_average <= EPOCH_AV + 2.0);
        check("write average is zero in a read-only epoch", avalon_sts_writes_average == 0);
        gen_stop();
        wait_epochs(3);
        sv_rdc = avalon_sts_reads_count;
        sv_wrc = avalon_sts_writes_count;
        wait_epochs(2);
        check("counts frozen while idle", avalon_sts_reads_count == sv_rdc && avalon_sts_writes_count == sv_wrc);
        check("averages clear after a quiet epoch", avalon_sts_reads_average == 0 && avalon_sts_writes_average == 0);
        gen_start(TXN_WRITE_READ, 8'd4);
        wait_epochs(4);
        check("read average non-zero with write/read traffic", avalon_sts_reads_average != 0);
        check("write average non-zero with write/read traffic", avalon_sts_writes_average != 0);
        gen_stop();
        check("counts increased", avalon_sts_reads_count > sv_rdc && avalon_sts_writes_count > sv_wrc);

        //-- Waitrequest and beat gaps: statistics count accepted and returned beats only --
        cur_tag = "T6 statistics with waitrequest";
        wait_pct = 60;
        gap_pct  = 40;
        rd_lat   = 3;
        gen_start(TXN_WRITE_READ, 8'd8);
        wait_epochs(3);
        gen_stop();
        wait_pct = 0;
        gap_pct  = 0;
        rd_lat   = 1;

        //-- T7: disable ---------------------------------------------------------------
        cur_tag = "T7 disable";
        gen_start(TXN_WRITE_READ, 8'd4);
        repeat (50) @(posedge avalon_clk);
        gen_stop();
        idle_outputs_ok("after disable");
        repeat (100) @(posedge avalon_clk);
        idle_outputs_ok("stays idle");
        // Disable and re-enable while a read burst is returning: the burst completes first
        cur_tag = "T7 disable during a read burst";
        v0 = viol_total(); c0 = cnt_rd_cmds; n0 = cnt_rd_beats;
        rd_lat = 6;
        gen_start(TXN_READ, 8'd16);
        for (i = 0; i < 6; i = i + 1) begin
            while (avalon_mm_read !== 1'b1 || avalon_mm_waitrequest !== 1'b0) @(posedge avalon_clk);
            @(posedge avalon_clk);
            cfg_enable <= 1'b0;
            repeat (i + 1) @(posedge avalon_clk);
            cfg_enable <= 1'b1;
        end
        gen_stop();
        rd_lat = 1;
        check("no command until the burst has returned", viol_total() == v0);
        check("every command returned 16 beats", cnt_rd_beats - n0 == (cnt_rd_cmds - c0) * 16);
        idle_outputs_ok("after disable during a read burst");

        //-- T8: reset mid-traffic -------------------------------------------------------
        cur_tag = "T8 reset mid-traffic";
        wr_first = wr_ev;
        gen_start(TXN_WRITE, 8'd4);
        wait_epochs(2);
        check("traffic before reset", wr_ev > wr_first);
        #1;
        avalon_rst = 1'b1;
        #1;
        check("statistics cleared by reset", avalon_sts_reads_count === 0 && avalon_sts_writes_count === 0 &&
                                              avalon_sts_reads_average === 0 && avalon_sts_writes_average === 0);
        repeat (4) @(posedge avalon_clk);
        idle_outputs_ok("in reset");
        @(negedge avalon_clk);
        avalon_rst = 1'b0;
        wr_first = wr_ev;
        repeat (40) @(posedge avalon_clk);
        check("traffic resumes after reset", wr_ev > wr_first);
        wait_epochs(2);
        check("statistics count again after reset", avalon_sts_writes_count != 0);
        gen_stop();
        // Reset while a read burst is returning (the slave is reset with the generator)
        cur_tag = "T8 reset during a read burst";
        v0 = viol_total();
        rd_lat = 4;
        gen_start(TXN_READ, 8'd64);
        repeat (40) @(posedge avalon_clk);
        @(negedge avalon_clk);
        avalon_rst = 1'b1;
        repeat (3) @(posedge avalon_clk);
        idle_outputs_ok("in reset");
        @(negedge avalon_clk);
        avalon_rst = 1'b0;
        rd_first = rd_ev;
        repeat (300) @(posedge avalon_clk);
        check("reads resume after reset", rd_ev > rd_first);
        gen_stop();
        rd_lat = 1;
        check("protocol across the reset", viol_total() == v0);

        //-- Totals --------------------------------------------------------------------
        cur_tag = "totals";
        check("reads and writes never together", viol_rw == 0);
        check("commands held while waitrequest is high", viol_hold == 0);
        check("burstcount within 1..maxBurstCount", viol_bc == 0);
        check("addresses word aligned", viol_align == 0);
        check("write bursts: address and burstcount constant, no read inside", viol_wburst == 0);
        check("write data is the beat index (memory test: the address pattern)", viol_wdata == 0);
        check("no command while read beats are outstanding", viol_rburst == 0);
        check("no readdatavalid without an outstanding beat", viol_rdv == 0);
        check("read data matched the written data", viol_rdata == 0);
        check("debugaccess never asserted", viol_debug == 0);
        check("read count matched returned beats every clock",      bad_rdcnt == 0);
        check("write count matched accepted beats every clock",     bad_wrcnt == 0);
        check("read average matched events per epoch every clock",  bad_rdavg == 0);
        check("write average matched events per epoch every clock", bad_wravg == 0);
        check("epochs observed on both counters", rd_ticks > 20 && wr_ticks > 20);
        check("count matches TB event count at the end",
              avalon_sts_writes_count == wr_total && avalon_sts_reads_count == rd_total);
        $display("generator: %0d write bursts (%0d beats), %0d read bursts (%0d beats), %0d read beats data-checked",
                 cnt_wr_bursts, cnt_wr_beats, cnt_rd_cmds, cnt_rd_beats, rd_checked);
        stim_done = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Counter environments (run in parallel with the stimulus)
    //-----------------------------------------------------------------------------------
    wire d0, d1, d2, d3, d4;
    integer pp0, pf0, pp1, pf1, pp2, pf2, pp3, pf3, pp4, pf4;

    pc_env #(.ID(0), .EPOCH_LIMIT(10000), .SIG_NS(10.0), .TMR_NS(10.0), .EPOCHS(2))
        u_pc0 (.done(d0), .pass_count(pp0), .fail_count(pf0));
    pc_env #(.ID(1), .EPOCH_LIMIT(50),    .SIG_NS(2.0),  .TMR_NS(10.0), .EPOCHS(40))
        u_pc1 (.done(d1), .pass_count(pp1), .fail_count(pf1));
    pc_env #(.ID(2), .EPOCH_LIMIT(100),   .SIG_NS(25.0), .TMR_NS(10.0), .EPOCHS(40))
        u_pc2 (.done(d2), .pass_count(pp2), .fail_count(pf2));
    pc_env #(.ID(3), .EPOCH_LIMIT(7),     .SIG_NS(3.7),  .TMR_NS(10.0), .EPOCHS(100))
        u_pc3 (.done(d3), .pass_count(pp3), .fail_count(pf3));
    pc_env #(.ID(4), .EPOCH_LIMIT(2),     .SIG_NS(4.0),  .TMR_NS(10.0), .EPOCHS(200))
        u_pc4 (.done(d4), .pass_count(pp4), .fail_count(pf4));

    initial begin : FINISH
        wait (stim_done === 1'b1 && d0 === 1'b1 && d1 === 1'b1 && d2 === 1'b1 && d3 === 1'b1 && d4 === 1'b1);
        #100;
        $display("SUMMARY: generator %0d PASS, %0d FAIL; counters %0d PASS, %0d FAIL",
                 pass_count, fail_count, pp0 + pp1 + pp2 + pp3 + pp4, pf0 + pf1 + pf2 + pf3 + pf4);
        if (fail_count + pf0 + pf1 + pf2 + pf3 + pf4 == 0) $display("[TEST] PASSED");
        else                                                $display("[TEST] FAILED");
        $finish;
    end

    initial begin : WATCHDOG
        #20_000_000;
        $display("[FAIL] watchdog: simulation did not finish");
        $display("[TEST] FAILED");
        $finish;
    end

endmodule : avalon_memory_mapped_traffic_generator_tb
`default_nettype wire
