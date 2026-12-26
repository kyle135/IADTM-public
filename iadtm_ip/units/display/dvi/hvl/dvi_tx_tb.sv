//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        dvi_tx_tb.sv
// Module:      dvi_tx_tb
// Description: Direct (non-UVM) self-checking testbench for dvi_tx, end to end.
//              Five transmitters run side by side on a small raster (25 x 11,
//              16 x 6 active): GENERIC and SERIES7 serializers, PIXEL_LATENCY
//              0, 1 and 3, and GENERIC with ENCODER_PIPELINE. Each drives red/green/blue from pixel_x_o/pixel_y_o
//              through a pipeline of PIXEL_LATENCY registers.
//
//              A receiver model per transmitter samples the four serial lanes
//              in the middle of every bit, finds the word boundary from the
//              clock lane's 0000011111, TMDS-decodes the data lanes and checks:
//                - every active pixel is the colour for its own x, y
//                - each active line is H_ACTIVE pixels and each frame V_ACTIVE
//                  lines
//                - HSYNC lasts H_SYNC pixels, lines repeat every H_TOTAL, VSYNC
//                  lasts V_SYNC lines (both active low, on blue's c0/c1)
//                - red and green carry only the c1,c0 = 0,0 token outside DE
//                - every N wire is the inverse of its P wire
//
//              With +define+DVI_TX_VIRTEX5 a sixth transmitter runs with
//              TECHNOLOGY="VIRTEX5" (PIXEL_LATENCY 1): its serializers are the
//              Virtex-5 OSERDES pairs and its pads OBUFDS, so it needs Xilinx's
//              UNISIM OSERDES and OBUFDS models and glbl. `make virtex5_tx_check`
//              (part of `make virtex5_check`) runs it in Questa; the TOPS runs
//              leave the define off and build the five portable instances only.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

