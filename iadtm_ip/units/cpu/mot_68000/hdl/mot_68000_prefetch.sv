//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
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
//      Up to three words ahead of the last word served are kept, counting the read in
//      flight: completed words wait in a three-entry FIFO, one read may be in flight,
//      and one more may be requested (held until the arbiter grants it, which is
//      back-to-back with the cycle in flight). Three, because an instruction is committed
//      only when its whole prefix (up to three words) is here: with two, an instruction
//      followed by a three-word one ran past its datasheet time while the third word was
//      read (BUG-037). A request is a hit when it matches the FIFO head's address and function
//      code. When the awaited word is still in flight (or requested) the answer waits
//      for it. Anything else is a miss: the FIFO is flushed, a read in flight is
//      dropped when it ends, and the requested word is fetched at once (a demand read
//      jumps ahead of any read-ahead). A word that ended in /BERR is stored with its
//      error and only reported when it is served, so a read-ahead past the end of
//      memory is harmless unless the program really gets there; read-ahead stops after
//      an error.
//
//      i_hold keeps a second word from being read ahead (the engine has a data cycle or
//      stack operation of its own to run, which must not queue behind it) and withdraws
//      one that has been requested but not granted; i_stop stops all read-ahead (RESET,
//      STOP). Like the real chip's queue, a word read ahead is not refreshed when memory
//      is written afterwards.
//
//  Date:        2026-10-09
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_prefetch
(   //------------------------------------------//---------------------------------------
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
    input  wire  [23:0] i_adr,                  // Byte address (even)
    input  wire  [ 2:0] i_fc,                   // Function code
    output logic        o_done,                 // One-state completion pulse
    output logic        o_err,                  // The word ended in /BERR
    output logic [15:0] o_rdat,                 // The word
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
    input  wire         i_hold,                 // No second word read ahead
    input  wire         i_stop,                 // No read-ahead at all
    input  wire         i_lim_v,                // Read-ahead stops at i_lim_adr (the end of a branch)
    input  wire  [23:0] i_lim_adr               // First address not worth reading ahead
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
    logic        w_byp;                         // The awaited word arrives from the bus now
    logic        r_hit_q, r_hit_err_q;          // Registered answer to a hit
    logic [15:0] r_hit_dat_q;
    logic        w_if_live;                     // The read in flight will deliver a word
    logic [ 2:0] w_cnt;

    logic        w_old_v;                       // A request from an earlier state is still waiting

    assign w_old_v   = r_c_v && !i_cancel;
    assign w_req_v   = w_old_v || i_req;
    assign w_req_adr = w_old_v ? r_c_adr : i_adr;
    assign w_req_fc  = w_old_v ? r_c_fc  : i_fc;
    assign w_if_live = r_if_v && !r_if_drop;
    assign w_hit     = w_req_v && r_v0 && (r_a0 == w_req_adr) && (r_f0 == w_req_fc);
    // The awaited word is first in line behind an empty FIFO: in flight, or requested.
    assign w_wait    = w_req_v && !r_v0 &&
                       ((w_if_live && r_if_adr == w_req_adr && r_if_fc == w_req_fc) ||
                        (!w_if_live && r_rq_v && r_rq_adr == w_req_adr && r_rq_fc == w_req_fc));
    assign w_miss    = w_req_v && !w_hit && !w_wait;
    // A demand read is requested in the state the miss is found, so an idle bus takes it
    // at once (a read-ahead is only requested from the next state).
    assign o_rq_held = r_rq_v;
    assign o_bus_req = r_rq_v || w_miss;
    assign o_bus_adr = w_miss ? w_req_adr : r_rq_adr;
    assign o_bus_fc  = w_miss ? w_req_fc  : r_rq_fc;
    // The word the client waits for (its request is a state old, so it is in its wait
    // state) is the one completing on the bus (strobe in S7): hand it over in that state
    // rather than a state or two later out of the FIFO.
    assign w_byp     = w_old_v && i_bus_done && w_if_live && !r_v0 &&
                       (r_if_adr == w_req_adr) && (r_if_fc == w_req_fc);
    assign o_done    = r_hit_q || w_byp;
    assign o_err     = (r_hit_q && r_hit_err_q) || (w_byp && i_bus_err);
    assign o_rdat    = w_byp ? i_bus_rdat : r_hit_dat_q;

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
                if (i_bus_err) n_nx_v = 1'b0;           // Nothing beyond a bad word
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

        // Hold or stop: withdraw a read-ahead that wasn't granted.
        w_cnt = {2'b0, r_v0} + {2'b0, r_v1} + {2'b0, r_v2} + {2'b0, w_if_live};
        w_withdraw = r_rq_v && !r_rq_dem && !i_bus_grant &&
                     (i_stop || (i_hold && w_cnt != 3'd0) || (i_lim_v && r_rq_adr >= i_lim_adr));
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

        // Read ahead: up to three words beyond the last served, a second only if not held.
        n_cnt   = {2'b0, n_v0} + {2'b0, n_v1} + {2'b0, n_v2} + {2'b0, n_if_v && !n_if_drop};
        n_allow = !i_stop && n_nx_v && !n_rq_v && !w_miss &&
                  !(i_lim_v && n_nx_adr >= i_lim_adr) &&
                  (n_cnt < 3'd3) && (n_cnt == 3'd0 || !i_hold);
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
            r_hit_q     <= w_hit;
            r_hit_err_q <= r_e0;
            r_hit_dat_q <= r_d0;
        end
    end : STATE

endmodule : mot_68000_prefetch
`default_nettype wire
