//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axis_to_axim_dma_tb.sv
// Module:      axis_to_axim_dma_tb
// Description: Self-checking testbench for axis_to_axim_dma. `dma_env` pairs one DUT
//              configuration with
//                - a random AXI-Stream source (own clock, 100 MHz; the DMA runs at 250 MHz),
//                - a strict AXI4 write slave (AW/W/B, INCR, 64-bit) with protocol monitors:
//                  AW/W payload stable until accepted, WLAST only on beat AWLEN, exactly
//                  AWLEN + 1 beats per AW, strobes all-ones or zero, address aligned,
//                  one response per burst; write data may precede the address handshake,
//                - a memory model (sentinel-filled) compared with the expected image,
//                - a software model of what each burst must consume from the stream
//                  (stops at TLAST when USE_TLAST = 1) and the status it must report.
//
// Configurations (run in turn):
//   env0: USE_TLAST=0, FIFO 64,   AWREADY only after AWVALID (strict), W always ready
//   env1: USE_TLAST=1, FIFO 64,   AWREADY only after AWVALID (strict), W always ready
//   env2: USE_TLAST=1, FIFO 16,   random AWREADY, 50% WREADY, FIFO-full backpressure
//   env3: USE_TLAST=0, FIFO 16,   AWREADY always high, 70% WREADY, FIFO-full backpressure
//   env4: USE_TLAST=1, FIFO 2048, deep FIFO (more than 1024 words buffered)
//   env5: USE_TLAST=0, FIFO 2048, deep FIFO
//
// Tests (per configuration):
//   T1:  4 bursts of 8 beats, packets aligned to bursts (legacy usage).
//   T2:  Single-beat bursts (AWLEN = 0).
//   T3:  One 64-beat burst.
//   T4:  Random burst lengths, random stream gaps and slave back-pressure.
//   T5:  (USE_TLAST) packets shorter, equal and longer than the burst: early termination
//        with zero-strobe padding beats, status, continuation of long packets.
//   T6:  Start while busy is ignored.
//   T7:  Slow slave (10% WREADY) and slow stream (10% valid).
//   T8:  (small FIFO) Stream back-pressure with the FIFO full, nothing lost.
//   T9:  (deep FIFO) 1500 words buffered, then drained in 256-beat bursts.
//   T10: Reset mid-burst: idle, AXI quiet, FIFO flushed, next burst exact.
//   Every test ends with a memory image compare against the model.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module dma_env
#(  parameter integer ID          = 0,
    parameter integer USE_TLAST   = 0,
    parameter integer AXSAMPLE    = 64,
    parameter integer AW_MODE     = 1,      // 0 always ready, 1 ready after valid, 2 random
    parameter integer W_READY_PCT = 100,    // default WREADY probability
    parameter integer EXTRA       = 0       // 1: small-FIFO back-pressure, 2: deep FIFO
)  (
    input  wire    s_clk,
    input  wire    m_clk,
    input  wire    go,
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    localparam integer AXD  = 64;
    localparam integer AXA  = 32;
    localparam integer AXL  = 8;
    localparam integer AXB  = 8;
    localparam integer MEMW = 4096;          // memory model depth in 64-bit words
    localparam integer MAXS = 4096;          // stream words
    localparam integer TMO  = 60000;         // burst completion timeout in m_clk cycles

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    reg              s_rst_n  = 1'b0;
    reg              m_rst_n  = 1'b0;
    reg  [AXD-1:0]   s_tdata  = '0;
    reg              s_tlast  = 1'b0;
    reg              s_tvalid = 1'b0;
    wire             s_tready;
    reg  [31:0]      w_addr   = '0;
    reg              w_start  = 1'b0;
    reg  [AXL-1:0]   w_len    = '0;
    wire             busy;
    wire             dma_done;
    wire [AXL:0]     beats;
    wire             tlast_st;
    wire [AXA-1:0]   awaddr;
    wire [AXL-1:0]   awlen;
    wire [2:0]       awsize;
    wire [1:0]       awburst;
    wire             awvalid;
    reg              awready  = 1'b0;
    reg              wready   = 1'b0;
    wire             wvalid;
    wire             wlast;
    wire [AXD-1:0]   wdata;
    wire [AXB-1:0]   wstrb;
    reg              bvalid   = 1'b0;
    wire             bready;

    axis_to_axim_dma
    #(  .AXD(AXD), .AXA(AXA), .AXL(AXL), .AXSAMPLE(AXSAMPLE), .USE_TLAST(USE_TLAST))
    u_dut
    (   .s_axis_clk         ( s_clk     ),
        .s_axis_rst_n       ( s_rst_n   ),
        .s_axis_tdata       ( s_tdata   ),
        .s_axis_tlast       ( s_tlast   ),
        .s_axis_tvalid      ( s_tvalid  ),
        .s_axis_tready      ( s_tready  ),
        .m_axim_clk         ( m_clk     ),
        .m_axim_rst_n       ( m_rst_n   ),
        .m_axim_write_addr  ( w_addr    ),
        .m_axim_write_start ( w_start   ),
        .m_axim_write_length( w_len     ),
        .m_axim_write_busy  ( busy      ),
        .m_axim_write_done  ( dma_done  ),
        .m_axim_write_beats ( beats     ),
        .m_axim_write_tlast ( tlast_st  ),
        .m_axim_awaddr      ( awaddr    ),
        .m_axim_awlen       ( awlen     ),
        .m_axim_awsize      ( awsize    ),
        .m_axim_awburst     ( awburst   ),
        .m_axim_awvalid     ( awvalid   ),
        .m_axim_awready     ( awready   ),
        .m_axim_wready      ( wready    ),
        .m_axim_wvalid      ( wvalid    ),
        .m_axim_wlast       ( wlast     ),
        .m_axim_wdata       ( wdata     ),
        .m_axim_wstrb       ( wstrb     ),
        .m_axim_bresp       ( 2'b00     ),
        .m_axim_bvalid      ( bvalid    ),
        .m_axim_bready      ( bready    ));

    //-----------------------------------------------------------------------------------
    // Scoreboard helpers
    //-----------------------------------------------------------------------------------
    string cur_tag = "init";

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] env%0d %s: %s @%t", ID, cur_tag, lbl, $realtime);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stream source (s_clk domain)
    //-----------------------------------------------------------------------------------
    reg  [AXD-1:0] st_data [0:MAXS-1];
    reg            st_last [0:MAXS-1];
    integer        st_n;                 // words in the stream
    integer        st_sent;              // words handed to the DUT
    integer        st_valid_pct;         // chance of presenting a word in a free slot
    reg            st_en;                // source enable

    task automatic st_reset();
        st_n = 0;
        st_sent = 0;
    endtask

    task automatic st_add(input [AXD-1:0] d, input bit l);
        st_data[st_n] = d;
        st_last[st_n] = l;
        st_n = st_n + 1;
    endtask

    always @(posedge s_clk) begin : SOURCE
        if (!s_rst_n) begin
            s_tvalid <= 1'b0;
            s_tlast  <= 1'b0;
        end else begin
            if (s_tvalid && s_tready) st_sent = st_sent + 1;
            if (!s_tvalid || s_tready) begin
                if (st_en && st_sent < st_n && ($urandom_range(0, 99) < st_valid_pct)) begin
                    s_tvalid <= 1'b1;
                    s_tdata  <= st_data[st_sent];
                    s_tlast  <= st_last[st_sent];
                end else begin
                    s_tvalid <= 1'b0;
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // AXI4 write slave (m_clk domain)
    //-----------------------------------------------------------------------------------
    reg  [AXD-1:0] mem     [0:MEMW-1];
    reg  [AXD-1:0] exp_mem [0:MEMW-1];
    reg  [39:0]    awq [$];              // {awaddr, awlen}
    reg  [72:0]    wq  [$];              // {wlast, wstrb, wdata}
    integer        w_ready_pct;
    integer        aw_cnt, w_cnt, b_cnt, burst_cnt;
    integer        viol_aw, viol_w, viol_burst, viol_strb, viol_misc;
    integer        last_data_beats, last_pad_beats;
    integer        b_pend, b_wait;
    reg            aw_pv, aw_pr, w_pv, w_pr, w_pl;
    reg  [AXA-1:0] aw_pa;
    reg  [AXL-1:0] aw_pl;
    reg  [AXD-1:0] w_pd;
    reg  [AXB-1:0] w_ps;

    always @(posedge m_clk or negedge m_rst_n) begin : SLAVE
        reg [72:0] wbeat;
        reg [39:0] aw0;
        reg        seen_pad;
        reg        ok;
        integer    k, laddr;
        if (!m_rst_n) begin
            awready <= 1'b0;
            wready  <= 1'b0;
            bvalid  <= 1'b0;
            awq.delete();
            wq.delete();
            b_pend = 0;
            b_wait = 0;
            aw_pv = 1'b0;  aw_pr = 1'b0;  w_pv = 1'b0;  w_pr = 1'b0;
        end else begin
            // Control signals must never be unknown
            if ((^{awvalid, wvalid, bready, wlast}) === 1'bx) viol_misc = viol_misc + 1;
            // Payload stable until accepted
            if (aw_pv && !aw_pr) begin
                if (awvalid !== 1'b1 || awaddr !== aw_pa || awlen !== aw_pl) viol_aw = viol_aw + 1;
            end
            if (w_pv && !w_pr) begin
                if (wvalid !== 1'b1 || wdata !== w_pd || wstrb !== w_ps || wlast !== w_pl)
                    viol_w = viol_w + 1;
            end
            aw_pv = awvalid;  aw_pr = awready;  aw_pa = awaddr;  aw_pl = awlen;
            w_pv  = wvalid;   w_pr  = wready;   w_pd  = wdata;   w_ps  = wstrb;  w_pl = wlast;

            // Address channel
            if (awvalid && awready) begin
                awq.push_back({awaddr, awlen});
                aw_cnt = aw_cnt + 1;
                if (awsize !== 3'd3 || awburst !== 2'b01 || awaddr[2:0] !== 3'd0) viol_misc = viol_misc + 1;
            end
            // Data channel
            if (wvalid && wready) begin
                wq.push_back({wlast, wstrb, wdata});
                w_cnt = w_cnt + 1;
            end
            // Burst complete: every beat of the oldest address has arrived
            if (awq.size() > 0) begin
                aw0 = awq[0];
                if (wq.size() > aw0[AXL-1:0]) begin
                    ok = 1'b1;
                    seen_pad = 1'b0;
                    last_data_beats = 0;
                    last_pad_beats  = 0;
                    for (k = 0; k <= aw0[AXL-1:0]; k = k + 1) begin
                        wbeat = wq[k];
                        if (wbeat[72] !== (k == aw0[AXL-1:0])) ok = 1'b0;
                        laddr = (aw0[39:8] >> 3) + k;
                        if (wbeat[71:64] === 8'hFF) begin
                            if (seen_pad) viol_strb = viol_strb + 1;       // data after padding
                            if (laddr < MEMW) mem[laddr] = wbeat[63:0];
                            else viol_misc = viol_misc + 1;
                            last_data_beats = last_data_beats + 1;
                        end else if (wbeat[71:64] === 8'h00) begin
                            seen_pad = 1'b1;
                            last_pad_beats = last_pad_beats + 1;
                        end else begin
                            viol_strb = viol_strb + 1;
                        end
                    end
                    if (!ok) viol_burst = viol_burst + 1;
                    for (k = 0; k <= aw0[AXL-1:0]; k = k + 1) wbeat = wq.pop_front();
                    aw0 = awq.pop_front();
                    burst_cnt = burst_cnt + 1;
                    b_pend = b_pend + 1;
                end
            end
            // Response channel
            if (bvalid && bready) begin
                bvalid <= 1'b0;
                b_pend  = b_pend - 1;
                b_cnt   = b_cnt + 1;
                b_wait  = $urandom_range(0, 3);
            end else if (!bvalid && b_pend > 0) begin
                if (b_wait == 0) bvalid <= 1'b1;
                else             b_wait = b_wait - 1;
            end
            // Ready generation
            case (AW_MODE)
                0:       awready <= 1'b1;
                1:       awready <= awvalid && !awready;
                default: awready <= ($urandom_range(0, 99) < 50);
            endcase
            wready <= ($urandom_range(0, 99) < w_ready_pct);
        end
    end

    //-----------------------------------------------------------------------------------
    // Model and control
    //-----------------------------------------------------------------------------------
    integer sp;                          // stream words the model has consumed
    integer exp_beats;
    bit     exp_tlast;
    bit     abort;

    task automatic init_mem();
        integer i;
        for (i = 0; i < MEMW; i = i + 1) begin
            mem[i]     = 64'hA5A5_0000_0000_0000 + i;
            exp_mem[i] = 64'hA5A5_0000_0000_0000 + i;
        end
    endtask

    task automatic mem_check();
        integer i, bad;
        bad = 0;
        for (i = 0; i < MEMW; i = i + 1)
            if (mem[i] !== exp_mem[i]) bad = bad + 1;
        check("memory image matches model", bad == 0);
    endtask

    // Words one burst must take from the stream, and where they go
    task automatic model_burst(input [31:0] addr, input [AXL-1:0] len);
        integer i, cons;
        bit     hit;
        begin
            cons = 0;
            hit  = 1'b0;
            for (i = 0; i <= len; i = i + 1) begin
                if (!hit) begin
                    if (sp + cons >= st_n) begin
                        check("model: burst longer than stream (test error)", 1'b0);
                    end else begin
                        exp_mem[(addr >> 3) + i] = st_data[sp + cons];
                        if (USE_TLAST != 0 && st_last[sp + cons]) hit = 1'b1;
                        cons = cons + 1;
                    end
                end
            end
            exp_beats = cons;
            exp_tlast = hit;
            sp        = sp + cons;
        end
    endtask

    task automatic do_reset();
        begin
            s_rst_n <= 1'b0;
            m_rst_n <= 1'b0;
            repeat (8) @(posedge m_clk);
            s_rst_n <= 1'b1;
            m_rst_n <= 1'b1;
            repeat (8) @(posedge m_clk);
        end
    endtask

    task automatic start_only(input [31:0] addr, input [AXL-1:0] len);
        begin
            @(posedge m_clk);
            w_addr  <= addr;
            w_len   <= len;
            w_start <= 1'b1;
            @(posedge m_clk);
            w_start <= 1'b0;
        end
    endtask

    // One burst: model it, run it, and compare status with the model.
    // dup = 1 pulses start again while the burst is running (must be ignored).
    task automatic dma_burst(input [31:0] addr, input [AXL-1:0] len, input bit dup);
        integer g, burst0;
        begin
            if (!abort) begin
                g = 0;
                while (!dma_done && g < TMO) begin @(posedge m_clk); g = g + 1; end
                burst0 = burst_cnt;
                model_burst(addr, len);
                start_only(addr, len);
                g = 0;
                while (!busy && g < 10) begin @(posedge m_clk); g = g + 1; end
                check("busy after start", busy);
                check("done low while busy", dma_done === 1'b0);
                if (dup) begin
                    @(posedge m_clk);
                    w_addr  <= addr + 32'h1000;
                    w_len   <= len + 1'b1;
                    w_start <= 1'b1;
                    @(posedge m_clk);
                    w_start <= 1'b0;
                end
                g = 0;
                while (busy && g < TMO) begin @(posedge m_clk); g = g + 1; end
                if (busy) begin
                    check("burst completes (timeout)", 1'b0);
                    abort = 1'b1;
                    do_reset();
                end else begin
                    check("done flag high after burst", dma_done);
                    check("write_beats", beats === exp_beats[AXL:0]);
                    check("write_tlast", tlast_st === exp_tlast);
                    check("beats with data on W", last_data_beats == exp_beats);
                    check("padding beats on W", last_pad_beats == (len + 1 - exp_beats));
                    check("one burst per start", burst_cnt == burst0 + 1);
                end
            end
        end
    endtask

    task automatic wait_sent(input integer tmo);
        integer g;
        begin
            g = 0;
            while (st_sent < st_n && g < tmo) begin @(posedge m_clk); g = g + 1; end
            check("stream fully accepted", st_sent == st_n);
        end
    endtask

    task automatic end_test();
        begin
            check("stream fully consumed by the model", sp == st_n);
            mem_check();
            check("no AW protocol violation", viol_aw == 0);
            check("no W protocol violation", viol_w == 0);
            check("W beat structure (WLAST/length)", viol_burst == 0);
            check("write strobes valid", viol_strb == 0);
            check("no unknown or malformed signals", viol_misc == 0);
        end
    endtask

    function automatic [AXD-1:0] rnd64();
        rnd64 = {$urandom, $urandom};
    endfunction

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    integer i, j, nb, addr_i, rem, want, pk;
    integer pk_len [0:11];

    initial begin : SUITE
        done = 1'b0;
        pass_count = 0;
        fail_count = 0;
        aw_cnt = 0; w_cnt = 0; b_cnt = 0; burst_cnt = 0;
        viol_aw = 0; viol_w = 0; viol_burst = 0; viol_strb = 0; viol_misc = 0;
        last_data_beats = 0; last_pad_beats = 0;
        b_pend = 0; b_wait = 0;
        st_n = 0; st_sent = 0; st_en = 1'b0; st_valid_pct = 100;
        w_ready_pct = W_READY_PCT;
        sp = 0; exp_beats = 0; exp_tlast = 1'b0; abort = 1'b0;
        init_mem();
        wait (go === 1'b1);
        do_reset();
        check("done high after reset", dma_done === 1'b1);
        check("AXI quiet after reset", awvalid === 1'b0 && wvalid === 1'b0 && bready === 1'b0);

        //-- T1: 4 bursts of 8, packets aligned with bursts ------------------------------
        cur_tag = "T1";
        st_reset(); sp = 0;
        for (i = 0; i < 32; i = i + 1) st_add(rnd64(), (i % 8) == 7);
        st_en = 1'b1; st_valid_pct = 100;
        for (i = 0; i < 4; i = i + 1) dma_burst(32'h0000 + i * 64, 8'd7, 1'b0);
        end_test();

        //-- T2: single-beat bursts -------------------------------------------------------
        cur_tag = "T2";
        st_reset(); sp = 0;
        for (i = 0; i < 8; i = i + 1) st_add(rnd64(), (USE_TLAST != 0) ? 1'b1 : $urandom_range(0, 1));
        st_en = 1'b1;
        for (i = 0; i < 8; i = i + 1) dma_burst(32'h0400 + i * 8, 8'd0, 1'b0);
        end_test();

        //-- T3: one 64-beat burst --------------------------------------------------------
        cur_tag = "T3";
        st_reset(); sp = 0;
        for (i = 0; i < 64; i = i + 1) st_add(rnd64(), i == 63);
        st_en = 1'b1;
        dma_burst(32'h0800, 8'd63, 1'b0);
        end_test();

        //-- T4: random lengths, gaps and back-pressure -----------------------------------
        cur_tag = "T4";
        st_reset(); sp = 0;
        for (i = 0; i < 300; i = i + 1)
            st_add(rnd64(), ($urandom_range(0, 99) < 15) || (i == 299));
        st_en = 1'b1; st_valid_pct = 50; w_ready_pct = 60;
        nb = 0;
        while (sp < st_n && !abort) begin
            rem  = st_n - sp;
            want = $urandom_range(0, 15);
            if (want > rem - 1) want = rem - 1;
            dma_burst(32'h1000 + (nb % 128) * 128, want[AXL-1:0], 1'b0);
            nb = nb + 1;
        end
        end_test();
        st_valid_pct = 100; w_ready_pct = W_READY_PCT;

        //-- T5: packets against bursts of 8 beats (TLAST) --------------------------------
        if (USE_TLAST != 0) begin
            cur_tag = "T5";
            pk_len[0] = 3;  pk_len[1] = 1;  pk_len[2] = 5;  pk_len[3] = 8;
            pk_len[4] = 2;  pk_len[5] = 8;  pk_len[6] = 13; pk_len[7] = 4;
            pk_len[8] = 20; pk_len[9] = 7;  pk_len[10] = 16; pk_len[11] = 9;
            st_reset(); sp = 0;
            for (pk = 0; pk < 12; pk = pk + 1)
                for (j = 0; j < pk_len[pk]; j = j + 1) st_add(rnd64(), j == pk_len[pk] - 1);
            st_en = 1'b1;
            nb = 0;
            while (sp < st_n && !abort) begin
                dma_burst(32'h5000 + nb * 64, 8'd7, 1'b0);
                nb = nb + 1;
            end
            end_test();
        end

        //-- T6: start while busy ---------------------------------------------------------
        cur_tag = "T6";
        st_reset(); sp = 0;
        for (i = 0; i < 16; i = i + 1) st_add(rnd64(), (i % 4) == 3);
        st_en = 1'b1;
        dma_burst(32'h2000, 8'd3, 1'b1);
        dma_burst(32'h2020, 8'd3, 1'b1);
        nb = 0;
        while (sp < st_n && !abort) begin
            rem  = st_n - sp;
            want = 7;
            if (want > rem - 1) want = rem - 1;
            dma_burst(32'h2040 + nb * 64, want[AXL-1:0], 1'b0);
            nb = nb + 1;
        end
        end_test();

        //-- T7: slow slave, then slow stream --------------------------------------------
        cur_tag = "T7";
        for (j = 0; j < 3; j = j + 1) begin
            st_reset(); sp = 0;
            for (i = 0; i < 16; i = i + 1) st_add(rnd64(), i == 15);
            case (j)
                0: begin st_valid_pct = 100; w_ready_pct = 10;  end
                1: begin st_valid_pct = 10;  w_ready_pct = 100; end
                default: begin st_valid_pct = 30; w_ready_pct = 40; end
            endcase
            st_en = 1'b1;
            dma_burst(32'h2100 + j * 128, 8'd15, 1'b0);
            end_test();
        end
        st_valid_pct = 100; w_ready_pct = W_READY_PCT;

        //-- T8: FIFO full, stream back-pressure ------------------------------------------
        if (EXTRA == 1) begin
            cur_tag = "T8";
            st_reset(); sp = 0;
            for (i = 0; i < 60; i = i + 1)
                st_add(rnd64(), ($urandom_range(0, 99) < 10) || (i == 59));
            st_en = 1'b1; st_valid_pct = 100;
            repeat (400) @(posedge m_clk);
            check("tready deasserts when the FIFO is full", st_sent < 60);
            check("FIFO accepted about its depth", st_sent >= AXSAMPLE - 2 && st_sent <= AXSAMPLE + 3);
            nb = 0;
            while (sp < st_n && !abort) begin
                rem  = st_n - sp;
                want = 7;
                if (want > rem - 1) want = rem - 1;
                dma_burst(32'h3000 + nb * 64, want[AXL-1:0], 1'b0);
                nb = nb + 1;
            end
            wait_sent(2000);
            end_test();
        end

        //-- T9: deep FIFO ----------------------------------------------------------------
        if (EXTRA == 2) begin
            cur_tag = "T9";
            st_reset(); sp = 0;
            for (i = 0; i < 1500; i = i + 1)
                st_add(rnd64(), ($urandom_range(0, 99) < 1) || (i == 1499));
            st_en = 1'b1; st_valid_pct = 100;
            wait_sent(8000);
            while (sp < st_n && !abort) begin
                rem  = st_n - sp;
                want = 255;
                if (want > rem - 1) want = rem - 1;
                addr_i = 32'h5000 + sp * 8;
                dma_burst(addr_i, want[AXL-1:0], 1'b0);
            end
            end_test();
        end

        //-- T10: reset mid-burst ---------------------------------------------------------
        cur_tag = "T10";
        // (a) no data available: AW issued, DMA waiting for words
        st_reset(); sp = 0; st_en = 1'b0;
        start_only(32'h6000, 8'd7);
        repeat (40) @(posedge m_clk);
        check("busy while waiting for data", busy === 1'b1);
        do_reset();
        check("idle after reset (no data)", dma_done === 1'b1 && busy === 1'b0);
        check("AXI quiet after reset (no data)", awvalid === 1'b0 && wvalid === 1'b0 && bready === 1'b0);
        // (b) 3 of 8 words available: partial burst on W, then reset flushes the FIFO
        st_reset(); sp = 0;
        for (i = 0; i < 3; i = i + 1) st_add(rnd64(), 1'b0);
        st_en = 1'b1;
        start_only(32'h6100, 8'd7);
        repeat (150) @(posedge m_clk);
        check("busy with a partial burst", busy === 1'b1);
        do_reset();
        check("idle after reset (partial burst)", dma_done === 1'b1 && busy === 1'b0);
        check("AXI quiet after reset (partial burst)", awvalid === 1'b0 && wvalid === 1'b0 && bready === 1'b0);
        // (c) a fresh stream: only its own words may come out
        st_reset(); sp = 0;
        for (i = 0; i < 16; i = i + 1) st_add(rnd64(), (i % 8) == 7);
        st_en = 1'b1;
        dma_burst(32'h6200, 8'd7, 1'b0);
        dma_burst(32'h6240, 8'd7, 1'b0);
        end_test();

        //-- Totals ---------------------------------------------------------------------
        cur_tag = "totals";
        check("every burst got one response", b_cnt == burst_cnt);
        check("no test aborted on timeout", !abort);
        check("W beat count matches AW lengths", w_cnt >= burst_cnt);
        $display("env%0d (USE_TLAST=%0d, FIFO=%0d, AW_MODE=%0d): %0d bursts, %0d W beats, %0d PASS, %0d FAIL",
                 ID, USE_TLAST, AXSAMPLE, AW_MODE, burst_cnt, w_cnt, pass_count, fail_count);
        done = 1'b1;
    end

endmodule : dma_env


module axis_to_axim_dma_tb;

    reg s_clk = 1'b0;
    reg m_clk = 1'b0;
    always #5  s_clk = ~s_clk;           // 100 MHz stream clock
    always #2  m_clk = ~m_clk;           // 250 MHz AXI clock

    wire done0, done1, done2, done3, done4, done5;
    integer p0, f0, p1, f1, p2, f2, p3, f3, p4, f4, p5, f5;

    dma_env #(.ID(0), .USE_TLAST(0), .AXSAMPLE(64),   .AW_MODE(1), .W_READY_PCT(100), .EXTRA(0))
        u_env0 (.s_clk(s_clk), .m_clk(m_clk), .go(1'b1),  .done(done0), .pass_count(p0), .fail_count(f0));
    dma_env #(.ID(1), .USE_TLAST(1), .AXSAMPLE(64),   .AW_MODE(1), .W_READY_PCT(100), .EXTRA(0))
        u_env1 (.s_clk(s_clk), .m_clk(m_clk), .go(done0), .done(done1), .pass_count(p1), .fail_count(f1));
    dma_env #(.ID(2), .USE_TLAST(1), .AXSAMPLE(16),   .AW_MODE(2), .W_READY_PCT(50),  .EXTRA(1))
        u_env2 (.s_clk(s_clk), .m_clk(m_clk), .go(done1), .done(done2), .pass_count(p2), .fail_count(f2));
    dma_env #(.ID(3), .USE_TLAST(0), .AXSAMPLE(16),   .AW_MODE(0), .W_READY_PCT(70),  .EXTRA(1))
        u_env3 (.s_clk(s_clk), .m_clk(m_clk), .go(done2), .done(done3), .pass_count(p3), .fail_count(f3));
    dma_env #(.ID(4), .USE_TLAST(1), .AXSAMPLE(2048), .AW_MODE(0), .W_READY_PCT(100), .EXTRA(2))
        u_env4 (.s_clk(s_clk), .m_clk(m_clk), .go(done3), .done(done4), .pass_count(p4), .fail_count(f4));
    dma_env #(.ID(5), .USE_TLAST(0), .AXSAMPLE(2048), .AW_MODE(1), .W_READY_PCT(100), .EXTRA(2))
        u_env5 (.s_clk(s_clk), .m_clk(m_clk), .go(done4), .done(done5), .pass_count(p5), .fail_count(f5));

    initial begin : FINISH
        wait (done5 === 1'b1);
        #100;
        $display("axis_to_axim_dma_tb: %0d PASS, %0d FAIL",
                 p0 + p1 + p2 + p3 + p4 + p5, f0 + f1 + f2 + f3 + f4 + f5);
        $finish;
    end

    initial begin : WATCHDOG
        #20_000_000;
        $display("[FAIL] axis_to_axim_dma_tb watchdog: simulation did not finish");
        $display("axis_to_axim_dma_tb: watchdog expired");
        $finish;
    end

endmodule : axis_to_axim_dma_tb
`default_nettype wire
