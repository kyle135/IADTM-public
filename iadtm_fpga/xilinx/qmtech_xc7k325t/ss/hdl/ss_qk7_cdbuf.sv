//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_cdbuf.sv
//  Module:      ss_qk7_cdbuf
//  Description:
//      The Saturn CD block's sector buffer on the XC7K325T (Saturn Gate 10 step 2,
//      doc/SS_GATE10.md): sectors from the SD card into slots of the DDR3, ahead of time,
//      handed over at the drive's pace; and their data back out.
//
//      Slots. 256 of 2,560 bytes from BASE (640 KB): the CD block's 200 sectors and those
//      read ahead. Which slot is free, and which partition a sector is in, is the
//      firmware's; no sector is ever copied. A sector's bytes are in the slot in order.
//
//      Requests (i_rq_*), up to 2^AHEAD_W on their way: a disc sector (2,352 bytes) or the
//      disc image's header (512), and the slot for it. They are read in order as soon as the
//      card is free, and delivered in order:
//        * with i_rq_now, as soon as it is read (the header and the index table);
//        * otherwise one at each tick: while i_play is high, every PERIOD clocks (75 a
//          second), or half of that with i_fast; the first a whole period after i_play rises.
//          Start i_play once a few sectors are read. A tick at which the next sector isn't
//          read gives o_late, and the sector waits for the next one: sectors never come
//          closer together than on a drive.
//      o_dl_err: the card failed, and the slot's data are not the sector's. The card is
//      then asked again whether it is ready (o_disc_rst_n), so one bad read doesn't spoil the
//      next. i_flush (a seek) drops everything not delivered; a sector being read is read to
//      its end and dropped. i_recheck asks the card again (after o_present fell).
//
//      Writing (i_wr_*): 8 bytes at a time from the host's data port or the firmware, beat
//      i_wr_beat of a slot, the slot's first byte in bits 7-0. They share the memory port with
//      the card's data, which goes first. o_wr_busy: not all of it is in the memory yet.
//
//      Reading (CH channels: CD audio, the firmware, the data port): i_ch_* names a slot, the first byte
//      and the length in bytes (both multiples of 4); 32-bit words come out, the first byte in
//      bits 31-24, o_ch_last with the last one. The next request is taken as soon as the
//      last one's reads are out, so sectors follow each other closely. i_ch_stop drops what a
//      channel still has to give; requests are taken again once its reads are back.
//      The AXI master is qk7_axi_merge's B.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_qk7_cdbuf
#(  parameter logic [31:0] BASE    = 32'h0260_0000,     // On 512 bytes
    parameter int          AHEAD_W = 4,                 // 16 requests
    parameter int          PERIOD  = 763_224,           // 1x: 588 samples of 1,298 clocks; even
    parameter int          CH      = 3
)
(   input  wire                 i_clk,
    input  wire                 i_rst_n,
    // Requests
    input  wire                 i_rq_valid,
    input  wire                 i_rq_hdr,
    input  wire                 i_rq_now,
    input  wire  [19:0]         i_rq_lba,
    input  wire  [7:0]          i_rq_slot,
    output wire                 o_rq_ready,
    input  wire                 i_flush,
    input  wire                 i_recheck,
    output wire                 o_present,      // The card is set up
    output wire  [AHEAD_W:0]    o_asked,        // Requests not delivered
    output wire  [AHEAD_W:0]    o_read,         // Of those, read
    // The pace, and the sectors
    input  wire                 i_play,
    input  wire                 i_fast,         // 2x
    output logic                o_dl_valid,     // One clock
    output logic                o_dl_hdr,
    output logic [19:0]         o_dl_lba,
    output logic [7:0]          o_dl_slot,
    output logic                o_dl_err,
    output logic                o_late,         // One clock
    // Reading the slots
    input  wire  [CH-1:0]       i_ch_valid,
    input  wire  [CH-1:0][7:0]  i_ch_slot,
    input  wire  [CH-1:0][11:2] i_ch_ofs,
    input  wire  [CH-1:0][11:2] i_ch_len,       // Words, not 0; within the slot
    output wire  [CH-1:0]       o_ch_ready,
    input  wire  [CH-1:0]       i_ch_stop,
    output wire  [CH-1:0]       o_ch_valid,
    output wire  [CH-1:0][31:0] o_ch_data,
    output wire  [CH-1:0]       o_ch_last,
    input  wire  [CH-1:0]       i_ch_ready,
    // Writing them
    input  wire                 i_wr_valid,
    input  wire  [7:0]          i_wr_slot,
    input  wire  [8:0]          i_wr_beat,
    input  wire  [63:0]         i_wr_data,
    output wire                 o_wr_ready,
    output wire                 o_wr_busy,
    output logic                o_err,          // The DDR3 answered with an error (sticky)
    // ss_qk7_card's disc port
    output logic                o_disc_req,
    output wire                 o_disc_hdr,
    output wire  [19:0]         o_disc_lba,
    output wire                 o_disc_rst_n,
    input  wire                 i_disc_present,
    input  wire                 i_disc_valid,
    input  wire  [7:0]          i_disc_data,
    input  wire                 i_disc_busy,
    input  wire                 i_disc_err,
    // AXI3 master, 8-byte beats
    output logic [31:0]         o_araddr,
    output logic [4:0]          o_arid,
    output logic [3:0]          o_arlen,
    output logic                o_arvalid,
    input  wire                 i_arready,
    input  wire  [63:0]         i_rdata,
    input  wire  [4:0]          i_rid,
    input  wire  [1:0]          i_rresp,
    input  wire                 i_rlast,
    input  wire                 i_rvalid,
    output wire                 o_rready,
    output wire  [31:0]         o_awaddr,
    output wire  [3:0]          o_awlen,
    output wire                 o_awvalid,
    input  wire                 i_awready,
    output wire  [63:0]         o_wdata,
    output wire                 o_wlast,
    output wire                 o_wvalid,
    input  wire                 i_wready,
    input  wire  [1:0]          i_bresp,
    input  wire                 i_bvalid,
    output wire                 o_bready
);
    localparam int SECTOR = 2352, HEADER = 512;

    //-----------------------------------------------------------------------------------
    // The requests: a ring with three places in it, asked (r_wp), read (r_rp), delivered (r_dp)
    //-----------------------------------------------------------------------------------
    logic [29:0]          r_q [1 << AHEAD_W];   // {now, hdr, slot, lba}
    logic                 r_qerr [1 << AHEAD_W];
    logic [AHEAD_W:0]     r_wp, r_rp, r_dp;
    wire                  w_new   = i_rq_valid && o_rq_ready && !i_flush;
    wire  [29:0]          w_rq    = r_q[r_rp[AHEAD_W-1:0]];
    wire  [29:0]          w_dq    = r_q[r_dp[AHEAD_W-1:0]];
    assign o_asked    = r_wp - r_dp;
    assign o_read     = r_rp - r_dp;
    assign o_rq_ready = !o_asked[AHEAD_W];
    always_ff @(posedge i_clk) if (w_new) r_q[r_wp[AHEAD_W-1:0]] <= {i_rq_now, i_rq_hdr, i_rq_slot, i_rq_lba};

    //-----------------------------------------------------------------------------------
    // From the card into the slot, the last 128 bytes filled up with zeros
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { R_IDLE, R_ASK, R_WAIT, R_DATA, R_PAD, R_WRITE, R_DONE } rd_t;
    rd_t                  r_st;
    logic                 r_drop, r_bad, r_disc_rst;
    logic [1:0]           r_gap;                // Clocks for o_disc_rst_n to show, and the writer
    logic [11:0]          r_n;                  // Bytes so far
    logic [7:0]           r_slot;
    logic                 r_hdr;
    logic                 r_we;
    logic [31:0]          r_wadr;
    logic [7:0]           r_wdat;
    wire                  w_wr_busy, w_wr_err;
    wire  [11:0]          w_len = r_hdr ? 12'(HEADER) : 12'(SECTOR);
    wire                  w_byte = (r_st == R_DATA && i_disc_valid && r_n != w_len) || (r_st == R_PAD && r_n[6:0] != '0);
    assign o_disc_hdr   = r_hdr;
    assign o_disc_lba   = w_rq[19:0];
    assign o_disc_rst_n = i_rst_n && !r_disc_rst;
    assign o_present    = i_disc_present;

    always_ff @(posedge i_clk) begin : READER
        o_disc_req <= 1'b0;
        r_disc_rst <= i_recheck;
        // (A failed read ends in zeros, a byte a clock: more than the writer takes, so not written)
        r_we       <= w_byte && !r_drop && !i_flush && !r_bad && !i_disc_err;
        r_wadr     <= BASE + {15'd0, 17'(r_slot) * 17'd5} * 32'd512 + 32'(r_n);
        r_wdat     <= (r_st == R_DATA) ? i_disc_data : 8'h00;
        if (r_gap != '0) r_gap <= r_gap - 2'd1;
        if (w_byte) r_n <= r_n + 12'd1;
        if (i_flush) r_drop <= 1'b1;
        case (r_st)
            R_IDLE: begin
                r_drop <= 1'b0; r_bad <= 1'b0; r_n <= '0;
                r_hdr  <= w_rq[28]; r_slot <= w_rq[27:20];
                if (r_rp != r_wp && !i_flush && !i_recheck && r_gap == '0 && i_disc_present && !i_disc_busy)
                    r_st <= R_ASK;
            end
            R_ASK: if (i_flush) r_st <= R_IDLE;
                   else begin o_disc_req <= 1'b1; r_st <= R_WAIT; end
            R_WAIT: if (i_disc_busy) r_st <= R_DATA;
            R_DATA: if (!i_disc_busy && !i_disc_valid) begin
                if (i_disc_err || r_n != w_len) r_bad <= 1'b1;
                r_st <= R_PAD;
            end
            R_PAD: if (r_n[6:0] == '0) begin r_gap <= 2'd3; r_st <= R_WRITE; end
            R_WRITE: if (r_gap == '0 && !w_wr_busy) r_st <= R_DONE;
            R_DONE: begin
                if (r_bad) begin r_disc_rst <= 1'b1; r_gap <= 2'd3; end
                r_st <= R_IDLE;
            end
            default: r_st <= R_IDLE;
        endcase
        // The card's reset drops a request it has not begun, and cuts one short that it has
        if (i_recheck) begin
            r_gap <= 2'd3;
            if (r_st == R_ASK || r_st == R_WAIT || r_st == R_DATA) begin
                o_disc_req <= 1'b0; r_bad <= 1'b1; r_st <= R_PAD;
            end
        end
        if (!i_rst_n) begin
            r_st <= R_IDLE; r_gap <= 2'd3; r_we <= 1'b0; o_disc_req <= 1'b0; r_disc_rst <= 1'b0;
        end
    end : READER

    // The writes of i_wr_* go between the card's: r_hs is their turn, one beat until its answer.
    // The card's writer holds what it has meanwhile; its next 128 bytes take much longer to come.
    logic                 r_hv, r_hs, r_haw, r_hw;  // A beat is there; its turn; address, data to go
    logic                 r_herr;
    logic [31:0]          r_hadr;
    logic [63:0]          r_hdat;
    wire  [31:0]          c_awaddr;
    wire  [63:0]          c_wdata;
    wire  [3:0]           c_awlen;
    wire                  c_awvalid, c_wlast, c_wvalid, c_bready;
    assign o_wr_ready = !r_hv;
    assign o_wr_busy  = r_hv;
    assign o_awaddr   = r_hs ? r_hadr : c_awaddr;
    assign o_awlen    = r_hs ? 4'd0 : c_awlen;
    assign o_awvalid  = r_hs ? r_haw : c_awvalid;
    assign o_wdata    = r_hs ? r_hdat : c_wdata;
    assign o_wlast    = r_hs || c_wlast;
    assign o_wvalid   = r_hs ? r_hw : c_wvalid;
    assign o_bready   = r_hs || c_bready;
    always_ff @(posedge i_clk) begin : HOST_WRITES
        if (i_wr_valid && !r_hv) begin
            r_hv   <= 1'b1;
            r_hadr <= BASE + {15'd0, 17'(i_wr_slot) * 17'd5} * 32'd512 + {20'd0, i_wr_beat, 3'd0};
            r_hdat <= i_wr_data;
        end
        if (!r_hs) begin
            if (r_hv && !w_wr_busy) begin r_hs <= 1'b1; r_haw <= 1'b1; r_hw <= 1'b1; end
        end
        else begin
            if (i_awready) r_haw <= 1'b0;
            if (i_wready)  r_hw  <= 1'b0;
            if (i_bvalid && !r_haw && !r_hw) begin
                r_hs <= 1'b0; r_hv <= 1'b0;
                if (i_bresp != 2'b00) r_herr <= 1'b1;
            end
        end
        if (!i_rst_n) begin r_hv <= 1'b0; r_hs <= 1'b0; r_haw <= 1'b0; r_hw <= 1'b0; r_herr <= 1'b0; end
    end : HOST_WRITES

    zedboard_ddr_writer u_writer
    (   .i_clk ( i_clk ), .i_rst_n ( i_rst_n ), .i_we ( r_we ), .i_wadr ( r_wadr ), .i_wdat ( r_wdat ),
        .o_busy ( w_wr_busy ), .o_err ( w_wr_err ), .o_awaddr ( c_awaddr ), .o_awlen ( c_awlen ),
        .o_awvalid ( c_awvalid ), .i_awready ( i_awready && !r_hs ), .o_wdata ( c_wdata ), .o_wlast ( c_wlast ),
        .o_wvalid ( c_wvalid ), .i_wready ( i_wready && !r_hs ), .i_bresp ( i_bresp ), .i_bvalid ( i_bvalid && !r_hs ),
        .o_bready ( c_bready ));

    //-----------------------------------------------------------------------------------
    // The pace
    //-----------------------------------------------------------------------------------
    localparam int TW = $clog2(PERIOD);
    logic [TW-1:0]        r_t;
    wire                  w_tick = i_play && r_t >= (i_fast ? TW'(PERIOD / 2 - 1) : TW'(PERIOD - 1));
    wire                  w_have = r_rp != r_dp;
    wire                  w_dl   = w_have && !i_flush && (w_dq[29] || w_tick);

    always_ff @(posedge i_clk) begin : PACE
        r_t        <= (!i_play || w_tick) ? '0 : r_t + TW'(1);
        o_dl_valid <= w_dl;
        o_late     <= w_tick && !w_dl && !i_flush && r_wp != r_dp && !w_dq[29];
        if (w_dl) begin
            {o_dl_hdr, o_dl_slot, o_dl_lba} <= w_dq[28:0];
            o_dl_err <= r_qerr[r_dp[AHEAD_W-1:0]];
            r_dp     <= r_dp + 1'b1;
        end
        if (w_new) r_wp <= r_wp + 1'b1;
        if (r_st == R_DONE && !r_drop && !i_flush) begin
            r_rp <= r_rp + 1'b1;
            r_qerr[r_rp[AHEAD_W-1:0]] <= r_bad || w_wr_err;
        end
        if (i_flush) begin r_wp <= '0; r_rp <= '0; r_dp <= '0; end
        if (!i_rst_n) begin
            r_wp <= '0; r_rp <= '0; r_dp <= '0; r_t <= '0; o_dl_valid <= 1'b0; o_late <= 1'b0;
        end
    end : PACE

    //-----------------------------------------------------------------------------------
    // The channels. Each has 32 beats of its own, and asks only for what has a place there.
    //-----------------------------------------------------------------------------------
    wire  [CH-1:0]        w_want;               // A burst to ask for
    wire  [CH-1:0][16:0]  w_adr;                // Its first beat, from BASE
    wire  [CH-1:0][3:0]   w_len1;               // Its beats - 1
    logic [CH-1:0]        w_grant;
    localparam int CW = (CH > 1) ? $clog2(CH) : 1;
    logic [CW-1:0]        r_turn;               // The channel that goes first
    wire                  w_ar_free = !o_arvalid || i_arready;
    assign o_rready = 1'b1;

    always_comb begin
        w_grant = '0;
        if (w_ar_free) begin
            for (int k = 0; k < CH; k++)
                if (w_want[(int'(r_turn) + k) % CH] && w_grant == '0) w_grant[(int'(r_turn) + k) % CH] = 1'b1;
        end
    end
    always_ff @(posedge i_clk) begin : AR
        if (w_ar_free) o_arvalid <= |w_grant;
        for (int c = 0; c < CH; c++) if (w_grant[c]) begin
            o_araddr <= BASE + {12'd0, w_adr[c], 3'd0};
            o_arlen  <= w_len1[c];
            o_arid   <= 5'(c);
            r_turn   <= (c == CH - 1) ? '0 : CW'(c + 1);
        end
        if (i_rvalid && i_rresp != 2'b00) o_err <= 1'b1;
        if (w_wr_err || r_herr) o_err <= 1'b1;
        if (!i_rst_n) begin o_arvalid <= 1'b0; r_turn <= '0; o_err <= 1'b0; end
    end : AR

    for (genvar c = 0; c < CH; c++) begin : GEN_CH
        logic                 r_act, r_first, r_odd, r_even;    // Skip the first / the last word
        logic [16:0]          r_adr;
        logic [8:0]           r_left;                           // Beats to ask for
        logic [5:0]           r_used;                           // Beats asked for and not yet out
        logic [5:0]           r_back;                           // Beats asked for and not yet back
        logic                 r_drain;                          // Those are dropped
        logic [2:0]           r_db [8];                         // A burst: {skip first, skip last, last}
        logic [3:0]           r_dw, r_dr;
        logic                 r_newb;                           // The next beat back is a burst's first
        logic [66:0]          r_f [32];                         // {last, word 1, word 0 there, beat}
        logic [5:0]           r_fw, r_fr;
        logic                 r_hi;                             // Word 1 is next

        wire  [11:2]          w_end  = i_ch_ofs[c] + i_ch_len[c] - 10'd1;       // The last word
        wire  [4:0]           w_room = 5'd16 - {1'b0, r_adr[3:0]};              // To the next 128 bytes
        wire  [4:0]           w_n    = (r_left < 9'(w_room)) ? r_left[4:0] : w_room;
        wire                  w_fin  = r_left == 9'(w_n);
        wire                  w_take = i_ch_valid[c] && o_ch_ready[c];
        wire                  w_ret  = i_rvalid && i_rid == 5'(c);
        wire  [2:0]           w_d    = r_db[r_dr[2:0]];
        wire  [66:0]          w_f    = r_f[r_fr[4:0]];
        wire                  w_some = r_fw != r_fr;
        wire                  w_sel  = r_hi || !w_f[64];
        wire                  w_out  = w_some && i_ch_ready[c];
        wire                  w_pop  = w_out && (w_sel || !w_f[65]);
        wire  [31:0]          w_le   = w_sel ? w_f[63:32] : w_f[31:0];

        assign w_want[c]     = r_act && !r_drain && !i_ch_stop[c] && (r_used + 6'(w_n) <= 6'd32) && !(r_dw[3] != r_dr[3] && r_dw[2:0] == r_dr[2:0]);
        assign w_adr[c]      = r_adr;
        assign w_len1[c]     = 4'(w_n - 5'd1);
        assign o_ch_ready[c] = !r_act && !r_drain && !i_ch_stop[c];
        assign o_ch_valid[c] = w_some;
        assign o_ch_data[c]  = {w_le[7:0], w_le[15:8], w_le[23:16], w_le[31:24]};
        assign o_ch_last[c]  = w_f[66] && (w_sel || !w_f[65]);

        always_ff @(posedge i_clk) begin : CHANNEL
            if (w_take) begin
                r_act   <= 1'b1; r_first <= 1'b1;
                r_odd   <= i_ch_ofs[c][2];
                r_even  <= !w_end[2];
                r_adr   <= 17'(i_ch_slot[c]) * 17'd320 + 17'(i_ch_ofs[c][11:3]);
                r_left  <= w_end[11:3] - i_ch_ofs[c][11:3] + 9'd1;
            end
            if (w_grant[c]) begin
                r_db[r_dw[2:0]] <= {r_first && r_odd, w_fin && r_even, w_fin};
                r_dw    <= r_dw + 4'd1;
                r_first <= 1'b0;
                r_adr   <= r_adr + 17'(w_n);
                r_left  <= r_left - 9'(w_n);
                if (w_fin) r_act <= 1'b0;
            end
            if (w_ret) begin
                r_newb <= i_rlast;
                if (i_rlast) r_dr <= r_dr + 4'd1;
                if (!r_drain) begin
                    r_f[r_fw[4:0]] <= {w_d[0] && i_rlast, !(w_d[1] && i_rlast), !(w_d[2] && r_newb), i_rdata};
                    r_fw <= r_fw + 6'd1;
                end
            end
            if (w_out) r_hi <= !w_pop;
            if (w_pop) r_fr <= r_fr + 6'd1;
            r_used <= r_used + (w_grant[c] ? 6'(w_n) : 6'd0) - 6'(w_pop);
            r_back <= r_back + (w_grant[c] ? 6'(w_n) : 6'd0) - 6'(w_ret);
            if (r_drain && r_back == '0) r_drain <= 1'b0;
            if (i_ch_stop[c]) begin
                r_act <= 1'b0; r_drain <= 1'b1; r_fw <= '0; r_fr <= '0; r_hi <= 1'b0; r_used <= '0;
            end
            if (!i_rst_n) begin
                r_act <= 1'b0; r_drain <= 1'b0; r_fw <= '0; r_fr <= '0; r_hi <= 1'b0;
                r_used <= '0; r_back <= '0; r_dw <= '0; r_dr <= '0; r_newb <= 1'b1;
            end
        end : CHANNEL
    end : GEN_CH
endmodule : ss_qk7_cdbuf
`default_nettype wire