// Receiver model for one transmitter
module dvi_tx_tb_rx
#(  parameter int    H_ACTIVE = 16, H_FP = 2, H_SYNC = 4, H_BP = 3,
    parameter int    V_ACTIVE = 6,  V_FP = 1, V_SYNC = 2, V_BP = 2,
    parameter string NAME     = "dut"
)(  input  wire       clk_5x,
    input  wire       clk_p, clk_n,
    input  wire [2:0] data_p, data_n,
    output int        errors,
    output int        frames,
    output int        pixels
);
    localparam int H_TOTAL = H_ACTIVE + H_FP + H_SYNC + H_BP;

    localparam [9:0] CLOCK_PATTERN = 10'b0000011111;
    localparam [9:0] TOK_00 = 10'b1101010100, TOK_01 = 10'b0010101011,
                     TOK_10 = 10'b0101010100, TOK_11 = 10'b1010101011;

    function automatic logic is_token(input [9:0] w);
        return (w == TOK_00) || (w == TOK_01) || (w == TOK_10) || (w == TOK_11);
    endfunction

    function automatic logic [1:0] token_c(input [9:0] w); // {c1, c0}
        case (w)
            TOK_00:  return 2'b00;
            TOK_01:  return 2'b01;
            TOK_10:  return 2'b10;
            default: return 2'b11;
        endcase
    endfunction

    function automatic logic [7:0] decode(input [9:0] q);
        logic [7:0] d, o;
        d = q[9] ? ~q[7:0] : q[7:0];
        o[0] = d[0];
        for (int i = 1; i < 8; i++) o[i] = q[8] ? (d[i] ^ d[i-1]) : ~(d[i] ^ d[i-1]);
        return o;
    endfunction

    // Must match the bench's pattern
    function automatic logic [23:0] colour(input int x, input int y);
        logic [7:0] r, g, b;
        r = 8'(x);
        g = 8'(y * 16 + 3);
        b = 8'(x) ^ 8'(y << 4) ^ 8'hA5;
        return {r, g, b};
    endfunction

    // Bit sampling: middle of each half of clk_5x (one bit per half)
    logic [3:0][9:0] r_sr;                     // Lanes 0-2 data, 3 clock; [0] oldest
    int              r_bitpos = -1;            // Bits since the last word boundary
    bit              r_locked = 0;

    task automatic sample();
        logic [3:0] p, n;
        p = {clk_p, data_p};
        n = {clk_n, data_n};
        if (p !== ~n) begin
            errors++;
            if (errors < 10) $display("[%s] %0t: N is not the inverse of P (P=%b N=%b)", NAME, $time, p, n);
        end
        for (int l = 0; l < 4; l++) r_sr[l] = {p[l], r_sr[l][9:1]};
        if (!r_locked) begin
            if (r_sr[3] == CLOCK_PATTERN) begin r_locked = 1; r_bitpos = 0; word(); end
        end else begin
            r_bitpos++;
            if (r_bitpos == 10) begin r_bitpos = 0; word(); end
        end
    endtask

    // GENERIC's output registers have no reset: they hold nothing until each has had its
    // first clock edge, so sampling starts at the first falling edge
    initial begin
        @(negedge clk_5x); #2 sample();
        forever begin
            @(posedge clk_5x); #2 sample();
            @(negedge clk_5x); #2 sample();
        end
    end

    // Word-level checks
    bit  r_started = 0;                        // Seen the first VSYNC
    // r_prev_vs starts low: the encoders' reset word reads as VSYNC asserted, and that is not
    // the start of a frame until VSYNC has been seen high
    bit  r_prev_hs = 1, r_prev_vs = 0, r_prev_de = 0;
    int  r_x, r_y, r_hs_len, r_since_hs = -1, r_vs_lines, r_line_cnt;

    task automatic word();
        logic [9:0] b, g, r;
        logic       de, hs, vs;
        b = r_sr[0]; g = r_sr[1]; r = r_sr[2];
        if (r_sr[3] != CLOCK_PATTERN) begin
            errors++;
            if (errors < 10) $display("[%s] %0t: clock lane lost alignment (%b)", NAME, $time, r_sr[3]);
        end
        de = !is_token(b);
        if (!de) {vs, hs} = token_c(b); else begin hs = 1; vs = 1; end
        if (is_token(r) == de || is_token(g) == de) begin
            if (r_started) begin
                errors++;
                if (errors < 10) $display("[%s] %0t: lanes disagree on DE", NAME, $time);
            end
        end
        if (!de && r_started && (r != TOK_00 || g != TOK_00)) begin
            errors++;
            if (errors < 10) $display("[%s] %0t: red/green control token is not 0,0", NAME, $time);
        end

        // VSYNC starts a frame: the next active line is y = 0
        if (!vs && r_prev_vs) begin
            if (r_started) begin
                if (r_line_cnt != V_ACTIVE) begin
                    errors++; $display("[%s] %0t: %0d active lines, expected %0d", NAME, $time, r_line_cnt, V_ACTIVE);
                end
                frames++;
            end
            r_started = 1; r_line_cnt = 0; r_y = 0; r_vs_lines = 0;
        end

        if (r_started) begin
            // HSYNC width and line length
            if (!hs) r_hs_len++;
            if (!hs && r_prev_hs) begin
                if (r_since_hs >= 0 && r_since_hs != H_TOTAL) begin
                    errors++; $display("[%s] %0t: line is %0d pixels, expected %0d", NAME, $time, r_since_hs, H_TOTAL);
                end
                r_since_hs = 0;
                if (!vs) r_vs_lines++;
            end
            if (hs && !r_prev_hs) begin
                if (r_hs_len != H_SYNC) begin
                    errors++; $display("[%s] %0t: HSYNC %0d pixels, expected %0d", NAME, $time, r_hs_len, H_SYNC);
                end
                r_hs_len = 0;
            end
            if (r_since_hs >= 0) r_since_hs++;
            if (vs && !r_prev_vs && r_vs_lines != V_SYNC) begin
                errors++; $display("[%s] %0t: VSYNC %0d lines, expected %0d", NAME, $time, r_vs_lines, V_SYNC);
            end

            // Active pixels
            if (de) begin
                logic [23:0] got, exp;
                if (!r_prev_de) r_x = 0;
                got = {decode(r), decode(g), decode(b)};
                exp = colour(r_x, r_y);
                pixels++;
                if (got !== exp) begin
                    errors++;
                    if (errors < 10) $display("[%s] %0t: pixel (%0d,%0d) is %06h, expected %06h",
                                              NAME, $time, r_x, r_y, got, exp);
                end
                r_x++;
            end
            if (!de && r_prev_de) begin
                if (r_x != H_ACTIVE) begin
                    errors++; $display("[%s] %0t: active line %0d is %0d pixels, expected %0d",
                                       NAME, $time, r_y, r_x, H_ACTIVE);
                end
                r_y++; r_line_cnt++;
            end
        end
        r_prev_hs = hs; r_prev_vs = vs; r_prev_de = de;
    endtask

    initial begin errors = 0; frames = 0; pixels = 0; end
