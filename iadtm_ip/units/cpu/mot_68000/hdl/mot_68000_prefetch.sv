//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_prefetch.sv
//  Module:      mot_68000_prefetch
//  Description:
//      Gate 13 instruction read-ahead. It sits between the fetch sequencer and the bus
//      arbiter's fetch port and looks like an ordinary read port to the sequencer: it
//      takes one word request at a time (i_req, a one-state pulse) and answers with a
//      one-state o_done pulse, o_rdat and o_err. Behind that it keeps the bus busy with
//      sequential program reads so the next opcode or extension word is already here
//      when the sequencer asks, as the real chip's prefetch queue does.
//
//      The engine says how far (Gate 14): words are read in sequence up to i_lim_adr,
//      where the 68000's own prefetch would have stopped, and no further until it moves on.
//      o_data_ok says that everything below the limit has been read or is being read, so
//      a data cycle may take the bus: the order of the bus cycles is the chip's.
//      Completed words wait in a three-entry FIFO, one read may be in flight,
//      and one more may be requested (held until the arbiter grants it, which is
//      back-to-back with the cycle in flight). A request is a hit when it matches the FIFO
//      head's address and function
//      code. When the awaited word is still in flight, requested, or next in sequence (the
//      limit holds it back) the answer waits
//      for it. Anything else, or any request with i_flush, is a miss: the FIFO is flushed, a
//      read in flight is
//      dropped when it ends, and the requested word is fetched at once, whatever the limit. A
//      word that ended in /BERR is stored with its
//      error and only reported when it is served, so a read-ahead past the end of
//      memory is harmless unless the program really gets there; read-ahead stops after
//      an error.
//
//      i_stop stops all read-ahead (RESET, STOP). i_kill (a data cycle ended in /BERR) ends
//      it until the next start. Like the real chip's queue, a word read ahead is not
//      refreshed when memory is written afterwards.
//
//  Date:        2026-10-09
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_prefetch
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer READ_AHEAD = 1            // 0: only words asked for are read, and data cycles never wait
)  (//------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // System clock
    input  wire         i_rst_n,                // Active-low reset
    input  wire         i_ce,                   // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Client (the fetch sequencer)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_req,                  // One-state read request
    input  wire         i_cancel,               // Abandon the request being waited for
    input  wire         i_flush,                // With i_req: read the word again even if it is here
    input  wire  [23:0] i_adr,                  // Byte address (even)
    input  wire  [ 2:0] i_fc,                   // Function code
    output logic        o_done,                 // One-state completion pulse
    output logic        o_err,                  // The word ended in /BERR
    output logic [15:0] o_rdat,                 // The word
    output wire         o_done_now,             // o_done and o_err, for a client that knows it isn't
    output wire         o_err_now,              // cancelling: no path from i_cancel
    //------------------------------------------//---------------------------------------
    // Bus arbiter fetch port                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic        o_bus_req,              // Read request, held until granted
    output wire         o_rq_held,              // A request is held (registered: no combinational path from the client)
    output logic [23:0] o_bus_adr,
    output logic [ 2:0] o_bus_fc,
    input  wire         i_bus_grant,            // The request is accepted this state
    input  wire         i_bus_done,             // A read of ours completes (strobe)
    input  wire         i_bus_err,              // ...ended in /BERR
    input  wire  [15:0] i_bus_rdat,             // ...and returned this word
    //------------------------------------------//---------------------------------------
    // Engine                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_stop,                 // No read-ahead at all
    input  wire         i_sup,                  // Read ahead in supervisor state from now on
    input  wire         i_kill,                 // A data cycle failed: read nothing until i_cancel
    input  wire  [23:0] i_lim_adr,              // First address not to be read yet
    output wire         o_data_ok               // Every word below it is read or in flight
);

    // Completed words, head first
    logic        r_v0, r_v1, r_v2;
    logic [23:0] r_a0, r_a1, r_a2;
    logic [ 2:0] r_f0, r_f1, r_f2;
    logic        r_e0, r_e1, r_e2;
    logic [15:0] r_d0, r_d1, r_d2;
    // The read in flight
    logic        r_if_v, r_if_drop;
    logic [23:0] r_if_adr;
    logic [ 2:0] r_if_fc;
    // The read requested but not yet granted
    logic        r_rq_v, r_rq_dem;
    logic [23:0] r_rq_adr;
    logic [ 2:0] r_rq_fc;
    // The word after the last one requested, if read-ahead may go on
    logic        r_nx_v;
    logic [23:0] r_nx_adr;
    logic [ 2:0] r_nx_fc;
    // A client request waiting for its word
    logic        r_c_v;
    logic [23:0] r_c_adr;
    logic [ 2:0] r_c_fc;

    //-----------------------------------------------------------------------------------
    // Next-state logic
    //-----------------------------------------------------------------------------------
    logic        w_req_v;
    logic [23:0] w_req_adr;
    logic [ 2:0] w_req_fc;
    logic        w_hit, w_wait, w_miss;
    logic        w_flush;
    logic        w_byp_now;                     // w_byp, but for a cancel in the same state
    logic        w_byp;                         // The awaited word arrives from the bus now
    logic        r_hit_q, r_hit_err_q;          // Registered answer to a hit
    logic [15:0] r_hit_dat_q;
    logic        w_if_live;                     // The read in flight will deliver a word
    logic        r_kill;                        // i_kill, until the next start
    logic        w_kill;
    logic        w_if_bad;                      // It ends in /BERR now: the one behind it is withdrawn
    logic        w_if_gone;                     // No read in flight will deliver another word
    logic        w_next;                        // The awaited word is next in sequence, not yet requested
    logic        w_noahead;                     // Nothing is read ahead now
    logic [23:0] w_seq_adr;                     // The next word in sequence to be granted
    logic signed [3:0] w_seq_left;              // Words from it to the limit

    logic        w_old_v;                       // A request from an earlier state is still waiting

    assign w_old_v   = r_c_v && !i_cancel;
    assign w_req_v   = w_old_v || i_req;
    assign w_req_adr = w_old_v ? r_c_adr : i_adr;
    assign w_req_fc  = w_old_v ? r_c_fc  : i_fc;
    assign w_if_live = r_if_v && !r_if_drop;
    assign w_hit     = w_req_v && !w_flush && r_v0 && (r_a0 == w_req_adr) && (r_f0 == w_req_fc);
    // The awaited word is first in line behind an empty FIFO: in flight, or requested.
    assign w_wait    = w_req_v && !w_flush && !r_v0 &&
                       ((w_if_live && r_if_adr == w_req_adr && r_if_fc == w_req_fc) ||
                        (w_if_gone && r_rq_v && r_rq_adr == w_req_adr && r_rq_fc == w_req_fc) ||
                        w_next);
    // (A word handed to the client in this very state no longer stands before the next one.)
    assign w_if_gone = !w_if_live || w_byp_now;
    assign w_next    = w_if_gone && !r_rq_v && r_nx_v && !w_noahead &&
                       (r_nx_adr == w_req_adr) && (r_nx_fc == w_req_fc);
    assign w_flush   = i_flush && i_req;
    assign w_kill    = (r_kill || i_kill) && !i_cancel;
    assign w_noahead = i_stop || (READ_AHEAD == 0);
    assign w_miss    = w_req_v && !w_hit && !w_wait && !w_kill;
    // Addresses are compared by their low bits: the two are never more than a few words apart.
    assign w_seq_adr  = r_rq_v ? r_rq_adr : r_nx_adr;
    assign w_seq_left = $signed(i_lim_adr[4:1] - w_seq_adr[4:1]);
    assign o_data_ok  = w_noahead || r_kill || !r_nx_v || (w_seq_left <= 4'sd0);
    // A demand read is requested in the state the miss is found, so an idle bus takes it
    // at once (a read-ahead is only requested from the next state).
    assign w_if_bad  = i_bus_done && i_bus_err && w_if_live && !r_rq_dem;
    assign o_rq_held = r_rq_v;
    assign o_bus_req = (r_rq_v && !w_if_bad) || w_miss;
    assign o_bus_adr = w_miss ? w_req_adr : r_rq_adr;
    assign o_bus_fc  = w_miss ? w_req_fc  : r_rq_fc;
    // The word the client waits for (its request is a state old, so it is in its wait
    // state) is the one completing on the bus (strobe in S7): hand it over in that state
    // rather than a state or two later out of the FIFO.
    assign w_byp_now = r_c_v && i_bus_done && w_if_live && !r_v0 &&
                       (r_if_adr == r_c_adr) && (r_if_fc == r_c_fc);
    assign w_byp     = w_byp_now && !i_cancel;
    assign o_done    = r_hit_q || w_byp;
    assign o_err     = (r_hit_q && r_hit_err_q) || (w_byp && i_bus_err);
    assign o_rdat    = w_byp_now ? i_bus_rdat : r_hit_dat_q;
    assign o_done_now = r_hit_q || w_byp_now;
    assign o_err_now  = (r_hit_q && r_hit_err_q) || (w_byp_now && i_bus_err);

    logic        n_v0, n_v1, n_v2, n_e0, n_e1, n_e2;
    logic [23:0] n_a0, n_a1, n_a2;
    logic [ 2:0] n_f0, n_f1, n_f2;
    logic [15:0] n_d0, n_d1, n_d2;
    logic [ 2:0] n_cnt;
    logic        n_if_v, n_if_drop;
    logic [23:0] n_if_adr;
    logic [ 2:0] n_if_fc;
    logic        n_rq_v, n_rq_dem;
    logic [23:0] n_rq_adr;
    logic [ 2:0] n_rq_fc;
    logic        n_nx_v;
    logic [23:0] n_nx_adr;
    logic [ 2:0] n_nx_fc;
    logic        n_allow;
    logic signed [3:0] n_left;
    logic        w_withdraw;

    always_comb begin : NEXT_STATE
        n_v0 = r_v0; n_a0 = r_a0; n_f0 = r_f0; n_e0 = r_e0; n_d0 = r_d0;
        n_v1 = r_v1; n_a1 = r_a1; n_f1 = r_f1; n_e1 = r_e1; n_d1 = r_d1;
        n_v2 = r_v2; n_a2 = r_a2; n_f2 = r_f2; n_e2 = r_e2; n_d2 = r_d2;
        n_if_v = r_if_v; n_if_drop = r_if_drop; n_if_adr = r_if_adr; n_if_fc = r_if_fc;
        n_rq_v = r_rq_v; n_rq_dem = r_rq_dem; n_rq_adr = r_rq_adr; n_rq_fc = r_rq_fc;
        n_nx_v = r_nx_v; n_nx_adr = r_nx_adr; n_nx_fc = r_nx_fc;

        // A hit pops the head.
        if (w_hit) begin
            n_v0 = r_v1; n_a0 = r_a1; n_f0 = r_f1; n_e0 = r_e1; n_d0 = r_d1;
            n_v1 = r_v2; n_a1 = r_a2; n_f1 = r_f2; n_e1 = r_e2; n_d1 = r_d2;
            n_v2 = 1'b0;
        end

        // A read of ours completed: keep its word unless it was dropped.
        if (i_bus_done && r_if_v) begin
            n_if_v = 1'b0;
            if (!r_if_drop) begin
                if (w_byp) begin
                    // Handed straight to the client
                end else if (!n_v0) begin
                    n_v0 = 1'b1; n_a0 = r_if_adr; n_f0 = r_if_fc; n_e0 = i_bus_err; n_d0 = i_bus_rdat;
                end else if (!n_v1) begin
                    n_v1 = 1'b1; n_a1 = r_if_adr; n_f1 = r_if_fc; n_e1 = i_bus_err; n_d1 = i_bus_rdat;
                end else begin
                    n_v2 = 1'b1; n_a2 = r_if_adr; n_f2 = r_if_fc; n_e2 = i_bus_err; n_d2 = i_bus_rdat;
                end
                if (i_bus_err) begin n_nx_v = 1'b0; n_rq_v = 1'b0; end  // Nothing beyond a bad word
            end
        end

        // The arbiter took our request (a demand read made this very state, or the one held):
        // it is now in flight.
        if (i_bus_grant) begin
            n_if_v = 1'b1; n_if_drop = 1'b0;
            n_if_adr = w_miss ? w_req_adr : r_rq_adr;
            n_if_fc  = w_miss ? w_req_fc  : r_rq_fc;
            n_rq_v = 1'b0;
        end

        // Stopped: withdraw a read-ahead that wasn't granted. A failed data cycle withdraws
        // any read.
        w_withdraw = r_rq_v && !i_bus_grant && ((!r_rq_dem && w_noahead) || w_kill);
        if (w_withdraw) begin
            n_rq_v = 1'b0;
            n_nx_adr = r_rq_adr;
        end

        // A miss flushes everything and demands the word.
        if (w_miss) begin
            n_v0 = 1'b0; n_v1 = 1'b0; n_v2 = 1'b0;
            if (!i_bus_grant) begin
                if (n_if_v) n_if_drop = 1'b1;
                n_rq_v = 1'b1; n_rq_dem = 1'b1; n_rq_adr = w_req_adr; n_rq_fc = w_req_fc;
            end
            n_nx_v = 1'b1; n_nx_adr = w_req_adr + 24'd2; n_nx_fc = w_req_fc;
        end

        if (i_sup) n_nx_fc[2] = 1'b1;

        // Read ahead, up to the limit.
        n_cnt   = {2'b0, n_v0} + {2'b0, n_v1} + {2'b0, n_v2} + {2'b0, n_if_v && !n_if_drop};
        n_left  = $signed(i_lim_adr[4:1] - n_nx_adr[4:1]);
        n_allow = !w_noahead && !w_kill && n_nx_v && !n_rq_v && !w_miss &&
                  (n_left > 4'sd0) && (n_cnt < 3'd3);
        if (n_allow) begin
            n_rq_v = 1'b1; n_rq_dem = 1'b0; n_rq_adr = n_nx_adr; n_rq_fc = n_nx_fc;
            n_nx_adr = n_nx_adr + 24'd2;
        end
    end : NEXT_STATE

    always_ff @(posedge i_clk or negedge i_rst_n) begin : STATE
        if (!i_rst_n) begin
            r_v0 <= 1'b0; r_a0 <= '0; r_f0 <= '0; r_e0 <= 1'b0; r_d0 <= '0;
            r_v1 <= 1'b0; r_a1 <= '0; r_f1 <= '0; r_e1 <= 1'b0; r_d1 <= '0;
            r_v2 <= 1'b0; r_a2 <= '0; r_f2 <= '0; r_e2 <= 1'b0; r_d2 <= '0;
            r_if_v <= 1'b0; r_if_drop <= 1'b0; r_if_adr <= '0; r_if_fc <= '0;
            r_rq_v <= 1'b0; r_rq_dem <= 1'b0; r_rq_adr <= '0; r_rq_fc <= '0;
            r_nx_v <= 1'b0; r_nx_adr <= '0; r_nx_fc <= '0;
            r_c_v <= 1'b0; r_c_adr <= '0; r_c_fc <= '0;
            r_kill <= 1'b0;
            r_hit_q <= 1'b0; r_hit_err_q <= 1'b0; r_hit_dat_q <= '0;
        end else if (i_ce) begin
            r_v0 <= n_v0; r_a0 <= n_a0; r_f0 <= n_f0; r_e0 <= n_e0; r_d0 <= n_d0;
            r_v1 <= n_v1; r_a1 <= n_a1; r_f1 <= n_f1; r_e1 <= n_e1; r_d1 <= n_d1;
            r_v2 <= n_v2; r_a2 <= n_a2; r_f2 <= n_f2; r_e2 <= n_e2; r_d2 <= n_d2;
            r_if_v <= n_if_v; r_if_drop <= n_if_drop; r_if_adr <= n_if_adr; r_if_fc <= n_if_fc;
            r_rq_v <= n_rq_v; r_rq_dem <= n_rq_dem; r_rq_adr <= n_rq_adr; r_rq_fc <= n_rq_fc;
            r_nx_v <= n_nx_v; r_nx_adr <= n_nx_adr; r_nx_fc <= n_nx_fc;
            if (w_old_v && (w_hit || w_byp) && i_req) begin
                // The old request is answered now; the next one is looked at next state.
                r_c_v   <= 1'b1;
                r_c_adr <= i_adr;
                r_c_fc  <= i_fc;
            end else begin
                r_c_v   <= w_req_v && !w_hit && !w_byp;
                r_c_adr <= w_req_adr;
                r_c_fc  <= w_req_fc;
            end
            r_kill      <= w_kill;
            r_hit_q     <= w_hit;
            r_hit_err_q <= r_e0;
            r_hit_dat_q <= r_d0;
        end
    end : STATE

    // Unread: the address bits the limit is not compared by.
    logic w_unused;
    assign w_unused = &{1'b0, i_lim_adr[23:5], i_lim_adr[0], w_seq_adr[23:5], w_seq_adr[0]};

endmodule : mot_68000_prefetch
`default_nettype wire
