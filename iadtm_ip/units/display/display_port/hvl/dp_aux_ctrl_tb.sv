//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dp_aux_ctrl_tb.sv
//  Module:      dp_aux_ctrl_tb
//  Description:
//      Self-checking bench for dp_aux_ctrl against dp_aux_sink_model on a shared AUX pair.
//        T1   native write: the frame on the wire (16 SYNC edges, 1 Mbit/s, 2.5 UI START,
//             duration), the request the sink decoded, the register it wrote.
//        T2   native read of 4 bytes, and its frame duration.
//        T3   16-byte write and read back (the longest transaction).
//        T4   I2C-over-AUX: address-only write, word-address write, MOT reads that continue
//             through the EDID, a read from an absent device (I2C NACK).
//        T5   NACK is final: one request, no retry.
//        T6   DEFER: re-sent until ACK, and DEFER after 7 retries.
//        T7   No reply: re-sent after the timeout, same request each time, TIMEOUT after 3
//             retries.
//        T8   Malformed reply (cut short, or an early SYNC edge): retried, then ERROR.
//        T9   Sink bit period 20 % fast and slow, reply latency just inside the timeout.
//        T10  Back-to-back requests, 1 us of idle line after each reply.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module dp_aux_ctrl_tb;

    //-------------------------------------------------------------------------------
    // Scoreboard
    //-------------------------------------------------------------------------------
    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic check(input string name, input bit ok);
        if (ok) pass_cnt++;
        else begin
            fail_cnt++;
            $display("FAIL: %s  (t=%0t)", name, $time);
        end
    endtask

    //-------------------------------------------------------------------------------
    // DUT and sink on a shared pair
    //-------------------------------------------------------------------------------
    logic         clk   = 1'b0;
    logic         rst_n = 1'b0;
    logic         req_valid = 1'b0;
    wire          req_ready;
    logic [3:0]   req_cmd   = 4'h0;
    logic [19:0]  req_addr  = 20'h0;
    logic [4:0]   req_len   = 5'd0;
    logic [127:0] req_wdata = 128'd0;
    wire          done;
    wire  [2:0]   status;
    wire  [4:0]   rlen;
    wire  [127:0] rdata;
    wire          aux_oe;
    wire          aux_tx;
    tri           aux_p;
    tri           aux_n;

    always #5 clk = ~clk;

    assign aux_p = aux_oe ?  aux_tx : 1'bz;
    assign aux_n = aux_oe ? ~aux_tx : 1'bz;
    pulldown pd_p (aux_p);
    pulldown pd_n (aux_n);

    dp_aux_ctrl
    #(  .CLK_KHZ ( 100_000 ))
    dut
    (   .clk         ( clk       ),
        .rst_n       ( rst_n     ),
        .i_req_valid ( req_valid ),
        .o_req_ready ( req_ready ),
        .i_req_cmd   ( req_cmd   ),
        .i_req_addr  ( req_addr  ),
        .i_req_len   ( req_len   ),
        .i_req_wdata ( req_wdata ),
        .o_done      ( done      ),
        .o_status    ( status    ),
        .o_rlen      ( rlen      ),
        .o_rdata     ( rdata     ),
        .o_aux_oe    ( aux_oe    ),
        .o_aux_tx    ( aux_tx    ),
        .i_aux_p     ( aux_p     ),
        .i_aux_n     ( aux_n     ));

    dp_aux_sink_model u_sink
    (   .aux_p       ( aux_p     ),
        .aux_n       ( aux_n     ),
        .clk         ( clk       ),
        .i_lane0_sym ( 10'h000   ),
        .i_lane1_sym ( 10'h000   ),
        .i_lane2_sym ( 10'h000   ),
        .i_lane3_sym ( 10'h000   ));

    //-------------------------------------------------------------------------------
    // Transaction helper: one request, wait for the completion pulse
    //-------------------------------------------------------------------------------
    int           done_cnt   = 0;
    int           res_status = 0;
    int           res_rlen   = 0;
    logic [127:0] res_rdata  = 128'd0;

    always @(posedge clk) begin
        if (done) begin
            done_cnt   = done_cnt + 1;
            res_status = int'(status);
            res_rlen   = int'(rlen);
            res_rdata  = rdata;
        end
    end

    task automatic xact(input logic [3:0] cmd, input logic [19:0] addr, input int len,
                        input logic [127:0] wd);
        int n0;
        int guard;
        begin
            n0 = done_cnt;
            @(negedge clk);
            req_cmd   = cmd;
            req_addr  = addr;
            req_len   = 5'(len);
            req_wdata = wd;
            req_valid = 1'b1;
            @(negedge clk);
            req_valid = 1'b0;
            guard = 0;
            while (done_cnt == n0 && guard < 600_000) begin
                @(posedge clk);
                guard = guard + 1;
            end
            if (guard >= 600_000) begin
                $display("FAIL: transaction never completed (t=%0t)", $time);
                $fatal(1, "dp_aux_ctrl_tb: transaction timeout");
            end
        end
    endtask

    logic [127:0] wpat;
    logic [127:0] exp_d;
    int           n_before;
    time          t_start;

    initial begin : MAIN
        $timeformat(-9, 0, " ns", 8);
        $display("---- dp_aux_ctrl bench ----");
        repeat (6) @(posedge clk);
        rst_n = 1'b1;
        repeat (6) @(posedge clk);
        check("reset: ready", req_ready === 1'b1);
        check("reset: line idle", aux_p === 1'b0 && aux_n === 1'b0);

        //===========================================================================
        // T1: native write of one byte
        //===========================================================================
        xact(4'h8, 20'h00100, 1, 128'h0A);
        check("T1 status ACK",             res_status == 0);
        check("T1 sink saw one request",   u_sink.log_n == 1);
        check("T1 command is native write", u_sink.log_cmd[0] == 4'h8);
        check("T1 address",                u_sink.log_addr[0] == 20'h00100);
        check("T1 length",                 u_sink.log_len[0] == 1);
        check("T1 data",                   u_sink.log_data[0][7:0] == 8'h0A);
        check("T1 sink wrote the register", u_sink.dpcd[16'h100] == 8'h0A);
        check("T1 SYNC is 16 edges",       u_sink.m_nsync == 16);
        check("T1 bit period is 1 us",     u_sink.m_ui > 999.9 && u_sink.m_ui < 1000.1);
        check("T1 START edge is 2.5 UI after the last SYNC edge",
              u_sink.m_sync_end > 2499.9 && u_sink.m_sync_end < 2500.1);
        check("T1 frame lasts 124 half-bits (62 us)",
              u_sink.m_dur > 61999.0 && u_sink.m_dur < 62001.0);
        check("T1 rlen is 0",              res_rlen == 0);
        check("T1 ready again",            req_ready === 1'b1);

        //===========================================================================
        // T2: native read of 4 bytes (DPCD 0x000-0x003)
        //===========================================================================
        xact(4'h9, 20'h00000, 4, 128'd0);
        check("T2 status ACK",             res_status == 0);
        check("T2 rlen is 4",              res_rlen == 4);
        check("T2 data = DPCD 0x000-3",    res_rdata[31:0] == 32'h0044_1412);
        check("T2 command is native read", u_sink.log_cmd[1] == 4'h9);
        check("T2 frame lasts 108 half-bits (54 us)",
              u_sink.m_dur > 53999.0 && u_sink.m_dur < 54001.0);
        check("T2 unread bytes are 0",     res_rdata[127:32] == 96'd0);

        //===========================================================================
        // T3: 16-byte write, read back
        //===========================================================================
        for (int k = 0; k < 16; k++) wpat[8 * k +: 8] = 8'((k * 17 + 3) & 255);
        xact(4'h8, 20'h00300, 16, wpat);
        check("T3 write ACK",              res_status == 0);
        check("T3 sink got 16 bytes",      u_sink.log_len[2] == 16 && u_sink.log_data[2] == wpat);
        check("T3 sink wrote 0x300-0x30F", u_sink.dpcd[16'h300] == 8'h03 && u_sink.dpcd[16'h30F] == 8'((15 * 17 + 3) & 255));
        xact(4'h9, 20'h00300, 16, 128'd0);
        check("T3 read ACK",               res_status == 0);
        check("T3 rlen is 16",             res_rlen == 16);
        check("T3 read data matches",      res_rdata == wpat);

        //===========================================================================
        // T4: I2C-over-AUX to the EDID at 0x50
        //===========================================================================
        n_before = u_sink.log_n;
        xact(4'h4, 20'h00050, 0, 128'd0);                       // write + MOT, address only
        check("T4 address-only ACK",       res_status == 0);
        check("T4 address-only has no length", u_sink.log_len[n_before] == 0);
        check("T4 address-only frame lasts 92 half-bits (46 us)",
              u_sink.m_dur > 45999.0 && u_sink.m_dur < 46001.0);
        xact(4'h4, 20'h00050, 1, 128'h10);                      // write + MOT, word address 0x10
        check("T4 word-address write ACK", res_status == 0);
        for (int k = 0; k < 8; k++) exp_d[8 * k +: 8] = u_sink.edid[16 + k];
        xact(4'h5, 20'h00050, 8, 128'd0);                       // read + MOT
        check("T4 first read ACK",         res_status == 0 && res_rlen == 8);
        check("T4 first read is EDID[0x10..0x17]", res_rdata[63:0] == exp_d[63:0]);
        for (int k = 0; k < 8; k++) exp_d[8 * k +: 8] = u_sink.edid[24 + k];
        xact(4'h1, 20'h00050, 8, 128'd0);                       // read, end of transaction
        check("T4 second read continues", res_status == 0 && res_rdata[63:0] == exp_d[63:0]);
        xact(4'h1, 20'h00051, 1, 128'd0);                       // no device at 0x51
        check("T4 absent device is an I2C NACK", res_status == 1);
        check("T4 NACK returns no data",   res_rlen == 0);
        // The EDID header and checksum the sink serves
        xact(4'h4, 20'h00050, 1, 128'h00);
        xact(4'h1, 20'h00050, 8, 128'd0);
        check("T4 EDID header",            res_rdata[63:0] == 64'h00FF_FFFF_FFFF_FF00);

        //===========================================================================
        // T5: a NACK is final
        //===========================================================================
        n_before = u_sink.log_n;
        u_sink.nack_n = 1;
        xact(4'h8, 20'h00100, 1, 128'h06);
        check("T5 status NACK",            res_status == 1);
        check("T5 one request, no retry",  u_sink.log_n == n_before + 1);
        check("T5 the sink logged a NACK", u_sink.log_reply[n_before] == 1);
        check("T5 the register was not written", u_sink.dpcd[16'h100] == 8'h0A);

        //===========================================================================
        // T6: DEFER
        //===========================================================================
        n_before = u_sink.log_n;
        u_sink.defer_n = 3;
        xact(4'h8, 20'h00100, 1, 128'h06);
        check("T6 ACK after 3 DEFERs",     res_status == 0);
        check("T6 four requests",          u_sink.log_n == n_before + 4);
        check("T6 replies: DEFER x3, ACK",
              u_sink.log_reply[n_before] == 2 && u_sink.log_reply[n_before + 1] == 2 &&
              u_sink.log_reply[n_before + 2] == 2 && u_sink.log_reply[n_before + 3] == 0);
        check("T6 the register was written once, at the ACK", u_sink.dpcd[16'h100] == 8'h06);
        check("T6 same request each time",
              u_sink.log_addr[n_before] == u_sink.log_addr[n_before + 3] &&
              u_sink.log_data[n_before] == u_sink.log_data[n_before + 3]);
        check("T6 each re-send waited the 50 us DEFER delay",
              u_sink.log_t[n_before + 1] - u_sink.log_t[n_before] > 155000.0 &&
              u_sink.log_t[n_before + 1] - u_sink.log_t[n_before] < 175000.0);
        n_before = u_sink.log_n;
        u_sink.defer_n = 20;
        xact(4'h8, 20'h00100, 1, 128'h0A);
        check("T6 DEFER after the 7th retry", res_status == 2);
        check("T6 eight requests (1 + 7 retries)", u_sink.log_n == n_before + 8);
        check("T6 the register was not written", u_sink.dpcd[16'h100] == 8'h06);
        u_sink.defer_n = 0;

        //===========================================================================
        // T7: no reply
        //===========================================================================
        n_before = u_sink.log_n;
        u_sink.drop_n = 2;
        t_start = $time;
        xact(4'h9, 20'h00000, 2, 128'd0);
        check("T7 ACK on the 3rd try",     res_status == 0 && res_rlen == 2);
        check("T7 three requests",         u_sink.log_n == n_before + 3);
        check("T7 same request each time",
              u_sink.log_cmd[n_before] == u_sink.log_cmd[n_before + 2] &&
              u_sink.log_addr[n_before] == u_sink.log_addr[n_before + 2] &&
              u_sink.log_len[n_before] == u_sink.log_len[n_before + 2]);
        check("T7 each re-send waited for the 400 us timeout",
              u_sink.log_t[n_before + 1] - u_sink.log_t[n_before] > 400000.0 &&
              u_sink.log_t[n_before + 1] - u_sink.log_t[n_before] < 520000.0);
        n_before = u_sink.log_n;
        u_sink.drop_n = 10;
        xact(4'h9, 20'h00000, 2, 128'd0);
        check("T7 timeout after 3 retries", res_status == 3);
        check("T7 four requests",          u_sink.log_n == n_before + 4);
        u_sink.drop_n = 0;

        //===========================================================================
        // T8: malformed reply
        //===========================================================================
        n_before = u_sink.log_n;
        u_sink.bad_n = 4;
        xact(4'h9, 20'h00000, 2, 128'd0);
        check("T8 ERROR after 3 retries",  res_status == 4);
        check("T8 four requests",          u_sink.log_n == n_before + 4);
        u_sink.bad_n = 0;
        n_before = u_sink.log_n;
        u_sink.bad_n = 1;
        xact(4'h9, 20'h00000, 2, 128'd0);
        check("T8 ACK after one bad reply", res_status == 0 && res_rlen == 2);
        check("T8 two requests",           u_sink.log_n == n_before + 2);
        n_before = u_sink.log_n;
        u_sink.bad_sync_n = 1;
        xact(4'h9, 20'h00000, 2, 128'd0);
        check("T8 a reply with an early SYNC edge is retried", u_sink.log_n == n_before + 2);
        check("T8 ACK on the retry",       res_status == 0 && res_rdata[15:0] == 16'h1412);

        //===========================================================================
        // T9: sink bit period and latency
        //===========================================================================
        u_sink.ui_ns = 900;
        xact(4'h9, 20'h00300, 16, 128'd0);
        check("T9 fast sink (900 ns): ACK, data", res_status == 0 && res_rlen == 16 && res_rdata == wpat);
        u_sink.ui_ns = 1100;
        xact(4'h9, 20'h00300, 16, 128'd0);
        check("T9 slow sink (1100 ns): ACK, data", res_status == 0 && res_rlen == 16 && res_rdata == wpat);
        u_sink.ui_ns = 800;
        xact(4'h9, 20'h00300, 16, 128'd0);
        check("T9 fast sink (800 ns): ACK, data", res_status == 0 && res_rlen == 16 && res_rdata == wpat);
        u_sink.ui_ns = 1200;
        xact(4'h9, 20'h00300, 16, 128'd0);
        check("T9 slow sink (1200 ns): ACK, data", res_status == 0 && res_rlen == 16 && res_rdata == wpat);
        u_sink.ui_ns = 1000;
        u_sink.reply_delay_ns = 350_000;
        n_before = u_sink.log_n;
        xact(4'h9, 20'h00300, 16, 128'd0);
        check("T9 reply at 350 us is not a timeout", res_status == 0 && u_sink.log_n == n_before + 1);
        u_sink.reply_delay_ns = 20_000;

        //===========================================================================
        // T10: back-to-back requests
        //===========================================================================
        n_before = u_sink.log_n;
        u_sink.min_gap_ns = 1.0e9;
        for (int k = 0; k < 8; k++) begin
            xact(4'h9, 20'h00000, 2, 128'd0);
            check($sformatf("T10 read %0d: ACK, data", k), res_status == 0 && res_rdata[15:0] == 16'h1412);
        end
        check("T10 eight requests, none lost", u_sink.log_n == n_before + 8);
        check("T10 no undecodable frames",   u_sink.n_bad_frames == 0);
        check("T10 the line idles 1 us or more after each reply", u_sink.min_gap_ns >= 1000.0);

        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: dp_aux_ctrl_tb");
        else               $fatal(1, "FAIL: dp_aux_ctrl_tb (%0d checks)", fail_cnt);
        $finish;
    end : MAIN

    initial begin : WATCHDOG
        #200_000_000;
        $fatal(1, "FAIL: dp_aux_ctrl_tb timeout");
    end : WATCHDOG

endmodule : dp_aux_ctrl_tb
`default_nettype wire
