//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dp_aux_sink_model.sv
//  Module:      dp_aux_sink_model
//  Description:
//      Behavioral DisplayPort sink for benches (needs a timing-capable simulator, not
//      synthesizable). It sits on the AUX pair with the source, decodes each request, and
//      replies:
//
//        - Request decode: every pair edge is time-stamped and the frame is decoded after
//          the line goes idle, from the SYNC spacing (the bit period), the START
//          violation and a two-point sample of each bit cell. This is a different method
//          from dp_aux_ctrl's edge classifier, so the two check each other. It also
//          measures SYNC length, bit period, START length and frame duration.
//        - DPCD: 2 KB of registers. Capabilities (revision, rate, lanes, TPS3, read
//          interval) come from the sink_* knobs. The lane status and adjust-request bytes
//          (0x202-0x207) are computed on each read from the link settings the source has
//          written and the main-link symbols it is sending. A lane gets CR_DONE when the
//          rate and lane count are acceptable, the pattern field matches what the lane
//          carries (TPS1 = D10.2, TPS2 / TPS3 = K28.5) and the swing reaches need_vs; it
//          gets EQ_DONE when it also has CR_DONE, the pre-emphasis reaches need_pe and the
//          rate is within eq_max_rate. While a lane falls short the sink asks for one more
//          level of swing (or pre-emphasis), as a real sink does.
//        - I2C-over-AUX: an EDID ROM at I2C address 0x50, word address in the first write.
//        - Faults: serve skip_n requests normally, then drop_n (no reply), defer_n (DEFER)
//          and nack_n (NACK) requests; bad_n replies are cut short. reply_delay_ns and ui_ns
//          set the reply latency and bit period.
//
//      Every request is logged: command, address, length, write data, time, the pattern
//      field and the reply. The bench sets the knobs and reads the log by hierarchical
//      reference. Call reset_sink() before each scenario, with the AUX line idle.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module dp_aux_sink_model
(   //--------------------------------------//-------------------------------------------
    // AUX pair                             // Descriptions
    //--------------------------------------//-------------------------------------------
    inout  wire        aux_p,               // AUX positive (the bench pulls it down)
    inout  wire        aux_n,               // AUX negative (the bench pulls it down)
    //--------------------------------------//-------------------------------------------
    // Main link, as seen by the sink       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        clk,                 // Link clock: one symbol per lane per clock
    input  wire [9:0]  i_lane0_sym,         // Lane 0 symbol ({j..a}, a first)
    input  wire [9:0]  i_lane1_sym,         // Lane 1 symbol
    input  wire [9:0]  i_lane2_sym,         // Lane 2 symbol
    input  wire [9:0]  i_lane3_sym          // Lane 3 symbol
);

    //-----------------------------------------------------------------------------------
    // Constants
    //-----------------------------------------------------------------------------------
    localparam real        UI_NOM  = 1000.0;     // nominal AUX unit interval (1 Mbit/s), ns
    localparam logic [9:0] SYM_D10_2  = 10'h2AA; // D10.2, either running disparity
    localparam logic [9:0] SYM_K28_5N = 10'h17C; // K28.5 at RD-
    localparam logic [9:0] SYM_K28_5P = 10'h283; // K28.5 at RD+

    //-----------------------------------------------------------------------------------
    // Knobs (the bench writes these)
    //-----------------------------------------------------------------------------------
    int  ui_ns;              // Bit period of the sink's own frames, ns (even)
    int  reply_delay_ns;     // From the request's end to the reply's first edge
    int  skip_n;             // Requests served before the faults below begin
    int  drop_n;             // Then this many get no reply
    int  defer_n;            // ... this many get DEFER
    int  nack_n;             // ... this many get NACK
    int  bad_n;              // Replies to cut short (a bit count that is not a byte multiple)
    int  bad_sync_n;         // Replies whose SYNC has one rising edge only 0.7 UI after the last
    int  sink_max_rate;      // DPCD 0x001
    int  sink_max_lanes;     // DPCD 0x002[4:0]
    bit  sink_tps3;          // DPCD 0x002[6]
    int  sink_rd_interval;   // DPCD 0x00E
    int  need_vs [0:3];      // Voltage swing a lane needs for clock recovery
    int  need_pe [0:3];      // Pre-emphasis a lane needs for equalisation
    int  cr_max_rate;        // Highest LINK_BW_SET code at which clock recovery locks
    int  eq_max_rate;        // Highest LINK_BW_SET code at which equalisation completes
    bit  align_never;        // 1 = INTERLANE_ALIGN_DONE is never set
    bit  adj_hold;           // 1 = the adjust requests repeat the current levels
    bit  adj_osc;            // 1 = the requested swing alternates 2, 1, 2, 1, ... on each status read

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    logic [7:0]   dpcd [0:2047];
    logic [7:0]   edid [0:127];
    int           edid_ptr;
    logic [47:0]  last_status;        // Last status computed while a pattern was selected
    bit           osc_flip;           // Which swing adj_osc asks for next

    // Request log
    int           log_n;
    logic [3:0]   log_cmd   [0:1023];
    logic [19:0]  log_addr  [0:1023];
    int           log_len   [0:1023];
    logic [127:0] log_data  [0:1023];
    real          log_t     [0:1023];   // Frame start, ns
    int           log_pat   [0:1023];   // TRAINING_PATTERN_SET[3:0] when it arrived
    int           log_reply [0:1023];   // 0 ACK, 1 NACK, 2 DEFER, 3 dropped
    int           n_bad_frames;         // Frames that did not decode to a request (cleared by reset_sink)
    int           n_bad_total = 0;      // The same count since time 0

    // Measurements of the last request frame
    int           m_nsync;              // SYNC rising edges
    real          m_ui;                 // Bit period from the SYNC spacing, ns
    real          m_sync_end;           // Last SYNC edge to the START edge, ns
    real          m_dur;                // Line valid, first to last, ns
    real          t_rel      = 0.0;     // When the sink last released the line, ns
    real          min_gap_ns = 1.0e9;   // Shortest idle time seen between a reply and the next request, ns

    // Request and reply bytes
    logic [7:0]   req_b [0:31];
    int           req_n;
    logic [7:0]   rep_b [0:31];

    //-----------------------------------------------------------------------------------
    // Line drive and sensing
    //-----------------------------------------------------------------------------------
    logic r_oe  = 1'b0;
    logic r_lvl = 1'b0;
    assign aux_p = r_oe ?  r_lvl : 1'bz;
    assign aux_n = r_oe ? ~r_lvl : 1'bz;

    wire w_valid = (aux_p === 1'b1 && aux_n === 1'b0) || (aux_p === 1'b0 && aux_n === 1'b1);
    wire w_lvl   = w_valid && (aux_p === 1'b1);

    // Edge recorder: the level changes of one frame, with their times
    real  e_t [0:4095];
    bit   e_l [0:4095];
    int   e_n    = 0;
    bit   rec_en = 1'b1;           // 0 while the sink transmits
    real  f_t0   = 0.0;
    real  f_t1   = 0.0;

    always @(posedge w_valid) begin
        if (rec_en) begin
            if (t_rel > 0.0 && ($realtime - t_rel) < min_gap_ns) min_gap_ns = $realtime - t_rel;
            e_n  = 0;
            f_t0 = $realtime;
        end
    end

    always @(w_lvl) begin
        if (rec_en && e_n < 4096) begin
            e_t[e_n] = $realtime;
            e_l[e_n] = w_lvl;
            e_n      = e_n + 1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Main-link pattern detection
    //-----------------------------------------------------------------------------------
    wire [9:0] w_sym [0:3];
    assign w_sym[0] = i_lane0_sym;
    assign w_sym[1] = i_lane1_sym;
    assign w_sym[2] = i_lane2_sym;
    assign w_sym[3] = i_lane3_sym;

    int d10_cnt  [0:3];            // Consecutive D10.2 symbols per lane
    int k285_cnt [0:3];            // Consecutive K28.5 symbols per lane

    always @(posedge clk) begin
        for (int i = 0; i < 4; i++) begin
            if (w_sym[i] === SYM_D10_2) begin
                if (d10_cnt[i] < 1000) d10_cnt[i] <= d10_cnt[i] + 1;
                k285_cnt[i] <= 0;
            end
            else if (w_sym[i] === SYM_K28_5N || w_sym[i] === SYM_K28_5P) begin
                if (k285_cnt[i] < 1000) k285_cnt[i] <= k285_cnt[i] + 1;
                d10_cnt[i] <= 0;
            end
            else begin
                d10_cnt[i]  <= 0;
                k285_cnt[i] <= 0;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Reset and DPCD initialisation
    //-----------------------------------------------------------------------------------
    task automatic init_dpcd();
        int sum;
        begin
            for (int i = 0; i < 2048; i++) dpcd[i] = 8'h00;
            dpcd[16'h000] = 8'h12;
            dpcd[16'h001] = 8'(sink_max_rate);
            dpcd[16'h002] = {1'b0, sink_tps3, 1'b0, 5'(sink_max_lanes)};
            dpcd[16'h004] = 8'h01;
            dpcd[16'h006] = 8'h01;
            dpcd[16'h00E] = 8'(sink_rd_interval);
            sum = 0;
            for (int i = 0; i < 127; i++) begin
                edid[i] = (i == 0 || i == 7) ? 8'h00 : (i < 7) ? 8'hFF : 8'((i * 7 + 3) & 255);
                sum = sum + int'(edid[i]);
            end
            edid[127] = 8'((256 - (sum % 256)) % 256);
            edid_ptr    = 0;
            last_status = 48'd0;
        end
    endtask

    task automatic reset_sink();
        begin
            ui_ns            = 1000;
            reply_delay_ns   = 20000;
            skip_n           = 0;
            drop_n           = 0;
            defer_n          = 0;
            nack_n           = 0;
            bad_n            = 0;
            bad_sync_n       = 0;
            sink_max_rate    = 8'h14;
            sink_max_lanes   = 4;
            sink_tps3        = 1'b1;
            sink_rd_interval = 0;
            cr_max_rate      = 8'h14;
            eq_max_rate      = 8'h14;
            align_never      = 1'b0;
            adj_hold         = 1'b0;
            adj_osc          = 1'b0;
            osc_flip         = 1'b0;
            for (int i = 0; i < 4; i++) begin
                need_vs[i] = 0;
                need_pe[i] = 0;
            end
            log_n        = 0;
            n_bad_frames = 0;
            init_dpcd();
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Lane status (0x202-0x207), from the link settings and the main-link symbols
    //-----------------------------------------------------------------------------------
    function automatic logic [47:0] calc_status();
        logic [7:0] s [0:5];
        int  pat, rate, lanes_set, vs, pe, avs, ape, sh;
        bit  act, rate_ok, pat_ok, cr, eq, all_eq;
        begin
            for (int k = 0; k < 6; k++) s[k] = 8'h00;
            pat       = int'(dpcd[16'h102][3:0]);
            rate      = int'(dpcd[16'h100]);
            lanes_set = int'(dpcd[16'h101][4:0]);
            all_eq    = 1'b1;
            for (int i = 0; i < 4; i++) begin
                vs  = int'(dpcd[16'h103 + i][1:0]);
                pe  = int'(dpcd[16'h103 + i][4:3]);
                sh  = (i % 2) * 4;
                act = (i < lanes_set);
                rate_ok = (rate != 0) && (rate <= int'(dpcd[16'h001])) && (rate <= cr_max_rate) &&
                          (lanes_set != 0) && (lanes_set <= int'(dpcd[16'h002][4:0]));
                pat_ok = (pat == 1)                 ? (d10_cnt[i]  >= 8) :
                         (pat == 2 || pat == 3)     ? (k285_cnt[i] >= 8) : 1'b0;
                cr = act && rate_ok && pat_ok && (vs >= need_vs[i]);
                eq = cr && (pat == 2 || pat == 3) && (pe >= need_pe[i]) && (rate <= eq_max_rate);
                if (act && !eq) all_eq = 1'b0;
                avs = vs;
                ape = pe;
                if (act && !cr)                                   avs = (vs < 3) ? vs + 1 : 3;
                if (act && cr && !eq && (pat == 2 || pat == 3))   ape = (pe < 3) ? pe + 1 : 3;
                if (adj_osc && act && !cr)                        avs = osc_flip ? 1 : 2;
                if (adj_hold) begin
                    avs = vs;
                    ape = pe;
                end
                if (act) begin
                    s[i / 2][sh]         = cr;
                    s[i / 2][sh + 1]     = eq;
                    s[i / 2][sh + 2]     = eq;
                    s[4 + i / 2][sh +: 2]     = 2'(avs);
                    s[4 + i / 2][sh + 2 +: 2] = 2'(ape);
                end
            end
            s[2][0] = all_eq && (lanes_set != 0) && !align_never;
            calc_status = {s[5], s[4], s[3], s[2], s[1], s[0]};
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Frame decode: from the recorded edges to bytes
    //-----------------------------------------------------------------------------------
    function automatic bit lvl_at(input real t);
        bit r;
        begin
            r = 1'b0;
            for (int i = 0; i < e_n; i++) if (e_t[i] <= t) r = e_l[i];
            lvl_at = r;
        end
    endfunction

    task automatic decode_frame(output bit ok);
        real  t_first, t_prev, t_r0, ui, t_c;
        int   nsync, nb;
        bit   first, second, done;
        logic [7:0] sh;
        begin
            ok     = 1'b0;
            req_n  = 0;
            nsync  = 0;
            t_r0   = -1.0;
            t_prev = -1.0;
            t_first = 0.0;
            for (int i = 0; i < e_n; i++) begin
                if (e_l[i] && t_r0 < 0.0) begin                 // a rising edge
                    if (t_prev < 0.0) begin
                        t_first = e_t[i];
                        t_prev  = e_t[i];
                        nsync   = 1;
                    end
                    else if (e_t[i] - t_prev < 1.5 * UI_NOM) begin
                        nsync  = nsync + 1;
                        t_prev = e_t[i];
                    end
                    else t_r0 = e_t[i];                          // the START violation ends
                end
            end
            m_nsync = nsync;
            if (t_r0 >= 0.0 && nsync >= 8) begin
                ui         = (t_prev - t_first) / (nsync - 1);
                t_c        = t_r0 + 2.0 * ui;                    // 4 half-bits after the START edge
                m_ui       = ui;
                m_sync_end = t_r0 - t_prev;
                m_dur      = f_t1 - f_t0;
                nb   = 0;
                sh   = 8'h00;
                done = 1'b0;
                for (int k = 0; k < 168 && !done; k++) begin
                    first  = lvl_at(t_c + k * ui + 0.25 * ui);
                    second = lvl_at(t_c + k * ui + 0.75 * ui);
                    if (first == second) done = 1'b1;           // STOP: no mid-bit transition
                    else begin
                        sh = {sh[6:0], first};
                        nb = nb + 1;
                        if (nb % 8 == 0 && req_n < 32) begin
                            req_b[req_n] = sh;
                            req_n        = req_n + 1;
                        end
                    end
                end
                ok = done && (nb % 8 == 0) && (nb >= 24) && (req_n <= 20);
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Reply: SYNC, START, bytes, STOP
    //-----------------------------------------------------------------------------------
    /* verilator lint_off ZERODLY */
    task automatic tx_reply(input int nbits);
        int hb;
        bit dmg;
        begin
            hb     = ui_ns / 2;
            dmg    = (bad_sync_n > 0);
            if (dmg) bad_sync_n = bad_sync_n - 1;
            rec_en = 1'b0;
            #(reply_delay_ns);
            r_oe  = 1'b1;
            r_lvl = 1'b0;
            for (int i = 0; i < 16; i++) begin                  // SYNC: 16 zeros (low, high)
                if (dmg && i == 5) begin                        // rise 0.7 UI after the last one
                    r_lvl = 1'b0; #(hb * 2 / 5);
                    r_lvl = 1'b1; #(hb * 7 / 10);
                end
                else if (dmg && i == 6) begin                   // then 0.85 UI, then back to 1 UI
                    r_lvl = 1'b0; #(hb);
                    r_lvl = 1'b1; #(hb * 17 / 20);
                end
                else if (dmg && i == 7) begin
                    r_lvl = 1'b0; #(hb * 23 / 20);
                    r_lvl = 1'b1; #(hb);
                end
                else begin
                    r_lvl = 1'b0; #(hb);
                    r_lvl = 1'b1; #(hb);
                end
            end
            r_lvl = 1'b0; #(4 * hb);                            // START: low 4 HB, high 4 HB
            r_lvl = 1'b1; #(4 * hb);
            for (int i = 0; i < nbits; i++) begin               // 1 = high-low, 0 = low-high
                r_lvl = rep_b[i / 8][7 - (i % 8)];
                #(hb);
                r_lvl = ~r_lvl;
                #(hb);
            end
            r_lvl = 1'b1; #(4 * hb);                            // STOP: high 4 HB, then release
            r_oe  = 1'b0;
            r_lvl = 1'b0;
            t_rel = $realtime;
            #1;
            rec_en = 1'b1;
        end
    endtask
    /* verilator lint_on ZERODLY */

    //-----------------------------------------------------------------------------------
    // One request: log it, act on it, reply
    //-----------------------------------------------------------------------------------
    task automatic handle_request();
        logic [3:0]   cmd;
        logic [19:0]  addr;
        logic [127:0] wd;
        logic [47:0]  st;
        int           len, exp_n, action, rep_n, a, nbits;
        bit           is_native, is_write;
        begin
            cmd       = req_b[0][7:4];
            addr      = {req_b[0][3:0], req_b[1], req_b[2]};
            len       = (req_n >= 4) ? int'(req_b[3][3:0]) + 1 : 0;
            is_write  = !cmd[0];
            is_native = cmd[3];
            exp_n     = (len == 0) ? 3 : (is_write ? 4 + len : 4);
            if (req_n != exp_n) begin
                n_bad_frames = n_bad_frames + 1;
                n_bad_total  = n_bad_total + 1;
            end
            else begin
                wd = 128'd0;
                if (is_write && len > 0) for (int k = 0; k < len; k++) wd[8 * k +: 8] = req_b[4 + k];

                if (log_n < 1024) begin
                    log_cmd[log_n]  = cmd;
                    log_addr[log_n] = addr;
                    log_len[log_n]  = len;
                    log_data[log_n] = wd;
                    log_t[log_n]    = f_t0;
                    log_pat[log_n]  = int'(dpcd[16'h102][3:0]);
                end

                if      (skip_n  > 0) begin skip_n  = skip_n  - 1; action = 0; end
                else if (drop_n  > 0) begin drop_n  = drop_n  - 1; action = 3; end
                else if (defer_n > 0) begin defer_n = defer_n - 1; action = 2; end
                else if (nack_n  > 0) begin nack_n  = nack_n  - 1; action = 1; end
                else                  action = 0;

                rep_n    = 1;
                rep_b[0] = 8'h00;
                if (action == 1 || action == 2) begin
                    rep_b[0] = is_native ? {2'b00, 2'(action), 4'b0000} : {2'(action), 6'b000000};
                end
                else if (action == 0) begin
                    if (is_native) begin
                        if (is_write) begin
                            for (int k = 0; k < len; k++) begin
                                a = int'(addr) + k;
                                if (a < 2048) dpcd[a] = wd[8 * k +: 8];
                            end
                            if (int'(addr) <= 16'h102 && int'(addr) + len > 16'h102) last_status = 48'd0;
                        end
                        else begin
                            st = calc_status();
                            osc_flip = !osc_flip;
                            if (dpcd[16'h102][3:0] != 4'd0) last_status = st;
                            else                            st = last_status;
                            for (int k = 0; k < len; k++) begin
                                a = int'(addr) + k;
                                if (a >= 16'h202 && a <= 16'h207) rep_b[1 + k] = st[8 * (a - 16'h202) +: 8];
                                else if (a < 2048)                rep_b[1 + k] = dpcd[a];
                                else                              rep_b[1 + k] = 8'h00;
                            end
                            rep_n = 1 + len;
                        end
                    end
                    else if (addr[6:0] != 7'h50) begin                   // no such I2C device
                        rep_b[0] = {2'b01, 6'b000000};
                    end
                    else if (cmd[1:0] == 2'b00) begin                    // I2C write: word address
                        if (len > 0) edid_ptr = int'(wd[7:0]) % 128;
                    end
                    else if (cmd[1:0] == 2'b01) begin                    // I2C read
                        for (int k = 0; k < len; k++) rep_b[1 + k] = edid[(edid_ptr + k) % 128];
                        edid_ptr = (edid_ptr + len) % 128;
                        rep_n    = 1 + len;
                    end
                end

                if (log_n < 1024) begin
                    log_reply[log_n] = action;
                    log_n            = log_n + 1;
                end

                if (action != 3) begin
                    nbits = 8 * rep_n;
                    if (bad_n > 0) begin
                        bad_n = bad_n - 1;
                        nbits = nbits - 3;
                    end
                    tx_reply(nbits);
                end
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Main loop: wait for a frame, decode it, answer it
    //-----------------------------------------------------------------------------------
    initial begin : SINK_MAIN
        bit ok;
        reset_sink();
        forever begin
            @(posedge w_valid);
            @(negedge w_valid);
            f_t1 = $realtime;
            decode_frame(ok);
            if (ok) handle_request();
            else begin
                n_bad_frames = n_bad_frames + 1;
                n_bad_total  = n_bad_total + 1;
            end
        end
    end : SINK_MAIN

endmodule : dp_aux_sink_model