endmodule

module dvi_tx_tb;
    localparam int H_ACTIVE = 16, H_FP = 2, H_SYNC = 4, H_BP = 3;
    localparam int V_ACTIVE = 6,  V_FP = 1, V_SYNC = 2, V_BP = 2;
`ifdef DVI_TX_VIRTEX5
    localparam int NDUT     = 6;
`else
    localparam int NDUT     = 5;
`endif
    localparam int FRAMES   = 4;

    // clk_5x 125 MHz; clk_pixel = clk_5x / 5, edges taken from clk_5x so the two stay locked
    logic       clk_5x = 1'b0, clk_pixel = 1'b0, rst_n = 1'b0;
    logic [2:0] r_div = '0;
    always #4 clk_5x = ~clk_5x;
    always @(posedge clk_5x) begin
        r_div <= (r_div == 3'd4) ? 3'd0 : r_div + 3'd1;
        if (r_div == 3'd4 || r_div == 3'd1) clk_pixel <= ~clk_pixel;
    end

    int errors [NDUT], frames [NDUT], pixels [NDUT];

    for (genvar gd = 0; gd < NDUT; gd++) begin : g_dut
        localparam string TECH = (gd == 0 || gd == 3 || gd == 4) ? "GENERIC" : (gd == 5) ? "VIRTEX5" : "SERIES7";
        localparam int    LAT  = (gd == 0) ? 1 : (gd == 1) ? 1 : (gd == 2) ? 0 : (gd == 3) ? 3 : 1;
        localparam string NAME = (gd == 0) ? "GENERIC lat 1" : (gd == 1) ? "SERIES7 lat 1" :
                                 (gd == 2) ? "SERIES7 lat 0" : (gd == 3) ? "GENERIC lat 3" :
                                 (gd == 4) ? "GENERIC lat 1, encoder pipeline" : "VIRTEX5 lat 1";

        wire [10:0] w_x, w_y;
        wire        w_de;
        wire        w_clk_p, w_clk_n;
        wire [2:0]  w_d_p, w_d_n;

        // Pattern: colour(x, y), then LAT pipeline registers
        wire [23:0] w_c = {w_x[7:0], 8'(w_y * 16 + 3), w_x[7:0] ^ 8'(w_y << 4) ^ 8'hA5};
        logic [23:0] r_pipe [0:3];
        always @(posedge clk_pixel) begin
            r_pipe[0] <= w_c;
            for (int k = 1; k < 4; k++) r_pipe[k] <= r_pipe[k-1];
        end
        wire [23:0] w_rgb = (LAT == 0) ? w_c : r_pipe[LAT-1];

        dvi_tx #(
            .H_ACTIVE ( H_ACTIVE ), .H_FP ( H_FP ), .H_SYNC ( H_SYNC ), .H_BP ( H_BP ),
            .V_ACTIVE ( V_ACTIVE ), .V_FP ( V_FP ), .V_SYNC ( V_SYNC ), .V_BP ( V_BP ),
            .PIXEL_LATENCY ( LAT ), .ENCODER_PIPELINE ( gd == 4 ), .TECHNOLOGY ( TECH )
        ) u_dut (
            .clk_pixel ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
            .red_i ( w_rgb[23:16] ), .green_i ( w_rgb[15:8] ), .blue_i ( w_rgb[7:0] ),
            .pixel_x_o ( w_x ), .pixel_y_o ( w_y ), .pixel_de_o ( w_de ),
            .tmds_clk_p ( w_clk_p ), .tmds_clk_n ( w_clk_n ),
            .tmds_data_p ( w_d_p ), .tmds_data_n ( w_d_n ));

        // pixel_de_o must agree with pixel_x/y_o
        always @(posedge clk_pixel)
            if (rst_n && w_de !== ((w_x < H_ACTIVE) && (w_y < V_ACTIVE))) begin
                errors[gd]++;
                $display("[%s] %0t: pixel_de_o=%b at (%0d,%0d)", NAME, $time, w_de, w_x, w_y);
            end

        int e, f, p;
        dvi_tx_tb_rx #(
            .H_ACTIVE ( H_ACTIVE ), .H_FP ( H_FP ), .H_SYNC ( H_SYNC ), .H_BP ( H_BP ),
            .V_ACTIVE ( V_ACTIVE ), .V_FP ( V_FP ), .V_SYNC ( V_SYNC ), .V_BP ( V_BP ),
            .NAME ( NAME )
        ) u_rx (
            .clk_5x ( clk_5x ), .clk_p ( w_clk_p ), .clk_n ( w_clk_n ),
            .data_p ( w_d_p ), .data_n ( w_d_n ),
            .errors ( e ), .frames ( f ), .pixels ( p ));
        always @* begin frames[gd] = f; pixels[gd] = p; end
    end

    initial begin
        int total;
        for (int d = 0; d < NDUT; d++) errors[d] = 0;
        repeat (12) @(posedge clk_5x);
        rst_n = 1'b1;
        // Run until every receiver has checked FRAMES whole frames (or time out)
        fork
            begin
                bit done;
                done = 0;
                while (!done) begin
                    @(posedge clk_pixel);
                    done = 1;
                    for (int d = 0; d < NDUT; d++) if (frames[d] < FRAMES) done = 0;
                end
            end
            begin
                #(FRAMES * 2 * (H_ACTIVE+H_FP+H_SYNC+H_BP) * (V_ACTIVE+V_FP+V_SYNC+V_BP) * 40ns);
            end
        join_any
        total = 0;
        total += errors[0] + g_dut[0].e;
        total += errors[1] + g_dut[1].e;
        total += errors[2] + g_dut[2].e;
        total += errors[3] + g_dut[3].e;
        total += errors[4] + g_dut[4].e;
`ifdef DVI_TX_VIRTEX5
        total += errors[5] + g_dut[5].e;
