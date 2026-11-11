// ============================================================================
// File:    ethernet_mac_tb.sv
// Module:  ethernet_mac_tb
// Self-checking bench for ethernet_mac. mac_env pairs one DUT configuration with a
// GMII monitor and scoreboard (TX), a GMII frame driver (RX), an AXI-Stream source
// (TX) and sink (RX, with programmable backpressure) and an AXI-Stream protocol
// monitor; the top runs one env with the FCS on (64-entry RX FIFO) and one with it
// off (16-entry RX FIFO).
//
//   T1  Reset: outputs idle
//   T2  TX frame format at length boundaries (1, 59, 60, 64, 1500, 1514 bytes):
//       7 preamble bytes, SFD, payload, FCS against a reference CRC-32, tx_en
//       continuous, tx_er low
//   T3  TX inter-packet gap between back-to-back frames: 13 bytes (the 12-byte IFG
//       and one idle cycle), after every frame
//   T4  TX with the source idle between 30 random frames, and its tvalid held while
//       tready is low
//   T5  RX frames at the size boundaries (CRC_EN: 64, 65, 1517, 1518 bytes with FCS,
//       FCS stripped; else 1, 60, 1514 bytes passed whole), tuser 0
//   T6  RX size errors (CRC_EN): 63 and 1519 bytes, a 5-byte frame, all tuser 1; a
//       4-byte frame delivers nothing
//   T7  RX CRC errors (CRC_EN): a flipped payload bit and a flipped FCS bit, tuser 1
//   T8  RX GMII receive error mid-frame: tuser 1
//   T9  RX preamble without an SFD delivers nothing; the next frame is good
//   T10 RX 8 back-to-back frames with a 12-byte gap: all good, in order
//   T11 RX with random backpressure (tready 50 %) and frames spaced out, each small
//       enough for the FIFO: all good
//   T12 RX under sustained backpressure (tready 1 cycle in 8): 24 frames, long ones
//       back to back and every third a short one after a gap that drains the FIFO.
//       Every frame delivered with tuser 0 equals the next sent ones in order (none
//       corrupted unmarked), the short ones arrive good, the long ones are marked bad
//       or dropped, and with tready back high 6 more frames arrive good
//   T13 RX with tready low throughout: the first frame fills the FIFO and is marked
//       bad, the next two find it full and are dropped whole; then frames arrive good
//   Throughout: RX tvalid holds and tdata/tlast/tuser stay stable until accepted,
//   tuser is set only with tlast, and TX tx_er stays low.
// ============================================================================
`timescale 1ns/1ps

module mac_env #(
    parameter int CRC_EN        = 1,
    parameter int RX_FIFO_DEPTH = 64,
    parameter int ID            = 0
) (
    input  logic clk,
    output logic done,
    output int   pass_count,
    output int   fail_count
);
    typedef logic [7:0] bytes_t[$];

    localparam int TX_LENS[6]     = '{1, 59, 60, 64, 1500, 1514}; // T2 payloads
    localparam int B2B_LENS[4]    = '{60, 64, 1514, 60};          // T3 payloads
    localparam int RX_FCS_LENS[4] = '{64, 65, 1517, 1518};        // T5 frames with FCS
    localparam int RX_RAW_LENS[3] = '{1, 60, 1514};               // T5 frames without

    logic       rst_n;
    logic [7:0] gmii_txd, gmii_rxd;
    logic       gmii_tx_en, gmii_tx_er, gmii_rx_dv, gmii_rx_er, mdc;
    wire        mdio;
    logic [7:0] tx_tdata, rx_tdata;
    logic       tx_tvalid, tx_tready, tx_tlast;
    logic       rx_tvalid, rx_tready, rx_tlast, rx_tuser;

    ethernet_mac #(.GMII(1), .CRC_EN(CRC_EN), .RX_FIFO_DEPTH(RX_FIFO_DEPTH)) u_dut (
        .clk           (clk       ), .rst_n         (rst_n     ),
        .gmii_txd      (gmii_txd  ), .gmii_tx_en    (gmii_tx_en), .gmii_tx_er(gmii_tx_er),
        .gmii_rxd      (gmii_rxd  ), .gmii_rx_dv    (gmii_rx_dv), .gmii_rx_er(gmii_rx_er),
        .mdc           (mdc       ), .mdio          (mdio      ),
        .axis_tx_tdata (tx_tdata  ), .axis_tx_tvalid(tx_tvalid ), .axis_tx_tready(tx_tready),
        .axis_tx_tlast (tx_tlast  ),
        .axis_rx_tdata (rx_tdata  ), .axis_rx_tvalid(rx_tvalid ), .axis_rx_tready(rx_tready),
        .axis_rx_tlast (rx_tlast  ), .axis_rx_tuser (rx_tuser  )
    );

    task automatic check(input bit cond, input string name);
        if (cond) begin
            pass_count++;
            $display("[PASS] crc%0d %s", CRC_EN, name);
        end else begin
            fail_count++;
            $display("[FAIL] crc%0d %s", CRC_EN, name);
        end
    endtask

    // Reference FCS: reflected CRC-32, initial all-ones, complemented
    function automatic logic [31:0] crc32(input bytes_t b);
        logic [31:0] c = '1;
        foreach (b[i]) begin
            c ^= 32'(b[i]);
            repeat (8) c = c[0] ? ((c >> 1) ^ 32'hEDB88320) : (c >> 1);
        end
        return ~c;
    endfunction

    // A for loop, not repeat: Questa 2021.1 with -voptargs=+acc runs
    // `repeat (n) b.push_back(8'($urandom))` in a subroutine once, so every frame had one
    // byte and the size-boundary, rx_er and backpressure tests checked 1- and 5-byte
    // frames. The size check catches a simulator doing that again.
    function automatic bytes_t random_bytes(input int n);
        bytes_t b;
        for (int i = 0; i < n; i++) b.push_back(8'($urandom));
        if (b.size() != n) $fatal(1, "random_bytes(%0d) built %0d bytes", n, b.size());
        return b;
    endfunction

    function automatic bytes_t with_fcs(input bytes_t b);
        logic [31:0] c = crc32(b);
        bytes_t f = b;
        f.push_back(c[7:0]); f.push_back(c[15:8]); f.push_back(c[23:16]); f.push_back(c[31:24]);
        return f;
    endfunction

    function automatic bit same(input bytes_t a, input bytes_t b);
        if (a.size() != b.size()) return 0;
        foreach (a[i]) if (a[i] !== b[i]) return 0;
        return 1;
    endfunction

    //---------------------------------------------------------------------------------
    // TX monitor: every frame on GMII (the bytes while tx_en is high), the idle cycles
    // before it, and any tx_er
    //---------------------------------------------------------------------------------
    bytes_t tx_frames[$];
    int     tx_gaps[$];                 // idle cycles before each frame after the first
    bytes_t tx_cur;
    int     tx_idle = 0, tx_er_cycles = 0;
    always @(posedge clk) if (rst_n) begin
        if (gmii_tx_er) tx_er_cycles++;
        if (gmii_tx_en) begin
            if (tx_cur.size() == 0 && tx_frames.size() > 0) tx_gaps.push_back(tx_idle);
            tx_cur.push_back(gmii_txd);
            tx_idle = 0;
        end else begin
            if (tx_cur.size() > 0) begin
                tx_frames.push_back(tx_cur);
                tx_cur = {};
            end
            tx_idle++;
        end
    end

    // The frame expected on GMII for a payload
    function automatic bytes_t tx_wire(input bytes_t p);
        bytes_t w = {8'h55, 8'h55, 8'h55, 8'h55, 8'h55, 8'h55, 8'h55, 8'hD5};
        bytes_t f = CRC_EN ? with_fcs(p) : p;
        foreach (f[i]) w.push_back(f[i]);
        return w;
    endfunction

    // AXI-Stream source. Writes each signal at most once per time step (VER-022):
    // with hold set, tvalid stays high into the next frame.
    task automatic tx_send(input bytes_t p, input bit hold = 0);
        foreach (p[i]) begin
            tx_tdata  <= p[i];
            tx_tvalid <= 1'b1;
            tx_tlast  <= (i == p.size() - 1);
            do @(posedge clk); while (!tx_tready);
        end
        if (!hold) begin
            tx_tvalid <= 1'b0;
            tx_tlast  <= 1'b0;
        end
    endtask

    task automatic tx_drain(input int n);
        int t = 0;
        while ((tx_frames.size() < n || gmii_tx_en) && t < 20000) begin @(posedge clk); t++; end
        repeat (20) @(posedge clk);
    endtask

    //---------------------------------------------------------------------------------
    // RX: GMII frame driver, AXI-Stream sink with backpressure, frame collector and
    // protocol monitor
    //---------------------------------------------------------------------------------
    // Preamble of pre_len bytes, the SFD (unless no_sfd), the frame bytes, then gap
    // idle cycles; rx_er high on byte er_at (-1: none)
    task automatic rx_inject(input bytes_t f, input int gap = 16, input int er_at = -1,
                             input int pre_len = 7, input bit no_sfd = 0);
        for (int i = 0; i < pre_len + (no_sfd ? 0 : 1) + f.size(); i++) begin
            gmii_rx_dv <= 1'b1;
            if (i < pre_len)                gmii_rxd <= 8'h55;
            else if (i == pre_len && !no_sfd) gmii_rxd <= 8'hD5;
            else                            gmii_rxd <= f[i - pre_len - (no_sfd ? 0 : 1)];
            gmii_rx_er <= (er_at >= 0) && (i - pre_len - (no_sfd ? 0 : 1) == er_at);
            @(posedge clk);
        end
        gmii_rx_dv <= 1'b0;
        gmii_rx_er <= 1'b0;
        gmii_rxd   <= 8'h00;
        repeat (gap) @(posedge clk);
    endtask

    // tready pattern: 0 always, 1 random with rdy_pct %, 2 high one cycle in rdy_every,
    // 3 never
    int rdy_mode = 0, rdy_pct = 50, rdy_every = 8, rdy_phase = 0;
    always @(posedge clk) begin
        rdy_phase <= (rdy_phase + 1) % rdy_every;
        case (rdy_mode)
            1:       rx_tready <= ($urandom % 100) < rdy_pct;
            2:       rx_tready <= (rdy_phase == 0);
            3:       rx_tready <= 1'b0;
            default: rx_tready <= 1'b1;
        endcase
    end

    typedef struct { bytes_t data; bit user; } rx_frame_t;
    rx_frame_t rx_frames[$];
    bytes_t    rx_cur;
    logic [9:0] rx_prev_beat;
    logic       rx_prev_stall = 0;
    int         rx_axis_errors = 0, rx_user_wo_last = 0;
    always @(posedge clk) if (rst_n) begin
        // A beat offered and not taken must stay offered, unchanged
        if (rx_prev_stall && (!rx_tvalid || {rx_tuser, rx_tlast, rx_tdata} !== rx_prev_beat))
            rx_axis_errors++;
        if (rx_tvalid && rx_tuser && !rx_tlast) rx_user_wo_last++;
        rx_prev_stall <= rx_tvalid && !rx_tready;
        rx_prev_beat  <= {rx_tuser, rx_tlast, rx_tdata};
        if (rx_tvalid && rx_tready) begin
            rx_cur.push_back(rx_tdata);
            if (rx_tlast) begin
                rx_frames.push_back('{data: rx_cur, user: rx_tuser});
                rx_cur = {};
            end
        end
    end

    // Wait until RX has been idle (no frame byte left in the MAC) for 64 cycles
    task automatic rx_drain();
        int quiet = 0, t = 0;
        while (quiet < 64 && t < 200000) begin
            @(posedge clk); t++;
            quiet = (rx_tvalid || gmii_rx_dv) ? 0 : quiet + 1;
        end
    endtask

    // What RX should deliver for a frame on GMII
    function automatic bytes_t rx_expect(input bytes_t f);
        bytes_t e = f;
        if (CRC_EN) repeat (4) if (e.size() > 0) void'(e.pop_back());
        return e;
    endfunction

    // One frame in, one frame out with the given tuser
    task automatic rx_one(input bytes_t f, input bit exp_user, input string name,
                          input int er_at = -1);
        rx_frames = {};
        rx_inject(f, 16, er_at);
        rx_drain();
        check(rx_frames.size() == 1 && same(rx_frames[0].data, rx_expect(f)) &&
              rx_frames[0].user == exp_user, name);
        if (!(rx_frames.size() == 1 && same(rx_frames[0].data, rx_expect(f)) &&
              rx_frames[0].user == exp_user))
            $display("       %0d frames out%s", rx_frames.size(), rx_frames.size() == 0 ? "" :
                     $sformatf(": %0d bytes (expected %0d), data %s, tuser %0b (expected %0b)",
                               rx_frames[0].data.size(), rx_expect(f).size(),
                               same(rx_frames[0].data, rx_expect(f)) ? "matches" : "differs",
                               rx_frames[0].user, exp_user));
    endtask

    //---------------------------------------------------------------------------------
    // Tests
    //---------------------------------------------------------------------------------
    initial begin
        bytes_t p, f;
        done = 0; pass_count = 0; fail_count = 0;
        rst_n = 0; gmii_rxd = 0; gmii_rx_dv = 0; gmii_rx_er = 0;
        tx_tdata = 0; tx_tvalid = 0; tx_tlast = 0;
        repeat (4) @(posedge clk);
        // T1
        check(!gmii_tx_en && !gmii_tx_er && !rx_tvalid && !tx_tready, "T1 reset: outputs idle");
        rst_n <= 1;
        repeat (4) @(posedge clk);

        // T2: TX frame format at length boundaries
        foreach (TX_LENS[k]) begin
            automatic int len = TX_LENS[k];
            tx_frames = {};
            p = random_bytes(len);
            tx_send(p);
            tx_drain(1);
            check(tx_frames.size() == 1 && same(tx_frames[0], tx_wire(p)),
                  $sformatf("T2 TX %0d-byte payload: preamble, SFD, payload%s", len,
                            CRC_EN ? ", FCS" : ""));
        end

        // T3: TX inter-packet gap, back-to-back
        tx_frames = {}; tx_gaps = {};
        begin
            bytes_t q[4];
            foreach (q[i]) q[i] = random_bytes(B2B_LENS[i]);
            foreach (q[i]) tx_send(q[i], i < 3);
            tx_drain(4);
            check(tx_frames.size() == 4 && same(tx_frames[0], tx_wire(q[0])) &&
                  same(tx_frames[1], tx_wire(q[1])) && same(tx_frames[2], tx_wire(q[2])) &&
                  same(tx_frames[3], tx_wire(q[3])), "T3 TX 4 back-to-back frames intact");
            // 13 = the 12-byte IFG plus the cycle the TX spends in IDLE before the preamble
            check(tx_gaps.size() == 3 && tx_gaps[0] == 13 && tx_gaps[1] == 13 && tx_gaps[2] == 13,
                  $sformatf("T3 TX inter-packet gap 13 bytes after every frame (%0d, %0d, %0d)",
                            tx_gaps.size() > 0 ? tx_gaps[0] : -1, tx_gaps.size() > 1 ? tx_gaps[1] : -1,
                            tx_gaps.size() > 2 ? tx_gaps[2] : -1));
        end

        // T4: random frames, source idle between them
        tx_frames = {};
        begin
            bytes_t q[30];
            automatic int ok = 1;
            foreach (q[i]) begin
                automatic int idle = (i == 29) ? 1 : $urandom % 40;
                q[i] = random_bytes(60 + $urandom % 200);
                tx_send(q[i], idle == 0);       // no idle: tvalid stays high (VER-022)
                repeat (idle) @(posedge clk);
            end
            tx_drain(30);
            if (tx_frames.size() != 30) ok = 0;
            else foreach (q[i]) if (!same(tx_frames[i], tx_wire(q[i]))) ok = 0;
            check(ok, "T4 TX 30 random frames with random idle between");
        end
        check(tx_er_cycles == 0, "T2-T4 TX tx_er never asserted");

        // T5: RX good frames at the size boundaries
        if (CRC_EN) begin
            foreach (RX_FCS_LENS[k]) begin
                automatic int len = RX_FCS_LENS[k];
                rx_one(with_fcs(random_bytes(len - 4)), 0,
                       $sformatf("T5 RX %0d-byte frame: FCS stripped, tuser 0", len));
            end
        end else begin
            foreach (RX_RAW_LENS[k]) begin
                automatic int len = RX_RAW_LENS[k];
                rx_one(random_bytes(len), 0, $sformatf("T5 RX %0d-byte frame passed whole, tuser 0", len));
            end
        end

        // T6, T7: RX size and CRC errors
        if (CRC_EN) begin
            rx_one(with_fcs(random_bytes(59)),   1, "T6 RX 63-byte runt: tuser 1");
            rx_one(with_fcs(random_bytes(1515)), 1, "T6 RX 1519-byte frame: tuser 1");
            rx_one(with_fcs(random_bytes(1)),    1, "T6 RX 5-byte frame: tuser 1");
            rx_frames = {};
            rx_inject(with_fcs(random_bytes(0)));
            rx_drain();
            check(rx_frames.size() == 0, "T6 RX 4-byte frame delivers nothing");
            f = with_fcs(random_bytes(100)); f[37] ^= 8'h10;
            rx_one(f, 1, "T7 RX payload bit flipped: tuser 1");
            f = with_fcs(random_bytes(100)); f[102] ^= 8'h01;
            rx_one(f, 1, "T7 RX FCS bit flipped: tuser 1");
        end

        // T8: GMII receive error
        f = CRC_EN ? with_fcs(random_bytes(80)) : random_bytes(84);
        rx_one(f, 1, "T8 RX rx_er on byte 30: tuser 1", 30);

        // T9: preamble without an SFD, then a good frame
        rx_frames = {};
        rx_inject('{8'h55, 8'h55, 8'h5A, 8'h00, 8'hA5, 8'h5A}, 16, -1, 7, 1); // no 0xD5
        f = CRC_EN ? with_fcs(random_bytes(60)) : random_bytes(64);
        rx_inject(f);
        rx_drain();
        check(rx_frames.size() == 1 && same(rx_frames[0].data, rx_expect(f)) && !rx_frames[0].user,
              "T9 RX preamble without SFD ignored, next frame good");

        // T10: back-to-back frames, 12-byte gap
        begin
            bytes_t q[8];
            int ok;
            rx_frames = {};
            foreach (q[i]) begin
                q[i] = CRC_EN ? with_fcs(random_bytes(60 + $urandom % 100)) : random_bytes(64 + $urandom % 100);
                rx_inject(q[i], 12);
            end
            rx_drain();
            ok = (rx_frames.size() == 8);
            if (ok) foreach (q[i]) if (!same(rx_frames[i].data, rx_expect(q[i])) || rx_frames[i].user) ok = 0;
            check(ok, "T10 RX 8 back-to-back frames, 12-byte gap: all good, in order");
        end

        // T11: random backpressure, frames spaced out
        begin
            bytes_t q[10];
            int ok;
            rx_frames = {};
            rdy_mode = 1; rdy_pct = 50;
            foreach (q[i]) begin
                // 60 data bytes with the FCS; without it, 3/4 of the FIFO, which at 50 %
                // acceptance fills about halfway
                q[i] = CRC_EN ? with_fcs(random_bytes(60)) : random_bytes(RX_FIFO_DEPTH * 3 / 4);
                rx_inject(q[i], 300);
            end
            rx_drain();
            rdy_mode = 0;
            ok = (rx_frames.size() == 10);
            if (ok) foreach (q[i]) if (!same(rx_frames[i].data, rx_expect(q[i])) || rx_frames[i].user) ok = 0;
            check(ok, "T11 RX random backpressure (tready 50 %), frames spaced: all good");
        end

        // T12: sustained backpressure, then recovery
        begin
            bytes_t q[24], r[6];
            automatic int j = 0, good = 0, bad = 0, ok = 1;
            rx_frames = {};
            rdy_mode = 2; rdy_every = 8;
            // Every third frame is short and follows a gap long enough to drain the FIFO,
            // so it fits; the others are long and back to back, so they overflow it
            foreach (q[i]) begin
                if (i % 3 == 2) q[i] = CRC_EN ? with_fcs(random_bytes(60)) : random_bytes(RX_FIFO_DEPTH * 3 / 4);
                else            q[i] = CRC_EN ? with_fcs(random_bytes(100 + $urandom % 300))
                                              : random_bytes(100 + $urandom % 300);
                rx_inject(q[i], (i % 3 == 1) ? 8 * RX_FIFO_DEPTH + 64 : 12);
            end
            rx_drain();
            rdy_mode = 0;
            rx_drain();
            // Every frame delivered with tuser 0 must be one of the sent frames, in order
            foreach (rx_frames[i]) begin
                if (rx_frames[i].user) bad++;
                else begin
                    while (j < 24 && !same(rx_frames[i].data, rx_expect(q[j]))) j++;
                    if (j == 24) ok = 0; else begin good++; j++; end
                end
            end
            check(ok, $sformatf("T12 RX sustained backpressure: %0d good frames, each equal to the next sent ones",
                                good));
            check(good >= 8, $sformatf("T12 RX sustained backpressure: the 8 short frames after a drain arrive good (%0d good)",
                                       good));
            check(good + bad <= 24 && good < 24,
                  $sformatf("T12 RX sustained backpressure: %0d marked bad, %0d dropped whole", bad, 24 - good - bad));
            rx_frames = {};
            foreach (r[i]) begin
                r[i] = CRC_EN ? with_fcs(random_bytes(200)) : random_bytes(204);
                rx_inject(r[i], 12);
            end
            rx_drain();
            ok = (rx_frames.size() == 6);
            if (ok) foreach (r[i]) if (!same(rx_frames[i].data, rx_expect(r[i])) || rx_frames[i].user) ok = 0;
            check(ok, "T12 RX after backpressure: 6 frames good");
        end

        // T13: tready held low: the first frame fills the FIFO and ends marked bad, the
        // next two find it full and are dropped whole
        begin
            bytes_t q[3], r[2];
            automatic int ok;
            rx_frames = {};
            rdy_mode = 3;
            repeat (4) @(posedge clk);
            foreach (q[i]) begin
                q[i] = CRC_EN ? with_fcs(random_bytes(200)) : random_bytes(204);
                rx_inject(q[i], 12);
            end
            repeat (64) @(posedge clk);
            rdy_mode = 0;
            rx_drain();
            check(rx_frames.size() == 1 && rx_frames[0].user,
                  $sformatf("T13 RX tready low: 1 frame marked bad, 2 dropped whole (%0d delivered)",
                            rx_frames.size()));
            rx_frames = {};
            foreach (r[i]) begin
                r[i] = CRC_EN ? with_fcs(random_bytes(100)) : random_bytes(104);
                rx_inject(r[i], 12);
            end
            rx_drain();
            ok = (rx_frames.size() == 2);
            if (ok) foreach (r[i]) if (!same(rx_frames[i].data, rx_expect(r[i])) || rx_frames[i].user) ok = 0;
            check(ok, "T13 RX after tready returns: 2 frames good");
        end

        check(rx_axis_errors == 0, $sformatf("RX tvalid/tdata/tlast/tuser held until accepted (%0d violations)",
                                             rx_axis_errors));
        check(rx_user_wo_last == 0, "RX tuser only with tlast");
        done = 1;
    end
endmodule

module ethernet_mac_tb;
    logic clk = 1'b0;
    always #4 clk = ~clk;   // 125 MHz

    logic done_fcs, done_raw;
    int   pass_fcs, fail_fcs, pass_raw, fail_raw;
    mac_env #(.CRC_EN(1), .RX_FIFO_DEPTH(64), .ID(0)) u_env_fcs (clk, done_fcs, pass_fcs, fail_fcs);
    mac_env #(.CRC_EN(0), .RX_FIFO_DEPTH(16), .ID(1)) u_env_raw (clk, done_raw, pass_raw, fail_raw);

    initial begin
        fork
            wait (done_fcs && done_raw);
            begin
                #20ms;
                $display("[FAIL] timeout");
            end
        join_any
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_fcs + pass_raw,
                 fail_fcs + fail_raw + ((done_fcs && done_raw) ? 0 : 1));
        if ((fail_fcs + fail_raw) == 0 && done_fcs && done_raw) $display("[TEST] PASSED");
        else $fatal(1, "ethernet_mac_tb: checks failed");
        $finish;
    end
endmodule
