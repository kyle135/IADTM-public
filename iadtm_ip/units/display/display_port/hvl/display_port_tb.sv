//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        display_port_tb.sv
//  Module:      display_port_tb
//  Description:
//      Self-checking bench for the DisplayPort prototype and its 8b/10b encoder.
//        A. dp_8b10b_encoder against published code-table vectors (data and K characters,
//           both running disparities).
//        B. dp_8b10b_encoder exhaustively (256 bytes x K x RD): symbol disparity, running
//           disparity update, run length, K-error flag and a uniquely decodable code map.
//        C. dp_8b10b_encoder on a long random stream: stream disparity bounded to {0,+2},
//           run length <= 5, comma pattern only inside K28.1/K28.5/K28.7, round-trip
//           decode.
//        D. display_port: HPD handshake and link training, then every lane symbol checked
//           (decodes, correct character for TPS1 / idle / blanking / video, disparity
//           bounded, per-lane running disparity matches the stream).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module display_port_tb;

    //-------------------------------------------------------------------------------
    // Scoreboard
    //-------------------------------------------------------------------------------
    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic check(input string name, input logic ok);
        if (ok) pass_cnt++;
        else begin
            fail_cnt++;
            $display("FAIL: %s  (t=%0t)", name, $time);
        end
    endtask

    //-------------------------------------------------------------------------------
    // Helpers
    //-------------------------------------------------------------------------------
    // Symbol bit 0 is `a` (sent first); the code-table notation puts `a` on the left.
    function automatic logic [9:0] rev10(input logic [9:0] s);
        for (int n = 0; n < 10; n++) rev10[n] = s[9 - n];
    endfunction

    function automatic int ones10(input logic [9:0] s);
        ones10 = 0;
        for (int n = 0; n < 10; n++) if (s[n]) ones10++;
    endfunction

    // Valid K characters
    function automatic logic is_valid_k(input logic [7:0] d);
        is_valid_k = (d[4:0] == 5'd28) ||
                     (d[7:5] == 3'd7 && (d[4:0] == 5'd23 || d[4:0] == 5'd27 ||
                                         d[4:0] == 5'd29 || d[4:0] == 5'd30));
    endfunction

    //-------------------------------------------------------------------------------
    // Standalone encoder (parts A-C)
    //-------------------------------------------------------------------------------
    logic [7:0] e_data;
    logic       e_k;
    logic       e_rd;
    wire  [9:0] e_sym;
    wire        e_rd_o;
    wire        e_kerr;

    dp_8b10b_encoder u_enc
    (   .i_data  ( e_data ),
        .i_k     ( e_k    ),
        .i_rd    ( e_rd   ),
        .o_sym   ( e_sym  ),
        .o_rd    ( e_rd_o ),
        .o_k_err ( e_kerr ));

    // Decode map indexed by symbol: {valid, k, byte}; built from the encoder itself
    logic [9:0] dec_tab [0:1023];

    task automatic vec(input string name, input logic [7:0] d, input logic k, input logic rd,
                       input logic [9:0] exp_str, input logic exp_rd);
        e_data = d; e_k = k; e_rd = rd;
        #1;
        check({name, " symbol"}, rev10(e_sym) === exp_str);
        check({name, " rd out"}, e_rd_o === exp_rd);
        check({name, " no k error"}, e_kerr === 1'b0);
    endtask

    //-------------------------------------------------------------------------------
    // DisplayPort DUT (part D)
    //-------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic [23:0] pixel_data = 24'h000000;
    logic        hsync = 1'b0;
    logic        vsync = 1'b0;
    logic        de    = 1'b0;
    logic        hpd   = 1'b0;
    wire         l0p, l0n, l1p, l1n, l2p, l2n, l3p, l3n;
    wire         aux_p, aux_n, cad, cec;

    always #5 clk = ~clk;

    display_port u_display_port
    (   .clk           ( clk        ),
        .rst_n         ( rst_n      ),
        .pixel_data    ( pixel_data ),
        .hsync         ( hsync      ),
        .vsync         ( vsync      ),
        .de            ( de         ),
        .link_lane_0_p ( l0p        ),
        .link_lane_0_n ( l0n        ),
        .link_lane_1_p ( l1p        ),
        .link_lane_1_n ( l1n        ),
        .link_lane_2_p ( l2p        ),
        .link_lane_2_n ( l2n        ),
        .link_lane_3_p ( l3p        ),
        .link_lane_3_n ( l3n        ),
        .aux_ch_p      ( aux_p      ),
        .aux_ch_n      ( aux_n      ),
        .hpd           ( hpd        ),
        .cad           ( cad        ),
        .cec           ( cec        ));

    // Monitor state
    logic        mon_en  = 1'b0;          // lane symbols are checked
    int          mon_cum   [0:3];         // stream disparity (ones - zeros) per lane
    int          mon_syms  = 0;
    int          mon_bad   = 0;
    logic        exp_en    = 1'b0;        // a character expectation is armed
    logic [7:0]  exp_d     [0:3];
    logic        exp_k     [0:3];
    int          exp_checked = 0;
    logic [9:0]  dsym;

    always @(posedge clk) begin : MONITOR
        if (mon_en) begin
            for (int i = 0; i < 4; i++) begin
                dsym = dec_tab[u_display_port.lane_sym[i]];
                mon_syms++;
                // Every transmitted symbol must be a legal code word
                if (!dsym[9]) begin
                    mon_bad++;
                    $display("FAIL: lane %0d illegal symbol %b (t=%0t)", i, u_display_port.lane_sym[i], $time);
                end
                // Stream disparity bounded to {0,+2} (it starts at 0 and the reset K28.5 makes it +2)
                mon_cum[i] += 2 * ones10(u_display_port.lane_sym[i]) - 10;
                if (mon_cum[i] != 0 && mon_cum[i] != 2) begin
                    mon_bad++;
                    $display("FAIL: lane %0d stream disparity %0d (t=%0t)", i, mon_cum[i], $time);
                end
                // The DUT's tracked rd must agree with the stream
                if (u_display_port.rd[i] !== (mon_cum[i] == 2)) begin
                    mon_bad++;
                    $display("FAIL: lane %0d rd register %b but stream disparity %0d (t=%0t)",
                             i, u_display_port.rd[i], mon_cum[i], $time);
                end
                // Expected character (lane_sym holds what the inputs produced one edge ago)
                if (exp_en) begin
                    exp_checked++;
                    if (dsym[8] !== exp_k[i] || dsym[7:0] !== exp_d[i]) begin
                        mon_bad++;
                        $display("FAIL: lane %0d sent %s%0d.%0d expected %s%0d.%0d (t=%0t)", i,
                                 dsym[8] ? "K" : "D", dsym[4:0], dsym[7:5],
                                 exp_k[i] ? "K" : "D", exp_d[i][4:0], exp_d[i][7:5], $time);
                    end
                end
            end
        end
        // Arm the expectation for the next edge from the inputs the DUT sees at this edge
        exp_en <= mon_en && (u_display_port.link_state == 3'd1 || u_display_port.link_state == 3'd2 ||
                             u_display_port.link_state == 3'd4);
        for (int i = 0; i < 4; i++) begin
            if (u_display_port.link_state == 3'd1) begin               // TPS1: D10.2
                exp_d[i] <= 8'h4A;
                exp_k[i] <= 1'b0;
            end
            else if (u_display_port.link_state == 3'd4 && de) begin    // active video
                exp_d[i] <= (i == 0) ? pixel_data[23:16] :
                            (i == 1) ? pixel_data[15:8]  :
                            (i == 2) ? pixel_data[7:0]   : 8'h00;
                exp_k[i] <= 1'b0;
            end
            else if (u_display_port.link_state == 3'd4) begin          // blanking: BS or BE
                exp_d[i] <= (hsync || vsync) ? 8'hFB : 8'hBC;
                exp_k[i] <= 1'b1;
            end
            else begin                                                  // TPS2 / idle: K28.5
                exp_d[i] <= 8'hBC;
                exp_k[i] <= 1'b1;
            end
        end
    end : MONITOR

    task automatic tick(input int n);
        repeat (n) begin
            @(posedge clk);
            #1;
        end
    endtask

    //-------------------------------------------------------------------------------
    // Part C storage
    //-------------------------------------------------------------------------------
    localparam int NSTREAM = 20000;
    logic [7:0] st_d  [0:NSTREAM-1];
    logic       st_k  [0:NSTREAM-1];
    logic [9:0] st_s  [0:NSTREAM-1];
    logic       st_bit[0:NSTREAM*10-1];
    logic       st_rd;
    int         st_cum;
    int         st_run;
    int         st_maxrun;
    logic [6:0] st_win;
    int         st_commas;
    int         st_bad_comma;
    int         st_miss_comma;
    int         st_bad_rt;
    int         st_bad_disp;
    int         dup_cnt;
    int         unused_cnt;
    int         bad_disp_cnt;
    int         bad_rd_cnt;
    int         bad_run_cnt;
    int         bad_kerr_cnt;
    int         n1;
    int         run;
    logic [9:0] sstr;
    logic [9:0] prev_ent;
    int         k_cnt;

    initial begin : MAIN
        for (int i = 0; i < 1024; i++) dec_tab[i] = 10'h000;
        for (int i = 0; i < 4; i++) mon_cum[i] = 0;
        $timeformat(-9, 0, " ns", 8);
        $display("---- display_port / dp_8b10b_encoder bench ----");

        //===========================================================================
        // A. Published code-table vectors (written abcdeifghj, a leftmost)
        //===========================================================================
        vec("K28.5 RD-", 8'hBC, 1'b1, 1'b0, 10'b0011111010, 1'b1);
        vec("K28.5 RD+", 8'hBC, 1'b1, 1'b1, 10'b1100000101, 1'b0);
        vec("K28.1 RD-", 8'h3C, 1'b1, 1'b0, 10'b0011111001, 1'b1);
        vec("K28.1 RD+", 8'h3C, 1'b1, 1'b1, 10'b1100000110, 1'b0);
        vec("K28.0 RD-", 8'h1C, 1'b1, 1'b0, 10'b0011110100, 1'b0);
        vec("K28.7 RD-", 8'hFC, 1'b1, 1'b0, 10'b0011111000, 1'b0);
        vec("K28.7 RD+", 8'hFC, 1'b1, 1'b1, 10'b1100000111, 1'b1);
        vec("K23.7 RD-", 8'hF7, 1'b1, 1'b0, 10'b1110101000, 1'b0);
        vec("K23.7 RD+", 8'hF7, 1'b1, 1'b1, 10'b0001010111, 1'b1);
        vec("K27.7 RD-", 8'hFB, 1'b1, 1'b0, 10'b1101101000, 1'b0);
        vec("K27.7 RD+", 8'hFB, 1'b1, 1'b1, 10'b0010010111, 1'b1);
        vec("K29.7 RD-", 8'hFD, 1'b1, 1'b0, 10'b1011101000, 1'b0);
        vec("K29.7 RD+", 8'hFD, 1'b1, 1'b1, 10'b0100010111, 1'b1);
        vec("K30.7 RD-", 8'hFE, 1'b1, 1'b0, 10'b0111101000, 1'b0);
        vec("K30.7 RD+", 8'hFE, 1'b1, 1'b1, 10'b1000010111, 1'b1);
        vec("D0.0 RD-",  8'h00, 1'b0, 1'b0, 10'b1001110100, 1'b0);
        vec("D0.0 RD+",  8'h00, 1'b0, 1'b1, 10'b0110001011, 1'b1);
        vec("D10.2 RD-", 8'h4A, 1'b0, 1'b0, 10'b0101010101, 1'b0);
        vec("D10.2 RD+", 8'h4A, 1'b0, 1'b1, 10'b0101010101, 1'b1);
        vec("D21.5 RD-", 8'hB5, 1'b0, 1'b0, 10'b1010101010, 1'b0);
        vec("D5.6 RD-",  8'hC5, 1'b0, 1'b0, 10'b1010010110, 1'b0);
        vec("D11.6 RD-", 8'hCB, 1'b0, 1'b0, 10'b1101000110, 1'b0);
        vec("D7.0 RD-",  8'h07, 1'b0, 1'b0, 10'b1110001011, 1'b1);
        vec("D7.0 RD+",  8'h07, 1'b0, 1'b1, 10'b0001110100, 1'b0);
        vec("D3.1 RD-",  8'h23, 1'b0, 1'b0, 10'b1100011001, 1'b0);
        vec("D30.3 RD-", 8'h7E, 1'b0, 1'b0, 10'b0111100011, 1'b1);
        vec("D31.7 RD-", 8'hFF, 1'b0, 1'b0, 10'b1010110001, 1'b0);
        vec("D17.7 RD-", 8'hF1, 1'b0, 1'b0, 10'b1000110111, 1'b1);
        vec("D11.7 RD+", 8'hEB, 1'b0, 1'b1, 10'b1101001000, 1'b0);
        vec("D14.7 RD+", 8'hEE, 1'b0, 1'b1, 10'b0111001000, 1'b0);

        //===========================================================================
        // B. Exhaustive properties
        //===========================================================================
        dup_cnt = 0; bad_disp_cnt = 0; bad_rd_cnt = 0; bad_run_cnt = 0; bad_kerr_cnt = 0;
        for (int rd = 0; rd < 2; rd++) begin
            for (int kk = 0; kk < 2; kk++) begin
                for (int d = 0; d < 256; d++) begin
                    e_data = d[7:0]; e_k = kk[0]; e_rd = rd[0];
                    #1;
                    // K error flag
                    if (e_kerr !== (kk[0] && !is_valid_k(d[7:0]))) bad_kerr_cnt++;
                    if (!(kk[0] && !is_valid_k(d[7:0]))) begin
                        n1 = ones10(e_sym);
                        // Symbol disparity: neutral, or the polarity that returns RD to the other side
                        if (!(n1 == 5 || (rd == 0 && n1 == 6) || (rd == 1 && n1 == 4))) bad_disp_cnt++;
                        // Running disparity update
                        if (e_rd_o !== ((n1 == 5) ? rd[0] : ~rd[0])) bad_rd_cnt++;
                        // Run length inside the symbol
                        sstr = rev10(e_sym);
                        run = 1;
                        st_maxrun = 1;
                        for (int n = 1; n < 10; n++) begin
                            if (sstr[9 - n] == sstr[9 - n + 1]) run++;
                            else run = 1;
                            if (run > st_maxrun) st_maxrun = run;
                        end
                        if (st_maxrun > 5) bad_run_cnt++;
                        // Code map: the same symbol may never decode to two different characters
                        prev_ent = dec_tab[e_sym];
                        if (prev_ent[9] && prev_ent[8:0] !== {kk[0], d[7:0]}) dup_cnt++;
                        dec_tab[e_sym] = {1'b1, kk[0], d[7:0]};
                    end
                end
            end
        end
        check("exhaustive: K error flag exact",            bad_kerr_cnt == 0);
        check("exhaustive: symbol disparity legal",        bad_disp_cnt == 0);
        check("exhaustive: running disparity update",      bad_rd_cnt   == 0);
        check("exhaustive: run length <= 5 inside symbol", bad_run_cnt  == 0);
        check("exhaustive: code map unambiguous",          dup_cnt      == 0);

        // Distinct code words found (neutral symbols are shared between the two RD columns)
        unused_cnt = 0;
        for (int i = 0; i < 1024; i++) if (dec_tab[i][9]) unused_cnt++;
        $display("INFO: %0d distinct code words in the decode map", unused_cnt);

        //===========================================================================
        // C. Random stream: disparity, run length, comma uniqueness, round trip
        //===========================================================================
        st_rd = 1'b0; st_cum = 0; k_cnt = 0;
        for (int i = 0; i < NSTREAM; i++) begin
            // ~12% control characters, drawn from the 12 legal K codes
            if ($urandom_range(0, 7) == 0) begin
                case ($urandom_range(0, 11))
                    0:  begin st_d[i] = 8'h1C; end
                    1:  begin st_d[i] = 8'h3C; end
                    2:  begin st_d[i] = 8'h5C; end
                    3:  begin st_d[i] = 8'h7C; end
                    4:  begin st_d[i] = 8'h9C; end
                    5:  begin st_d[i] = 8'hBC; end
                    6:  begin st_d[i] = 8'hDC; end
                    7:  begin st_d[i] = 8'hFC; end
                    8:  begin st_d[i] = 8'hF7; end
                    9:  begin st_d[i] = 8'hFB; end
                    10: begin st_d[i] = 8'hFD; end
                    default: begin st_d[i] = 8'hFE; end
                endcase
                st_k[i] = 1'b1;
                k_cnt++;
            end
            else begin
                st_d[i] = $urandom_range(0, 255);
                st_k[i] = 1'b0;
            end
            e_data = st_d[i]; e_k = st_k[i]; e_rd = st_rd;
            #1;
            st_s[i] = e_sym;
            st_rd   = e_rd_o;
            for (int n = 0; n < 10; n++) st_bit[i*10 + n] = e_sym[n];
        end
        st_bad_disp = 0; st_bad_rt = 0; st_maxrun = 1; st_run = 1;
        st_cum = 0;
        for (int i = 0; i < NSTREAM; i++) begin
            st_cum += 2 * ones10(st_s[i]) - 10;
            if (st_cum != 0 && st_cum != 2) st_bad_disp++;
            prev_ent = dec_tab[st_s[i]];
            if (!prev_ent[9] || prev_ent[8:0] !== {st_k[i], st_d[i]}) st_bad_rt++;
        end
        // Stream run length across symbol boundaries
        for (int p = 1; p < NSTREAM*10; p++) begin
            if (st_bit[p] == st_bit[p-1]) st_run++;
            else st_run = 1;
            if (st_run > st_maxrun) st_maxrun = st_run;
        end
        // Comma search: the 7-bit comma pattern (0011111 / 1100000, first bit sent leftmost) must start a
        // K28.1 / K28.5 / K28.7 symbol. K28.7 is the one code whose tail can also form an overlapping
        // ("false") comma five bits into the symbol, which is why K28.7 is not used as a comma character.
        st_commas = 0; st_bad_comma = 0; st_miss_comma = 0;
        for (int p = 0; p + 6 < NSTREAM*10; p++) begin
            st_win = {st_bit[p+6], st_bit[p+5], st_bit[p+4], st_bit[p+3], st_bit[p+2], st_bit[p+1], st_bit[p]};
            if (st_win == 7'b1111100 || st_win == 7'b0000011) begin
                st_commas++;
                if (!(((p % 10) == 0 && st_k[p/10] &&
                       (st_d[p/10] == 8'h3C || st_d[p/10] == 8'hBC || st_d[p/10] == 8'hFC)) ||
                      ((p % 10) == 5 && st_k[p/10] && st_d[p/10] == 8'hFC))) begin
                    st_bad_comma++;
                    if (st_bad_comma < 6)
                        $display("DBG: comma at bit %0d (sym %0d off %0d): k=%b d=%h",
                                 p, p/10, p%10, st_k[p/10], st_d[p/10]);
                end
            end
        end
        for (int i = 0; i + 1 < NSTREAM; i++) begin
            if (st_k[i] && (st_d[i] == 8'h3C || st_d[i] == 8'hBC || st_d[i] == 8'hFC)) begin
                st_win = {st_bit[i*10+6], st_bit[i*10+5], st_bit[i*10+4], st_bit[i*10+3],
                          st_bit[i*10+2], st_bit[i*10+1], st_bit[i*10]};
                if (st_win != 7'b1111100 && st_win != 7'b0000011) st_miss_comma++;
            end
        end
        check("stream: disparity stays in {0,+2}",       st_bad_disp  == 0);
        check("stream: run length <= 5",                 st_maxrun    <= 5);
        check("stream: round-trip decode",               st_bad_rt    == 0);
        check("stream: no comma outside K28.1/5/7",     st_bad_comma == 0);
        check("stream: every K28.1/5/7 starts a comma", st_miss_comma == 0);
        check("stream: comma coverage",                  st_commas    >  50);
        $display("INFO: %0d chars (%0d K), max run %0d, %0d commas", NSTREAM, k_cnt, st_maxrun, st_commas);

        //===========================================================================
        // D. display_port: reset, HPD, link training, video / blanking
        //===========================================================================
        rst_n = 1'b0;
        tick(3);
        check("reset: lane 0 holds K28.5 (RD-)",   u_display_port.lane_sym[0] === 10'b0101111100);
        check("reset: lane 3 holds K28.5 (RD-)",   u_display_port.lane_sym[3] === 10'b0101111100);
        check("reset: rd = RD+ after K28.5-",      u_display_port.rd[0] === 1'b1 && u_display_port.rd[3] === 1'b1);
        check("reset: link idle",                  u_display_port.link_state === 3'd0);
        rst_n = 1'b1;
        mon_en = 1'b1;
        tick(4);
        check("idle: link stays idle without HPD", u_display_port.link_state === 3'd0);
        check("idle: cad low",                     cad === 1'b0);

        // HPD must be stable for 8 clocks before training starts
        hpd = 1'b1;
        tick(5);
        check("hpd: still idle before filter is full", u_display_port.link_state === 3'd0);
        tick(8);
        check("hpd: clock recovery after the filter",  u_display_port.link_state === 3'd1);
        check("hpd: cad follows stable HPD",           cad === 1'b1);

        // TPS1 (D10.2) is checked by the monitor; skip the 1M-cycle timeout
        tick(6);
        force u_display_port.train_timer = 20'hFFFFE;
        @(posedge clk);
        #1;
        release u_display_port.train_timer;
        tick(4);
        check("training: channel equalisation reached", u_display_port.link_state === 3'd2);
        check("training: lane 0 now sends K28.5",
              dec_tab[u_display_port.lane_sym[0]] === {1'b1, 1'b1, 8'hBC});
        tick(8);
        force u_display_port.train_timer = 20'hFFFFE;
        @(posedge clk);
        #1;
        release u_display_port.train_timer;
        tick(6);
        check("training: video stream reached",          u_display_port.link_state === 3'd4);

        // Blanking: BS (no sync) and BE (sync asserted)
        de = 1'b0; hsync = 1'b0; vsync = 1'b0;
        tick(10);
        hsync = 1'b1;
        tick(6);
        hsync = 1'b0; vsync = 1'b1;
        tick(6);
        vsync = 1'b0;
        tick(6);

        // Active video: specific patterns that stress disparity, then random pixels
        de = 1'b1;
        pixel_data = 24'hFFFFFF; tick(40);
        pixel_data = 24'h000000; tick(40);
        pixel_data = 24'h00FF00; tick(40);
        pixel_data = 24'h808080; tick(20);
        for (int i = 0; i < 4000; i++) begin
            pixel_data = $urandom();
            if ($urandom_range(0, 15) == 0) de = ~de;
            if ($urandom_range(0, 31) == 0) hsync = ~hsync;
            if ($urandom_range(0, 63) == 0) vsync = ~vsync;
            tick(1);
        end
        de = 1'b0; hsync = 1'b0; vsync = 1'b0;
        tick(6);
        check("video: monitor saw character-level matches", exp_checked > 4000);
        check("video: link symbols all legal / bounded / correct", mon_bad == 0);

        // HPD drop returns the link to idle
        hpd = 1'b0;
        tick(4);
        check("hpd drop: link leaves video stream", u_display_port.link_state === 3'd0);
        tick(10);
        check("hpd drop: cad low",                  cad === 1'b0);
        check("hpd drop: symbols still legal",      mon_bad == 0);

        $display("INFO: %0d lane symbols and %0d expected-character comparisons checked", mon_syms, exp_checked);
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0 && mon_bad == 0) $display("PASS: display_port_tb");
        else                               $display("FAIL: display_port_tb (%0d checks, %0d monitor errors)", fail_cnt, mon_bad);
        $finish;
    end : MAIN

    initial begin : WATCHDOG
        #50_000_000;
        $display("FAIL: display_port_tb timeout");
        $finish;
    end : WATCHDOG

endmodule : display_port_tb
