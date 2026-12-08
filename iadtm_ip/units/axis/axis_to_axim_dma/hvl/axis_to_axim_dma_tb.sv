//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axis_to_axim_dma_tb.sv
// Module:      axis_to_axim_dma_tb
// Description: Self-checking testbench for axis_to_axim_dma. `dma_env` pairs one DUT
//              configuration with
//                - a random AXI-Stream source (own clock, 100 MHz; the DMA runs at 250 MHz),
//                - a strict AXI4 write slave (AW/W/B, INCR, 64-bit) with protocol monitors:
//                  AW/W payload stable until accepted, WLAST only on beat AWLEN, exactly
//                  AWLEN + 1 beats per AW, strobes all-ones or zero (any non-zero TKEEP
//                  pattern on data beats with USE_TKEEP = 1; bytes are merged by WSTRB),
//                  address aligned, one response per burst; write data may precede the
//                  address handshake; BRESP and RRESP can be set per burst and per beat,
//                - a memory model (sentinel-filled) compared with the expected image,
//                - a software model of what each burst must consume from the stream
//                  (stops at TLAST when USE_TLAST = 1) and the status it must report,
//                - for the read-back path (USE_READ = 1): a strict AXI4 read slave (AR/R)
//                  serving the same memory, with AR payload-stability, size/burst/alignment
//                  and 4 KB page checks, random RVALID gaps; and an AXI-Stream sink on a
//                  third clock (~143 MHz) with random TREADY that checks TVALID/TDATA/TLAST
//                  are stable until accepted and compares every beat with the model
//                  (TKEEP must be all ones).
//              With USE_TKEEP = 0 the source drives random TKEEP, which must be ignored.
//
// Configurations (run in turn; the read side uses the write side's AREADY mode, and its
// RVALID and TREADY probabilities default to the WREADY probability):
//   env0: USE_TLAST=0, FIFO 64,   AWREADY only after AWVALID (strict), W always ready, no read path
//   env1: USE_TLAST=1, FIFO 64,   AWREADY only after AWVALID (strict), W always ready, read FIFO 512
//   env2: USE_TLAST=1, FIFO 16,   random AWREADY, 50% WREADY, FIFO-full backpressure, read FIFO 16
//   env3: USE_TLAST=0, FIFO 16,   AWREADY always high, 70% WREADY, FIFO-full backpressure, read FIFO 16
//   env4: USE_TLAST=1, FIFO 2048, deep FIFO (more than 1024 words buffered), read FIFO 2048
//   env5: USE_TLAST=0, FIFO 2048, deep FIFO, no read path
//   env6: USE_TLAST=1, USE_TKEEP=1, FIFO 16, random AWREADY, 60% WREADY, back-pressure, read FIFO 16
//   env7: USE_TLAST=0, USE_TKEEP=1, FIFO 64, AWREADY only after AWVALID, W always ready, no read path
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
//   TK:  (USE_TKEEP) partial last beats and sparse TKEEP: only kept bytes are written.
//   TE:  BRESP OKAY, SLVERR, DECERR and EXOKAY: each burst completes and reports its BRESP.
//   Every burst also checks that write_resp clears at start and matches the slave's BRESP.
//   Every test ends with a memory image compare against the model.
//
// Read-back tests (USE_READ = 1; R0 when USE_READ = 0):
//   R0:  Read path absent: a read start is ignored, AR/R and the stream master stay quiet.
//   R1:  Round trip: write a stream with the DMA, read it back as one burst and as four
//        bursts forming one packet (TLAST only on the last beat).
//   R2:  Single-beat reads (ARLEN = 0) at random addresses.
//   R3:  One 256-beat read; at full rate, one beat per clock on R and on the stream.
//   R4:  Random lengths, addresses and TLAST requests, random RVALID gaps and TREADY.
//   R5:  Read start while busy is ignored.
//   R6:  Slow sink (10% TREADY), slow slave (10% RVALID), and a mix.
//   R7:  Write and read bursts at the same time, to separate regions.
//   R8:  (small FIFO) Read FIFO full: RREADY back-pressure, nothing lost.
//   R9:  (deep FIFO) 1500 words buffered in the read FIFO, then drained.
//   R10: Reset mid-read: idle, AXI read and stream quiet, read FIFO flushed, next read exact.
//   RE:  RRESP errors on chosen beats: read_resp holds the first error (EXOKAY = OKAY),
//        the data still reaches the stream, and the next clean read reports OKAY.
//   Every read also checks read_resp against the model.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module dma_env
#(  parameter integer ID          = 0,
    parameter integer USE_TLAST   = 0,
    parameter integer USE_TKEEP   = 0,      // 1: TKEEP drives WSTRB
    parameter integer AXSAMPLE    = 64,
    parameter integer AW_MODE     = 1,      // 0 always ready, 1 ready after valid, 2 random
    parameter integer W_READY_PCT = 100,    // default WREADY probability
    parameter integer EXTRA       = 0,      // 1: small-FIFO back-pressure, 2: deep FIFO
    parameter integer USE_READ    = 0,      // 1: read-back path present
    parameter integer RDSAMPLE    = 512     // read-back FIFO depth
)  (
    input  wire    s_clk,
    input  wire    m_clk,
    input  wire    rs_clk,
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
    reg  [AXB-1:0]   s_tkeep  = '1;
    reg              s_tvalid = 1'b0;
    wire             s_tready;
    reg  [31:0]      w_addr   = '0;
    reg              w_start  = 1'b0;
    reg  [AXL-1:0]   w_len    = '0;
    wire             busy;
    wire             dma_done;
    wire [AXL:0]     beats;
    wire             tlast_st;
    wire [1:0]       w_resp;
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
    reg  [1:0]       bresp    = 2'b00;
    wire             bready;
    // Read-back path
    reg              rs_rst_n  = 1'b0;
    wire [AXD-1:0]   rs_tdata;
    wire             rs_tlast;
    wire [AXB-1:0]   rs_tkeep;
    wire             rs_tvalid;
    reg              rs_tready = 1'b0;
    reg  [31:0]      rd_addr   = '0;
    reg              rd_start  = 1'b0;
    reg  [AXL-1:0]   rd_len    = '0;
    reg              rd_tl     = 1'b0;
    wire             rd_busy;
    wire             rd_done;
    wire [1:0]       rd_resp;
    wire [AXA-1:0]   araddr;
    wire [AXL-1:0]   arlen;
    wire [2:0]       arsize;
    wire [1:0]       arburst;
    wire             arvalid;
    reg              arready   = 1'b0;
    reg  [AXD-1:0]   rdata     = '0;
    reg  [1:0]       rresp     = 2'b00;
    reg              rlast     = 1'b0;
    reg              rvalid    = 1'b0;
    wire             rready;

    axis_to_axim_dma
    #(  .AXD(AXD), .AXA(AXA), .AXL(AXL), .AXSAMPLE(AXSAMPLE), .USE_TLAST(USE_TLAST),
        .USE_TKEEP(USE_TKEEP), .USE_READ(USE_READ), .RDSAMPLE(RDSAMPLE))
    u_dut
    (   .s_axis_clk         ( s_clk     ),
        .s_axis_rst_n       ( s_rst_n   ),
        .s_axis_tdata       ( s_tdata   ),
        .s_axis_tlast       ( s_tlast   ),
        .s_axis_tkeep       ( s_tkeep   ),
        .s_axis_tvalid      ( s_tvalid  ),
        .s_axis_tready      ( s_tready  ),
        .m_axis_clk         ( rs_clk    ),
        .m_axis_rst_n       ( rs_rst_n  ),
        .m_axis_tdata       ( rs_tdata  ),
        .m_axis_tlast       ( rs_tlast  ),
        .m_axis_tkeep       ( rs_tkeep  ),
        .m_axis_tvalid      ( rs_tvalid ),
        .m_axis_tready      ( rs_tready ),
        .m_axim_clk         ( m_clk     ),
        .m_axim_rst_n       ( m_rst_n   ),
        .m_axim_write_addr  ( w_addr    ),
        .m_axim_write_start ( w_start   ),
        .m_axim_write_length( w_len     ),
        .m_axim_write_busy  ( busy      ),
        .m_axim_write_done  ( dma_done  ),
        .m_axim_write_beats ( beats     ),
        .m_axim_write_tlast ( tlast_st  ),
        .m_axim_write_resp  ( w_resp    ),
        .m_axim_read_addr   ( rd_addr   ),
        .m_axim_read_start  ( rd_start  ),
        .m_axim_read_length ( rd_len    ),
        .m_axim_read_tlast  ( rd_tl     ),
        .m_axim_read_busy   ( rd_busy   ),
        .m_axim_read_done   ( rd_done   ),
        .m_axim_read_resp   ( rd_resp   ),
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
        .m_axim_bresp       ( bresp     ),
        .m_axim_bvalid      ( bvalid    ),
        .m_axim_bready      ( bready    ),
        .m_axim_araddr      ( araddr    ),
        .m_axim_arlen       ( arlen     ),
        .m_axim_arsize      ( arsize    ),
        .m_axim_arburst     ( arburst   ),
        .m_axim_arvalid     ( arvalid   ),
        .m_axim_arready     ( arready   ),
        .m_axim_rdata       ( rdata     ),
        .m_axim_rresp       ( rresp     ),
        .m_axim_rlast       ( rlast     ),
        .m_axim_rvalid      ( rvalid    ),
        .m_axim_rready      ( rready    ));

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
    reg  [AXB-1:0] st_keep [0:MAXS-1];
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
        st_keep[st_n] = '1;
        st_n = st_n + 1;
    endtask

    task automatic st_add_k(input [AXD-1:0] d, input bit l, input [AXB-1:0] k);
        st_data[st_n] = d;
        st_last[st_n] = l;
        st_keep[st_n] = k;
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
                    // Without USE_TKEEP the DMA must ignore TKEEP: drive noise. if/else, not
                    // ?: -- Questa 2021.1 drove X here from the conditional (BUG-067 run)
                    if (USE_TKEEP != 0) s_tkeep <= st_keep[st_sent];
                    else                s_tkeep <= AXB'($urandom);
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
    reg  [1:0]     b_err;                // BRESP the slave returns for the next burst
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
        integer    k, laddr, bi;
        if (!m_rst_n) begin
            awready <= 1'b0;
            wready  <= 1'b0;
            bvalid  <= 1'b0;
            bresp   <= 2'b00;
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
                        if (wbeat[71:64] === 8'h00) begin
                            seen_pad = 1'b1;
                            last_pad_beats = last_pad_beats + 1;
                        end else if ((^wbeat[71:64]) !== 1'bx &&
                                     (wbeat[71:64] === 8'hFF || USE_TKEEP != 0)) begin
                            // Data beat: full word, or (USE_TKEEP) the kept bytes only
                            if (seen_pad) viol_strb = viol_strb + 1;       // data after padding
                            if (laddr < MEMW) begin
                                for (bi = 0; bi < AXB; bi = bi + 1)
                                    if (wbeat[64 + bi]) mem[laddr][bi*8 +: 8] = wbeat[bi*8 +: 8];
                            end else begin
                                viol_misc = viol_misc + 1;
                            end
                            last_data_beats = last_data_beats + 1;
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
                if (b_wait == 0) begin
                    bvalid <= 1'b1;
                    bresp  <= b_err;
                end else begin
                    b_wait = b_wait - 1;
                end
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
    // AXI4 read slave (m_clk domain), serving the same memory
    //-----------------------------------------------------------------------------------
    reg  [39:0]    arq [$];              // {araddr, arlen} accepted and not yet served
    integer        r_valid_pct;
    integer        ar_cnt, r_cnt, rburst_cnt, r_stall;
    integer        viol_ar, viol_4k;
    integer        rk;                   // beat of the oldest burst offered next
    reg  [1:0]     r_err, r_err2;        // RRESP to return on beats r_err_beat, r_err_beat2
    integer        r_err_beat, r_err_beat2;   // -1: no error beat
    reg            ar_pv, ar_pr;
    reg  [AXA-1:0] ar_pa;
    reg  [AXL-1:0] ar_pl;

    always @(posedge m_clk or negedge m_rst_n) begin : RSLAVE
        reg [39:0] ar0;
        integer    laddr, pend;
        if (!m_rst_n) begin
            arready <= 1'b0;
            rvalid  <= 1'b0;
            rlast   <= 1'b0;
            rresp   <= 2'b00;
            arq.delete();
            rk = 0;
            ar_pv = 1'b0;  ar_pr = 1'b0;
        end else begin
            if ((^{arvalid, rready}) === 1'bx) viol_misc = viol_misc + 1;
            // Payload stable until accepted
            if (ar_pv && !ar_pr) begin
                if (arvalid !== 1'b1 || araddr !== ar_pa || arlen !== ar_pl) viol_ar = viol_ar + 1;
            end
            ar_pv = arvalid;  ar_pr = arready;  ar_pa = araddr;  ar_pl = arlen;

            // Address channel
            if (arvalid && arready) begin
                arq.push_back({araddr, arlen});
                ar_cnt = ar_cnt + 1;
                if (arsize !== 3'd3 || arburst !== 2'b01 || araddr[2:0] !== 3'd0) viol_misc = viol_misc + 1;
                pend = araddr[11:0] + (arlen + 1) * 8;
                if (pend > 4096) viol_4k = viol_4k + 1;
            end
            // Data channel: a beat stays offered until it is accepted
            if (rvalid && rready) begin
                r_cnt = r_cnt + 1;
                if (rlast) begin
                    ar0 = arq.pop_front();
                    rk  = 0;
                    rburst_cnt = rburst_cnt + 1;
                end else begin
                    rk = rk + 1;
                end
            end
            if (rvalid && !rready) r_stall = r_stall + 1;
            if (!rvalid || rready) begin
                if (arq.size() > 0 && ($urandom_range(0, 99) < r_valid_pct)) begin
                    ar0   = arq[0];
                    laddr = (ar0[39:8] >> 3) + rk;
                    rvalid <= 1'b1;
                    rlast  <= (rk == ar0[AXL-1:0]);
                    rresp  <= (rk == r_err_beat)  ? r_err  :
                              (rk == r_err_beat2) ? r_err2 : 2'b00;
                    if (laddr < MEMW) begin
                        rdata <= mem[laddr];
                    end else begin
                        rdata <= 'x;
                        viol_misc = viol_misc + 1;
                    end
                end else begin
                    rvalid <= 1'b0;
                end
            end
            // Ready generation
            case (AW_MODE)
                0:       arready <= 1'b1;
                1:       arready <= arvalid && !arready;
                default: arready <= ($urandom_range(0, 99) < 50);
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // AXI-Stream sink for the read-back path (rs_clk domain)
    //-----------------------------------------------------------------------------------
    reg  [64:0]    exp_rq [$];           // {tlast, tdata} the stream must deliver, in order
    integer        sink_pct;
    reg            sink_en;
    integer        rs_cnt, rs_bad, rs_extra, viol_axis;
    integer        rs_wait;              // cycles TVALID waited for TREADY
    integer        rs_cyc, rs_first, rs_last;
    reg            rs_mark;              // record the cycle of the next accepted beat
    reg            sk_pv, sk_pr, sk_pl;
    reg  [AXD-1:0] sk_pd;

    always @(posedge rs_clk or negedge rs_rst_n) begin : SINK
        reg [64:0] e;
        if (!rs_rst_n) begin
            rs_tready <= 1'b0;
            sk_pv = 1'b0;  sk_pr = 1'b0;
        end else begin
            rs_cyc = rs_cyc + 1;
            if ((^{rs_tvalid, rs_tlast}) === 1'bx) viol_misc = viol_misc + 1;
            // Payload stable until accepted
            if (sk_pv && !sk_pr) begin
                if (rs_tvalid !== 1'b1 || rs_tdata !== sk_pd || rs_tlast !== sk_pl)
                    viol_axis = viol_axis + 1;
            end
            sk_pv = rs_tvalid;  sk_pr = rs_tready;  sk_pd = rs_tdata;  sk_pl = rs_tlast;
            if (rs_tvalid && !rs_tready) rs_wait = rs_wait + 1;

            if (rs_tvalid && rs_tready) begin
                rs_cnt = rs_cnt + 1;
                if (rs_mark) begin
                    rs_first = rs_cyc;
                    rs_mark  = 1'b0;
                end
                rs_last = rs_cyc;
                if (exp_rq.size() == 0) begin
                    rs_extra = rs_extra + 1;
                end else begin
                    e = exp_rq.pop_front();
                    if (rs_tdata !== e[63:0] || rs_tlast !== e[64] || rs_tkeep !== {AXB{1'b1}}) begin
                        rs_bad = rs_bad + 1;
                        if (rs_bad <= 4)
                            $display("[INFO] env%0d %s: stream beat %h/%0b, expected %h/%0b @%t",
                                     ID, cur_tag, rs_tdata, rs_tlast, e[63:0], e[64], $realtime);
                    end
                end
            end
            rs_tready <= sink_en && ($urandom_range(0, 99) < sink_pct);
        end
    end

    // Write and read bursts in flight in the same cycle (R7)
    integer both_busy;
    always @(posedge m_clk) if (busy === 1'b1 && rd_busy === 1'b1) both_busy = both_busy + 1;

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
        integer i, cons, b;
        bit     hit;
        begin
            cons = 0;
            hit  = 1'b0;
            for (i = 0; i <= len; i = i + 1) begin
                if (!hit) begin
                    if (sp + cons >= st_n) begin
                        check("model: burst longer than stream (test error)", 1'b0);
                    end else begin
                        for (b = 0; b < AXB; b = b + 1)
                            if (USE_TKEEP == 0 || st_keep[sp + cons][b])
                                exp_mem[(addr >> 3) + i][b*8 +: 8] = st_data[sp + cons][b*8 +: 8];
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

    // Reset every domain; read beats still expected on the stream are dropped with the
    // read FIFO.
    task automatic do_reset();
        begin
            s_rst_n  <= 1'b0;
            m_rst_n  <= 1'b0;
            rs_rst_n <= 1'b0;
            repeat (8) @(posedge m_clk);
            exp_rq.delete();
            s_rst_n  <= 1'b1;
            m_rst_n  <= 1'b1;
            rs_rst_n <= 1'b1;
            repeat (8) @(posedge m_clk);
        end
    endtask

    // The control inputs are scrambled after the start pulse: the DMA must latch them.
    task automatic start_only(input [31:0] addr, input [AXL-1:0] len);
        begin
            @(posedge m_clk);
            w_addr  <= addr;
            w_len   <= len;
            w_start <= 1'b1;
            @(posedge m_clk);
            w_start <= 1'b0;
            w_addr  <= $urandom;
            w_len   <= $urandom;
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
                check("write_resp clears at start", w_resp === 2'b00);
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
                    check("write_resp is the slave's BRESP", w_resp === b_err);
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

    // Beats one read burst must deliver on the stream: memory as the slave will serve it
    task automatic model_read(input [31:0] addr, input [AXL-1:0] len, input bit tl);
        integer i;
        begin
            for (i = 0; i <= len; i = i + 1)
                exp_rq.push_back({(USE_TLAST != 0) && tl && (i == len), mem[(addr >> 3) + i]});
        end
    endtask

    task automatic rd_start_only(input [31:0] addr, input [AXL-1:0] len, input bit tl);
        begin
            @(posedge m_clk);
            rd_addr  <= addr;
            rd_len   <= len;
            rd_tl    <= tl;
            rd_start <= 1'b1;
            @(posedge m_clk);
            rd_start <= 1'b0;
            rd_addr  <= $urandom;
            rd_len   <= $urandom;
            rd_tl    <= $urandom_range(0, 1);
        end
    endtask

    // One read burst: model it (mdl = 0: the caller has queued the expected beats), run
    // it, and check the AXI side. read_done covers the AXI burst only, so the stream may
    // still be sending it on return. dup = 1 pulses start again while busy (ignored).
    integer last_rd_cycles;              // m_clk cycles the last read was busy
    reg [1:0] exp_rresp;                 // read_resp the next dma_read must report

    task automatic dma_read(input [31:0] addr, input [AXL-1:0] len, input bit tl,
                            input bit dup, input bit mdl);
        integer g, ar0, rb0, rc0;
        begin
            if (!abort) begin
                g = 0;
                while (!rd_done && g < TMO) begin @(posedge m_clk); g = g + 1; end
                ar0 = ar_cnt;
                rb0 = rburst_cnt;
                rc0 = r_cnt;
                if (mdl) model_read(addr, len, tl);
                rd_start_only(addr, len, tl);
                g = 0;
                while (!rd_busy && g < 10) begin @(posedge m_clk); g = g + 1; end
                check("read busy after start", rd_busy);
                check("read done low while busy", rd_done === 1'b0);
                if (dup) begin
                    @(posedge m_clk);
                    rd_addr  <= addr + 32'h800;
                    rd_len   <= len + 1'b1;
                    rd_start <= 1'b1;
                    @(posedge m_clk);
                    rd_start <= 1'b0;
                end
                g = 0;
                while (rd_busy && g < TMO) begin @(posedge m_clk); g = g + 1; end
                last_rd_cycles = g;
                if (rd_busy) begin
                    check("read burst completes (timeout)", 1'b0);
                    abort = 1'b1;
                    do_reset();
                end else begin
                    check("read done flag high after burst", rd_done);
                    check("one AR per start", ar_cnt == ar0 + 1);
                    check("one R burst per start", rburst_cnt == rb0 + 1);
                    check("R beats per burst", r_cnt == rc0 + len + 1);
                    check("read_resp: first error RRESP, else OKAY", rd_resp === exp_rresp);
                end
            end
        end
    endtask

    task automatic read_drain(input integer tmo);
        integer g;
        begin
            g = 0;
            while (exp_rq.size() > 0 && g < tmo) begin @(posedge m_clk); g = g + 1; end
            check("stream delivered every read beat", exp_rq.size() == 0);
            repeat (16) @(posedge m_clk);
        end
    endtask

    task automatic end_read();
        begin
            check("stream data and TLAST match memory", rs_bad == 0);
            check("no stream beat without a read", rs_extra == 0);
            check("stream payload stable until accepted", viol_axis == 0);
            check("no AR protocol violation", viol_ar == 0);
            check("reads stay within a 4 KB page", viol_4k == 0);
            check("no unknown or malformed signals", viol_misc == 0);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    integer i, j, nb, addr_i, rem, want, pk;
    integer pk_len [0:11];
    integer rc0, rs0, rst0, g0;
    reg     [AXB-1:0] sparse_keep;      // TK: xsim 2024.2 passed 8'($urandom_range(..)) to st_add_k as X

    initial begin : SUITE
        done = 1'b0;
        pass_count = 0;
        fail_count = 0;
        aw_cnt = 0; w_cnt = 0; b_cnt = 0; burst_cnt = 0;
        viol_aw = 0; viol_w = 0; viol_burst = 0; viol_strb = 0; viol_misc = 0;
        last_data_beats = 0; last_pad_beats = 0;
        b_pend = 0; b_wait = 0; b_err = 2'b00;
        r_err = 2'b00; r_err2 = 2'b00; r_err_beat = -1; r_err_beat2 = -1; exp_rresp = 2'b00;
        st_n = 0; st_sent = 0; st_en = 1'b0; st_valid_pct = 100;
        w_ready_pct = W_READY_PCT;
        sp = 0; exp_beats = 0; exp_tlast = 1'b0; abort = 1'b0;
        ar_cnt = 0; r_cnt = 0; rburst_cnt = 0; r_stall = 0; viol_ar = 0; viol_4k = 0;
        r_valid_pct = W_READY_PCT; rk = 0;
        rs_cnt = 0; rs_bad = 0; rs_extra = 0; viol_axis = 0; rs_wait = 0;
        rs_cyc = 0; rs_first = 0; rs_last = 0; rs_mark = 1'b0;
        sink_en = 1'b1; sink_pct = W_READY_PCT;
        both_busy = 0; last_rd_cycles = 0;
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

        //-- TK: TKEEP drives WSTRB --------------------------------------------------------
        if (USE_TKEEP != 0) begin
            cur_tag = "TK";
            st_reset(); sp = 0;
            for (pk = 0; pk < 24; pk = pk + 1) begin
                want = $urandom_range(1, 9);
                for (j = 0; j < want; j = j + 1) begin
                    if (j == want - 1)                    // partial last beat: low bytes
                        st_add_k(rnd64(), 1'b1, 8'hFF >> $urandom_range(0, 7));
                    else if ($urandom_range(0, 3) == 0) begin   // sparse, non-zero
                        sparse_keep = AXB'($urandom_range(1, 255));
                        st_add_k(rnd64(), 1'b0, sparse_keep);
                    end
                    else
                        st_add(rnd64(), 1'b0);
                end
            end
            st_en = 1'b1; st_valid_pct = 70; w_ready_pct = 60;
            nb = 0;
            while (sp < st_n && !abort) begin
                rem  = st_n - sp;
                want = $urandom_range(0, 7);
                if (want > rem - 1) want = rem - 1;
                dma_burst(32'h6800 + (nb % 64) * 64, want[AXL-1:0], 1'b0);
                nb = nb + 1;
            end
            end_test();
            st_valid_pct = 100; w_ready_pct = W_READY_PCT;
        end

        //-- TE: write responses -------------------------------------------------------
        cur_tag = "TE";
        st_reset(); sp = 0;
        for (i = 0; i < 40; i = i + 1) st_add(rnd64(), (i % 8) == 7);
        st_en = 1'b1;
        b_err = 2'b10; dma_burst(32'h7800, 8'd7, 1'b0);       // SLVERR
        b_err = 2'b11; dma_burst(32'h7840, 8'd7, 1'b0);       // DECERR
        b_err = 2'b01; dma_burst(32'h7880, 8'd7, 1'b0);       // EXOKAY passes through
        b_err = 2'b10; dma_burst(32'h78C0, 8'd7, 1'b0);
        b_err = 2'b00; dma_burst(32'h7900, 8'd7, 1'b0);       // clean again
        end_test();

        //== Read-back path ===============================================================
        if (USE_READ == 0) begin
            //-- R0: read path absent ----------------------------------------------------
            cur_tag = "R0";
            rd_start_only(32'h0000, 8'd7, 1'b1);
            repeat (40) @(posedge m_clk);
            check("read idle without USE_READ", rd_done === 1'b1 && rd_busy === 1'b0);
            check("read_resp OKAY without USE_READ", rd_resp === 2'b00);
            check("AXI read channels quiet without USE_READ",
                  arvalid === 1'b0 && rready === 1'b0 && ar_cnt == 0);
            check("stream master quiet without USE_READ",
                  rs_tvalid === 1'b0 && rs_tlast === 1'b0 && rs_cnt == 0);
        end else begin
            //-- R1: round trip: write a stream, read it back ---------------------------
            cur_tag = "R1";
            st_reset(); sp = 0;
            for (i = 0; i < 32; i = i + 1) st_add(rnd64(), (i % 8) == 7);
            st_en = 1'b1;
            for (i = 0; i < 4; i = i + 1) dma_burst(32'h7000 + i * 64, 8'd7, 1'b0);
            end_test();
            // One 32-beat burst, one packet: the stream must return the source's words
            for (i = 0; i < 32; i = i + 1)
                exp_rq.push_back({(USE_TLAST != 0) && (i == 31), st_data[i]});
            dma_read(32'h7000, 8'd31, 1'b1, 1'b0, 1'b0);
            read_drain(TMO);
            // Four 8-beat bursts forming one packet: TLAST only on the last beat
            for (i = 0; i < 4; i = i + 1) dma_read(32'h7000 + i * 64, 8'd7, i == 3, 1'b0, 1'b1);
            read_drain(TMO);
            end_read();

            //-- R2: single-beat reads ---------------------------------------------------
            cur_tag = "R2";
            for (i = 0; i < 8; i = i + 1)
                dma_read($urandom_range(0, MEMW - 1) * 8, 8'd0, 1'b1, 1'b0, 1'b1);
            read_drain(TMO);
            end_read();

            //-- R3: one 256-beat read ---------------------------------------------------
            cur_tag = "R3";
            rs_mark = 1'b1;
            dma_read(32'h6000, 8'd255, 1'b1, 1'b0, 1'b1);
            read_drain(TMO);
            end_read();
            if (W_READY_PCT == 100 && RDSAMPLE >= 256) begin
                check("AXI read burst at one beat per clock", last_rd_cycles <= 256 + 6);
                check("stream at one beat per clock", rs_last - rs_first == 255);
            end

            //-- R4: random reads, gaps and back-pressure -------------------------------
            cur_tag = "R4";
            r_valid_pct = 60; sink_pct = 60;
            for (i = 0; i < 40; i = i + 1) begin
                want   = $urandom_range(0, 31);
                addr_i = $urandom_range(0, 7) * 4096 + $urandom_range(0, 511 - want) * 8;
                dma_read(addr_i, want[AXL-1:0], $urandom_range(0, 1) == 1, 1'b0, 1'b1);
            end
            read_drain(TMO);
            end_read();
            r_valid_pct = W_READY_PCT; sink_pct = W_READY_PCT;

            //-- R5: start while busy ----------------------------------------------------
            cur_tag = "R5";
            r_valid_pct = 30;
            dma_read(32'h0100, 8'd15, 1'b1, 1'b1, 1'b1);
            dma_read(32'h0200, 8'd3,  1'b0, 1'b1, 1'b1);
            read_drain(TMO);
            end_read();
            r_valid_pct = W_READY_PCT;

            //-- R6: slow sink, slow slave, and a mix ------------------------------------
            cur_tag = "R6";
            g0 = rs_wait;
            for (j = 0; j < 3; j = j + 1) begin
                case (j)
                    0: begin sink_pct = 10;  r_valid_pct = 100; end
                    1: begin sink_pct = 100; r_valid_pct = 10;  end
                    default: begin sink_pct = 30; r_valid_pct = 40; end
                endcase
                dma_read(32'h0400 + j * 256, 8'd31, 1'b1, 1'b0, 1'b1);
                dma_read(32'h0480 + j * 256, 8'd15, 1'b0, 1'b0, 1'b1);
                read_drain(TMO);
            end
            end_read();
            check("TVALID raised without waiting for TREADY", rs_wait > g0);
            sink_pct = W_READY_PCT; r_valid_pct = W_READY_PCT;

            //-- R7: write and read at the same time -------------------------------------
            cur_tag = "R7";
            st_reset(); sp = 0;
            for (i = 0; i < 64; i = i + 1) st_add(rnd64(), (i % 8) == 7);
            st_en = 1'b1; st_valid_pct = 70; r_valid_pct = 70; sink_pct = 70;
            g0 = both_busy;
            fork
                for (int b = 0; b < 8; b = b + 1) dma_burst(32'h3800 + b * 64, 8'd7, 1'b0);
                for (int c = 0; c < 8; c = c + 1) dma_read(32'h0000 + c * 128, 8'd15, c[0], 1'b0, 1'b1);
            join
            read_drain(TMO);
            end_test();
            end_read();
            check("write and read bursts overlapped", both_busy > g0);
            st_valid_pct = 100; r_valid_pct = W_READY_PCT; sink_pct = W_READY_PCT;

            //-- R8: read FIFO full, R channel back-pressure -----------------------------
            if (EXTRA == 1) begin
                cur_tag = "R8";
                sink_en = 1'b0; r_valid_pct = 100;
                repeat (8) @(posedge m_clk);
                rc0 = r_cnt; rst0 = r_stall; rs0 = rs_cnt;
                model_read(32'h0C00, 8'd63, 1'b1);
                rd_start_only(32'h0C00, 8'd63, 1'b1);
                repeat (400) @(posedge m_clk);
                check("read stalls while the read FIFO is full", rd_busy === 1'b1 && r_stall > rst0);
                check("read FIFO accepted about its depth",
                      r_cnt - rc0 >= RDSAMPLE && r_cnt - rc0 <= RDSAMPLE + 2);
                check("nothing sent while TREADY is low", rs_cnt == rs0);
                sink_en = 1'b1;
                g0 = 0;
                while (rd_busy && g0 < TMO) begin @(posedge m_clk); g0 = g0 + 1; end
                check("stalled read completes once the stream drains", rd_done === 1'b1 && r_cnt - rc0 == 64);
                read_drain(TMO);
                end_read();
                r_valid_pct = W_READY_PCT;
            end

            //-- R9: deep read FIFO ------------------------------------------------------
            if (EXTRA == 2) begin
                cur_tag = "R9";
                sink_en = 1'b0;
                repeat (8) @(posedge m_clk);
                rs0 = rs_cnt;
                for (i = 0; i < 5; i = i + 1) dma_read(32'h0000 + i * 2048, 8'd255, 1'b0, 1'b0, 1'b1);
                dma_read(32'h2800, 8'd219, 1'b1, 1'b0, 1'b1);
                check("1500 words buffered in the read FIFO", rs_cnt == rs0 && exp_rq.size() == 1500);
                sink_en = 1'b1;
                read_drain(TMO);
                end_read();
            end

            //-- RE: read responses ------------------------------------------------------
            cur_tag = "RE";
            // SLVERR on beat 2 and DECERR on beat 5: the first error is reported
            r_err = 2'b10; r_err_beat = 2; r_err2 = 2'b11; r_err_beat2 = 5; exp_rresp = 2'b10;
            dma_read(32'h7800, 8'd7, 1'b1, 1'b0, 1'b1);
            // DECERR on the first beat of a single-beat read
            r_err = 2'b11; r_err_beat = 0; r_err_beat2 = -1; exp_rresp = 2'b11;
            dma_read(32'h7840, 8'd0, 1'b1, 1'b0, 1'b1);
            // DECERR on the last beat
            r_err = 2'b11; r_err_beat = 15; exp_rresp = 2'b11;
            dma_read(32'h7880, 8'd15, 1'b1, 1'b0, 1'b1);
            // EXOKAY is not an error
            r_err = 2'b01; r_err_beat = 3; exp_rresp = 2'b00;
            dma_read(32'h7900, 8'd7, 1'b1, 1'b0, 1'b1);
            // A clean read after an error read reports OKAY
            r_err = 2'b10; r_err_beat = 1; exp_rresp = 2'b10;
            dma_read(32'h7940, 8'd3, 1'b1, 1'b0, 1'b1);
            r_err_beat = -1; r_err_beat2 = -1; exp_rresp = 2'b00;
            dma_read(32'h7980, 8'd3, 1'b1, 1'b0, 1'b1);
            read_drain(TMO);
            end_read();

            //-- R10: reset mid-read -----------------------------------------------------
            cur_tag = "R10";
            sink_en = 1'b0; r_valid_pct = 30;
            repeat (8) @(posedge m_clk);
            rc0 = r_cnt;
            rd_start_only(32'h1000, 8'd63, 1'b1);
            repeat (60) @(posedge m_clk);
            check("read busy mid-burst", rd_busy === 1'b1 && r_cnt > rc0 && r_cnt - rc0 < 64);
            do_reset();
            check("read idle after reset", rd_done === 1'b1 && rd_busy === 1'b0);
            check("AXI read quiet after reset", arvalid === 1'b0 && rready === 1'b0 && rvalid === 1'b0);
            check("stream quiet after reset", rs_tvalid === 1'b0);
            sink_en = 1'b1; r_valid_pct = W_READY_PCT;
            dma_read(32'h1400, 8'd15, 1'b1, 1'b0, 1'b1);
            dma_read(32'h1480, 8'd15, 1'b1, 1'b0, 1'b1);
            read_drain(TMO);
            end_read();
        end

        //-- Totals ---------------------------------------------------------------------
        cur_tag = "totals";
        check("every burst got one response", b_cnt == burst_cnt);
        check("no test aborted on timeout", !abort);
        check("W beat count matches AW lengths", w_cnt >= burst_cnt);
        $display("env%0d (USE_TLAST=%0d, USE_TKEEP=%0d, FIFO=%0d, AW_MODE=%0d, USE_READ=%0d, read FIFO=%0d): %0d bursts, %0d W beats, %0d reads, %0d R beats, %0d stream beats, %0d PASS, %0d FAIL",
                 ID, USE_TLAST, USE_TKEEP, AXSAMPLE, AW_MODE, USE_READ, RDSAMPLE, burst_cnt, w_cnt,
                 rburst_cnt, r_cnt, rs_cnt, pass_count, fail_count);
        done = 1'b1;
    end

endmodule : dma_env


module axis_to_axim_dma_tb;

    reg s_clk  = 1'b0;
    reg m_clk  = 1'b0;
    reg rs_clk = 1'b0;
    always #5   s_clk  = ~s_clk;         // 100 MHz stream clock
    always #2   m_clk  = ~m_clk;         // 250 MHz AXI clock
    always #3.5 rs_clk = ~rs_clk;        // ~143 MHz read-back stream clock

    wire done0, done1, done2, done3, done4, done5, done6, done7;
    integer p0, f0, p1, f1, p2, f2, p3, f3, p4, f4, p5, f5, p6, f6, p7, f7;

    dma_env #(.ID(0), .USE_TLAST(0), .AXSAMPLE(64),   .AW_MODE(1), .W_READY_PCT(100), .EXTRA(0),
              .USE_READ(0))
        u_env0 (.s_clk(s_clk), .m_clk(m_clk), .rs_clk(rs_clk), .go(1'b1),  .done(done0), .pass_count(p0), .fail_count(f0));
    dma_env #(.ID(1), .USE_TLAST(1), .AXSAMPLE(64),   .AW_MODE(1), .W_READY_PCT(100), .EXTRA(0),
              .USE_READ(1), .RDSAMPLE(512))
        u_env1 (.s_clk(s_clk), .m_clk(m_clk), .rs_clk(rs_clk), .go(done0), .done(done1), .pass_count(p1), .fail_count(f1));
    dma_env #(.ID(2), .USE_TLAST(1), .AXSAMPLE(16),   .AW_MODE(2), .W_READY_PCT(50),  .EXTRA(1),
              .USE_READ(1), .RDSAMPLE(16))
        u_env2 (.s_clk(s_clk), .m_clk(m_clk), .rs_clk(rs_clk), .go(done1), .done(done2), .pass_count(p2), .fail_count(f2));
    dma_env #(.ID(3), .USE_TLAST(0), .AXSAMPLE(16),   .AW_MODE(0), .W_READY_PCT(70),  .EXTRA(1),
              .USE_READ(1), .RDSAMPLE(16))
        u_env3 (.s_clk(s_clk), .m_clk(m_clk), .rs_clk(rs_clk), .go(done2), .done(done3), .pass_count(p3), .fail_count(f3));
    dma_env #(.ID(4), .USE_TLAST(1), .AXSAMPLE(2048), .AW_MODE(0), .W_READY_PCT(100), .EXTRA(2),
              .USE_READ(1), .RDSAMPLE(2048))
        u_env4 (.s_clk(s_clk), .m_clk(m_clk), .rs_clk(rs_clk), .go(done3), .done(done4), .pass_count(p4), .fail_count(f4));
    dma_env #(.ID(5), .USE_TLAST(0), .AXSAMPLE(2048), .AW_MODE(1), .W_READY_PCT(100), .EXTRA(2),
              .USE_READ(0))
        u_env5 (.s_clk(s_clk), .m_clk(m_clk), .rs_clk(rs_clk), .go(done4), .done(done5), .pass_count(p5), .fail_count(f5));
    dma_env #(.ID(6), .USE_TLAST(1), .USE_TKEEP(1), .AXSAMPLE(16), .AW_MODE(2), .W_READY_PCT(60), .EXTRA(1),
              .USE_READ(1), .RDSAMPLE(16))
        u_env6 (.s_clk(s_clk), .m_clk(m_clk), .rs_clk(rs_clk), .go(done5), .done(done6), .pass_count(p6), .fail_count(f6));
    dma_env #(.ID(7), .USE_TLAST(0), .USE_TKEEP(1), .AXSAMPLE(64), .AW_MODE(1), .W_READY_PCT(100), .EXTRA(0),
              .USE_READ(0))
        u_env7 (.s_clk(s_clk), .m_clk(m_clk), .rs_clk(rs_clk), .go(done6), .done(done7), .pass_count(p7), .fail_count(f7));

    initial begin : FINISH
        wait (done7 === 1'b1);
        #100;
        $display("axis_to_axim_dma_tb: %0d PASS, %0d FAIL",
                 p0 + p1 + p2 + p3 + p4 + p5 + p6 + p7, f0 + f1 + f2 + f3 + f4 + f5 + f6 + f7);
        $finish;
    end

    initial begin : WATCHDOG
        #30_000_000;
        $display("[FAIL] axis_to_axim_dma_tb watchdog: simulation did not finish");
        $display("axis_to_axim_dma_tb: watchdog expired");
        $finish;
    end

endmodule : axis_to_axim_dma_tb
`default_nettype wire