`endif
        $display("[dvi_tx_tb] GENERIC lat 1: %0d frames, %0d pixels, %0d errors", frames[0], pixels[0], errors[0] + g_dut[0].e);
        $display("[dvi_tx_tb] SERIES7 lat 1: %0d frames, %0d pixels, %0d errors", frames[1], pixels[1], errors[1] + g_dut[1].e);
        $display("[dvi_tx_tb] SERIES7 lat 0: %0d frames, %0d pixels, %0d errors", frames[2], pixels[2], errors[2] + g_dut[2].e);
        $display("[dvi_tx_tb] GENERIC lat 3: %0d frames, %0d pixels, %0d errors", frames[3], pixels[3], errors[3] + g_dut[3].e);
        $display("[dvi_tx_tb] GENERIC lat 1, encoder pipeline: %0d frames, %0d pixels, %0d errors", frames[4], pixels[4], errors[4] + g_dut[4].e);
`ifdef DVI_TX_VIRTEX5
        $display("[dvi_tx_tb] VIRTEX5 lat 1: %0d frames, %0d pixels, %0d errors", frames[5], pixels[5], errors[5] + g_dut[5].e);
`endif
        for (int d = 0; d < NDUT; d++) if (frames[d] < FRAMES) total++;
        if (total == 0) $display("[dvi_tx_tb] SIMULATION PASS");
        else            $display("[dvi_tx_tb] SIMULATION FAIL - %0d error(s)", total);
        $finish;
    end

endmodule
`default_nettype wire
