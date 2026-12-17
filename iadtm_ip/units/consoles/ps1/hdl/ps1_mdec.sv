//---------------------------------------------------------------------------------------
// File Name: ps1_mdec.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: The MDEC, the PS1's motion decoder (FEAT-085, doc/PS1_MDEC_PLAN.md). It matches sw/tools/ps1_mdec_ref.py word for word: read the
//      model for the decode itself and for each rounding psx-spx leaves open (VERIFY V1).
//
//      Registers (i_adr[2]); an access acts once, on its first cycle, and o_ack answers
//      the next cycle:
//        0  1F801820h  W: a command or parameter word, into the input FIFO
//                      R: the next output word (popped; with the FIFO empty, the last one)
//        1  1F801824h  W: bit 31 resets the MDEC (status 80040000h, FIFOs emptied, the
//                         command dropped; the tables stay); bit 30 enables the data-in
//                         request, bit 29 the data-out request
//                      R: status: 31 output FIFO empty, 30 input FIFO full, 29 busy,
//                         28 data-in request, 27 data-out request, 26-23 bits 28-25 of
//                         the last command, 18-16 the block being decoded (0-3 Y1-Y4,
//                         4 Cr or a monochrome Y, 5 Cb), 15-0 the parameter words still
//                         to come minus 1 (FFFFh: none; commands 0 and 4-7 show bits 15-0)
//      DMA0 writes words through i_in_wr while o_in_wrdy; DMA1 takes them through i_out_rd
//      while o_out_rrdy, as ps1_dma moves the GPU's words.
//        * data-in request: enabled and room for a block of 32 words (the input FIFO
//          holds 64). ps1_dma holds the bus for a whole block, so a block must never wait
//          on the MDEC: DMA0 waiting on a full input FIFO while the decoder waits on a full
//          output FIFO would leave DMA1 no bus to empty it.
//        * data-out request: enabled and 32 words in the output FIFO, or any word once the
//          MDEC is no longer busy (VERIFY: psx-spx says only "a block is available")
//
//      The words written are sorted as they arrive: with no parameters owed, a word is a
//      command and owes its own (decode: bits 15-0; quantisation: 16 or 32; scale: 32).
//      The decoder takes them from the FIFO in order:
//        * quantisation: 64 luminance bytes, then 64 colour bytes if bit 0 is set
//        * scale: 64 signed halfwords, the low half of each word first
//        * decode: halfwords, low first, block by block until the parameters run out at the
//          start of a macroblock. A colour macroblock is Cr, Cb, Y1-Y4; a monochrome one is
//          one Y block. Each block: run-length decode and dequantisation into raster order,
//          the two-pass IDCT (8 multipliers, a row of a pass a clock), then Cr and Cb are
//          kept, a Y block is turned into RGB pixels of the 16 x 16 macroblock buffer, and
//          a monochrome block into its 64 bytes. The finished macroblock is packed into the
//          output FIFO (24-bit: 192 words, 15-bit: 128, 8-bit: 16, 4-bit: 8) before the
//          next one starts.
//      A colour macroblock takes about 1,350 clocks, well inside the 3,700 a film at 30
//      frames a second allows (the plan's throughput budget).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ps1_mdec
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (0x1F801820-0x1F801827)
    input  wire  [ 2:2] i_adr,          // 0 MDEC0, 1 MDEC1
    input  wire  [31:0] i_wdat,         // Write data
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables (a write is a whole word)
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // DMA0: MDEC in                    // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_in_dreq,      // Status bit 28
    output wire         o_in_wrdy,      // The input FIFO has room
    input  wire         i_in_wr,        // Write a word
    input  wire  [31:0] i_in_wdat,      // The word
    //----------------------------------//-----------------------------------------------
    // DMA1: MDEC out                   // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_out_dreq,     // Status bit 27
    output wire         o_out_rrdy,     // The output FIFO holds a word
    input  wire         i_out_rd,       // Take a word
    output wire  [31:0] o_out_rdat,     // The word
    output wire         o_busy          // Status bit 29 (for counters)
);

    //-----------------------------------------------------------------------------------
    // Constants
    //-----------------------------------------------------------------------------------
    // ZAGZIG[k]: the raster position of the stream's k-th value (ps1_mdec_ref.ZAGZIG)
    localparam logic [5:0] ZAGZIG [0:63] = '{
        6'd0,  6'd1,  6'd8,  6'd16, 6'd9,  6'd2,  6'd3,  6'd10, 6'd17, 6'd24, 6'd32, 6'd25,
        6'd18, 6'd11, 6'd4,  6'd5,  6'd12, 6'd19, 6'd26, 6'd33, 6'd40, 6'd48, 6'd41, 6'd34,
        6'd27, 6'd20, 6'd13, 6'd6,  6'd7,  6'd14, 6'd21, 6'd28, 6'd35, 6'd42, 6'd49, 6'd56,
        6'd57, 6'd50, 6'd43, 6'd36, 6'd29, 6'd22, 6'd15, 6'd23, 6'd30, 6'd37, 6'd44, 6'd51,
        6'd58, 6'd59, 6'd52, 6'd45, 6'd38, 6'd31, 6'd39, 6'd46, 6'd53, 6'd60, 6'd61, 6'd54,
        6'd47, 6'd55, 6'd62, 6'd63 };
    // Colour conversion, 12 fractional bits (ps1_mdec_ref: CR_R, CB_G, CR_G, CB_B)
    localparam int CR_R = 5743;
    localparam int CB_G = -1408;
    localparam int CR_G = -2926;
    localparam int CB_B = 7258;

    localparam int IN_DEPTH  = 64;      // input FIFO words: room for a DMA0 block and more
    localparam int OUT_DEPTH = 64;      // output FIFO words

    //-----------------------------------------------------------------------------------
    // Bus decode
    //-----------------------------------------------------------------------------------
    // The CPU holds an access until o_ack (two cycles) and leaves a cycle between
    // accesses: an access takes effect once, on its first cycle, so an MDEC0 write is
    // pushed once and an MDEC0 read pops once.
    wire w_commit = i_sel && (i_we || i_re) && !o_ack;
    wire w_wr0 = w_commit && i_we && !i_adr[2];
    wire w_wr1 = w_commit && i_we &&  i_adr[2];
    wire w_rd0 = w_commit && i_re && !i_we && !i_adr[2];
    wire w_rd1 = w_commit && i_re && !i_we &&  i_adr[2];
    wire w_soft_rst = w_wr1 && i_wdat[31];

    //-----------------------------------------------------------------------------------
    // Input FIFO: {command?, word}
    //-----------------------------------------------------------------------------------
    logic [32:0] r_in_mem [0:IN_DEPTH-1];
    logic [ 5:0] r_in_wp, r_in_rp;
    logic [ 6:0] r_in_cnt;
    wire         w_in_full  = (r_in_cnt == 7'(IN_DEPTH));
    wire         w_in_empty = (r_in_cnt == 7'd0);
    wire [32:0]  w_in_head  = r_in_mem[r_in_rp];
    wire         w_push     = (i_in_wr || w_wr0) && !w_in_full;
    wire [31:0]  w_push_dat = i_in_wr ? i_in_wdat : i_wdat;
    logic        w_pop;                 // the decoder takes the head word

    // Sorting the words as they arrive
    logic [15:0] r_rx_left;             // parameter words still owed
    logic [15:0] r_stat_cnt;            // status bits 15-0
    logic [ 3:0] r_stat_cmd;            // status bits 26-23 (command bits 28-25)
    logic        r_en_in, r_en_out;     // MDEC1 bits 30 and 29
    wire         w_push_cmd = (r_rx_left == 16'd0);
    wire [ 2:0]  w_push_op  = w_push_dat[31:29];
    logic [15:0] w_push_owe;
    always_comb begin
        case (w_push_op)
            3'd1:    w_push_owe = w_push_dat[15:0];
            3'd2:    w_push_owe = w_push_dat[0] ? 16'd32 : 16'd16;
            3'd3:    w_push_owe = 16'd32;
            default: w_push_owe = 16'd0;
        endcase
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n || w_soft_rst) begin
            r_in_wp    <= '0;
            r_in_rp    <= '0;
            r_in_cnt   <= '0;
            r_rx_left  <= '0;
            r_stat_cnt <= '0;
            r_stat_cmd <= '0;
        end else begin
            if (w_push) begin
                r_in_wp           <= r_in_wp + 6'd1;
                if (w_push_cmd) begin
                    r_rx_left  <= w_push_owe;
                    r_stat_cmd <= w_push_dat[28:25];
                    r_stat_cnt <= (w_push_op >= 3'd1 && w_push_op <= 3'd3) ? w_push_owe - 16'd1
                                                                           : w_push_dat[15:0];
                end else begin
                    r_rx_left  <= r_rx_left - 16'd1;
                    r_stat_cnt <= r_stat_cnt - 16'd1;
                end
            end
            if (w_pop) r_in_rp <= r_in_rp + 6'd1;
            r_in_cnt <= r_in_cnt + 7'(w_push) - 7'(w_pop);
        end
    end

    always_ff @(posedge i_clk)                  // distributed RAM: no reset
        if (w_push) r_in_mem[r_in_wp] <= {w_push_cmd, w_push_dat};

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_en_in  <= 1'b0;
            r_en_out <= 1'b0;
        end else if (w_wr1) begin
            r_en_in  <= i_wdat[30];
            r_en_out <= i_wdat[29];
        end
    end

    //-----------------------------------------------------------------------------------
    // Output FIFO
    //-----------------------------------------------------------------------------------
    logic [31:0] r_out_mem [0:OUT_DEPTH-1];
    logic [ 5:0] r_out_wp, r_out_rp;
    logic [ 6:0] r_out_cnt;
    wire         w_out_full  = (r_out_cnt == 7'(OUT_DEPTH));
    wire         w_out_empty = (r_out_cnt == 7'd0);
    logic        w_out_push;
    logic [31:0] w_out_word;
    wire         w_out_pop = !w_out_empty && (i_out_rd || w_rd0);
    assign o_out_rdat = r_out_mem[r_out_rp];
    assign o_out_rrdy = !w_out_empty;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n || w_soft_rst) begin
            r_out_wp  <= '0;
            r_out_rp  <= '0;
            r_out_cnt <= '0;
        end else begin
            if (w_out_push) r_out_wp <= r_out_wp + 6'd1;
            if (w_out_pop) r_out_rp <= r_out_rp + 6'd1;
            r_out_cnt <= r_out_cnt + 7'(w_out_push) - 7'(w_out_pop);
        end
    end

    always_ff @(posedge i_clk)                  // distributed RAM: no reset
        if (w_out_push) r_out_mem[r_out_wp] <= w_out_word;

    //-----------------------------------------------------------------------------------
    // Tables
    //-----------------------------------------------------------------------------------
    logic [ 7:0] r_iq_y  [0:63];
    logic [ 7:0] r_iq_uv [0:63];
    logic [15:0] r_scale [0:63];

    //-----------------------------------------------------------------------------------
    // The decoder
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {
        S_IDLE, S_QUANT, S_SCALE, S_START, S_AC, S_IDCT, S_COLOUR, S_MONO, S_PACK
    } state_t;
    state_t      r_st;
    logic [ 5:0] r_tcnt;                // table words taken
    logic        r_quant_uv;            // the quantisation command has the colour table
    logic [ 1:0] r_depth;               // 0 4-bit, 1 8-bit, 2 24-bit, 3 15-bit
    logic        r_signed, r_stp;
    wire         w_colour = r_depth[1];
    logic [ 2:0] r_blk;                 // colour: 0 Cr, 1 Cb, 2-5 Y1-Y4; monochrome: 0
    logic [ 5:0] r_q;                   // the block's quantisation scale
    logic [ 6:0] r_k;                   // the stream position
    logic        r_hsel;                // the next halfword is the head word's high half
    logic [ 2:0] r_cur_blk;             // status bits 18-16

    logic signed [15:0] r_a  [0:63];    // coefficients, then the IDCT's result
    logic signed [15:0] r_b  [0:63];    // the IDCT's first pass
    logic signed [15:0] r_cr [0:63];
    logic signed [15:0] r_cb [0:63];
    logic [23:0] r_mb   [0:255];        // the colour macroblock: {B, G, R}, signed bytes
    logic [ 7:0] r_mono [0:63];         // the monochrome block, signed bytes

    // The next halfword of the parameters
    wire         w_hw_ok = !w_in_empty && !w_in_head[32];
    wire [15:0]  w_hw    = r_hsel ? w_in_head[31:16] : w_in_head[15:0];
    // No more parameters: the next word is a command, or none is owed or waiting
    wire         w_params_end = (w_in_empty && r_rx_left == 16'd0) || (!w_in_empty && w_in_head[32]);

    // Dequantisation of w_hw
    wire signed [10:0] w_lv    = 11'(signed'(w_hw[9:0]));
    wire [ 5:0]  w_run         = w_hw[15:10];
    wire [ 6:0]  w_k_next      = r_k + 7'(w_run) + 7'd1;
    wire         w_uv          = w_colour && (r_blk < 3'd2);
    wire [ 5:0]  w_qt_k        = (r_st == S_START) ? 6'd0 : w_k_next[5:0];
    wire [ 7:0]  w_qt          = w_uv ? r_iq_uv[w_qt_k] : r_iq_y[w_qt_k];
    wire [ 5:0]  w_q_use       = (r_st == S_START) ? w_hw[15:10] : r_q;
    wire [ 5:0]  w_dq_pos      = (w_q_use == 6'd0) ? w_qt_k : ZAGZIG[w_qt_k];
    wire         w_dq_in = w_hw_ok && (((r_st == S_START) && (w_hw != 16'hFE00))
                                        || ((r_st == S_AC) && (w_k_next <= 7'd63)));

    // The dequantisation pipe, three clocks: capture, multiply, round and clamp into r_a.
    //   q = 0: level x 2, no zigzag;  DC: level x table;  AC: (level x table x q + 4) >> 3
    logic               r_s1v, r_s1_q0, r_s1_ac, r_s2v, r_s2_ac;
    logic signed [10:0] r_s1_lv;
    logic        [ 7:0] r_s1_qt;
    logic        [ 5:0] r_s1_q, r_s1_pos, r_s2_pos;
    logic signed [31:0] r_s2_p;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_s1v <= 1'b0;
            r_s2v <= 1'b0;
        end else begin
            r_s1v <= w_dq_in;
            r_s2v <= r_s1v;
        end
    end
    always_ff @(posedge i_clk) begin
        r_s1_lv  <= w_lv;
        r_s1_qt  <= w_qt;
        r_s1_q   <= r_q;
        r_s1_q0  <= (w_q_use == 6'd0);
        r_s1_ac  <= (r_st != S_START);
        r_s1_pos <= w_dq_pos;
        r_s2_ac  <= r_s1_ac && !r_s1_q0;
        r_s2_pos <= r_s1_pos;
        if (r_s1_q0)       r_s2_p <= 32'(r_s1_lv) * 32'sd2;
        else if (!r_s1_ac) r_s2_p <= 32'(r_s1_lv) * signed'({24'd0, r_s1_qt});
        else               r_s2_p <= 32'(r_s1_lv) * signed'({24'd0, r_s1_qt}) * signed'({26'd0, r_s1_q});
    end
    wire signed [31:0] w_dq   = r_s2_ac ? (r_s2_p + 32'sd4) >>> 3 : r_s2_p;
    wire signed [15:0] w_dq_c = (w_dq < -32'sd1024) ? -16'sd1024 :
                                (w_dq >  32'sd1023) ?  16'sd1023 : 16'(w_dq);
    wire         w_dq_busy = r_s1v || r_s2v;

    // IDCT: a row of eight products a clock, then their sum
    logic [ 6:0] r_idx;                 // 0-63 issue, then 64-65 drain
    logic        r_pass;
    logic signed [31:0] r_prod [0:7];
    logic        r_pv;
    logic [ 5:0] r_pidx;
    wire  [ 2:0] w_ix = r_idx[2:0];     // x: the scale column
    wire  [ 2:0] w_iy = r_idx[5:3];     // y: the source column
    logic signed [31:0] w_psum;
    always_comb begin
        w_psum = 32'sd4095;
        for (int z = 0; z < 8; z++) w_psum = w_psum + r_prod[z];
    end
    wire signed [15:0] w_pres = 16'(w_psum >>> 13);

    // Colour: a pixel a clock
    logic signed [31:0] r_c_r, r_c_g, r_c_b;
    logic signed [15:0] r_c_lum;
    logic        r_cv;
    logic [ 7:0] r_cidx;
    wire  [ 3:0] w_xx  = (r_blk == 3'd3 || r_blk == 3'd5) ? 4'd8 : 4'd0;
    wire  [ 3:0] w_yy  = (r_blk >= 3'd4) ? 4'd8 : 4'd0;
    wire  [ 3:0] w_px  = 4'(r_idx[2:0]) + w_xx;
    wire  [ 3:0] w_py  = 4'(r_idx[5:3]) + w_yy;
    wire  [ 5:0] w_cix = {w_py[3:1], w_px[3:1]};
    function automatic logic [7:0] clamp8(input logic signed [31:0] v);
        clamp8 = (v < -32'sd128) ? 8'h80 : (v > 32'sd127) ? 8'h7F : v[7:0];
    endfunction
    wire signed [31:0] w_cr_val = 32'(r_c_lum) + ((r_c_r + 32'sd2048) >>> 12);
    wire signed [31:0] w_cg_val = 32'(r_c_lum) + ((r_c_g + 32'sd2048) >>> 12);
    wire signed [31:0] w_cb_val = 32'(r_c_lum) + ((r_c_b + 32'sd2048) >>> 12);

    // Monochrome: Y wrapped to 9 bits, then clamped
    wire signed [ 8:0] w_m9 = r_a[r_idx[5:0]][8:0];
    wire  [ 7:0] w_mono = (w_m9 < -9'sd128) ? 8'h80 : (w_m9 > 9'sd127) ? 8'h7F : w_m9[7:0];

    // Packing
    logic [ 7:0] r_pw;                  // output words packed
    logic [ 7:0] r_pp;                  // 24-bit: the pixel the word starts in
    logic [ 1:0] r_ph;                  // 24-bit: its byte in that pixel
    wire  [ 7:0] w_pk_words = (r_depth == 2'd2) ? 8'd192 : (r_depth == 2'd3) ? 8'd128 :
                              (r_depth == 2'd1) ? 8'd16  : 8'd8;
    wire  [23:0] w_flip = r_signed ? 24'h000000 : 24'h808080;
    wire  [23:0] w_p0 = r_mb[(r_depth == 2'd3) ? {r_pw[6:0], 1'b0} : r_pp] ^ w_flip;
    wire  [23:0] w_p1 = r_mb[(r_depth == 2'd3) ? {r_pw[6:0], 1'b1} : 8'(r_pp + 8'd1)] ^ w_flip;
    wire  [47:0] w_p01 = {w_p1, w_p0};
    /* verilator lint_off UNUSEDSIGNAL */
    function automatic logic [15:0] px15(input logic [23:0] p, input logic stp);
        px15 = {stp, p[23:19], p[15:11], p[7:3]};       // the low 3 bits of each byte drop
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */
    logic [31:0] w_pack;
    always_comb begin
        case (r_depth)
            2'd2:    w_pack = 32'(w_p01 >> (8 * r_ph));
            2'd3:    w_pack = {px15(w_p1, r_stp), px15(w_p0, r_stp)};
            2'd1:    w_pack = {r_mono[{r_pw[3:0], 2'd3}], r_mono[{r_pw[3:0], 2'd2}],
                               r_mono[{r_pw[3:0], 2'd1}], r_mono[{r_pw[3:0], 2'd0}]} ^ (r_signed ? 32'd0 : 32'h80808080);
            default: for (int j = 0; j < 8; j++)
                         w_pack[4*j +: 4] = r_mono[{r_pw[2:0], 3'(j)}][7:4] ^ {~r_signed, 3'b000};
        endcase
    end
    assign w_out_word = w_pack;
    assign w_out_push = (r_st == S_PACK) && !w_out_full;

    // Taking halfwords and words
    logic w_take_hw;
    always_comb begin
        w_take_hw = 1'b0;
        if ((r_st == S_START || r_st == S_AC) && w_hw_ok) w_take_hw = 1'b1;
        w_pop = 1'b0;
        case (r_st)
            S_IDLE:  w_pop = !w_in_empty;                       // a command word
            S_QUANT, S_SCALE: w_pop = !w_in_empty && !w_in_head[32];
            default: w_pop = w_take_hw && r_hsel;
        endcase
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n || w_soft_rst) begin
            r_st      <= S_IDLE;
            r_hsel    <= 1'b0;
            r_cur_blk <= 3'd4;
            r_pv      <= 1'b0;
            r_cv      <= 1'b0;
        end else begin
            r_pv <= 1'b0;
            r_cv <= 1'b0;
            if (w_take_hw) r_hsel <= !r_hsel;
            case (r_st)
                S_IDLE: if (!w_in_empty) begin
                    r_tcnt <= '0;
                    r_hsel <= 1'b0;
                    case (w_in_head[31:29])
                        3'd1: begin
                            r_depth  <= w_in_head[28:27];
                            r_signed <= w_in_head[26];
                            r_stp    <= w_in_head[25];
                            r_blk    <= 3'd0;
                            r_st     <= S_START;
                        end
                        3'd2: begin
                            r_quant_uv <= w_in_head[0];
                            r_st       <= S_QUANT;
                        end
                        3'd3: r_st <= S_SCALE;
                        default: ;
                    endcase
                end

                S_QUANT: if (!w_in_empty) begin
                    if (w_in_head[32]) r_st <= S_IDLE;              // fewer words than owed
                    else begin
                        for (int j = 0; j < 4; j++) begin
                            if (r_tcnt < 6'd16) r_iq_y [{r_tcnt[3:0], 2'(j)}] <= w_in_head[8*j +: 8];
                            else                r_iq_uv[{r_tcnt[3:0], 2'(j)}] <= w_in_head[8*j +: 8];
                        end
                        r_tcnt <= r_tcnt + 6'd1;
                        if (r_tcnt == (r_quant_uv ? 6'd31 : 6'd15)) r_st <= S_IDLE;
                    end
                end

                S_SCALE: if (!w_in_empty) begin
                    if (w_in_head[32]) r_st <= S_IDLE;
                    else begin
                        r_scale[{r_tcnt[4:0], 1'b0}] <= w_in_head[15:0];
                        r_scale[{r_tcnt[4:0], 1'b1}] <= w_in_head[31:16];
                        r_tcnt <= r_tcnt + 6'd1;
                        if (r_tcnt == 6'd31) r_st <= S_IDLE;
                    end
                end

                S_START: begin
                    r_cur_blk <= !w_colour ? 3'd4 : (r_blk == 3'd0) ? 3'd4 : (r_blk == 3'd1) ? 3'd5
                               : r_blk - 3'd2;
                    if (w_hw_ok) begin
                        if (w_hw != 16'hFE00) begin                 // FE00h here is padding
                            for (int i = 0; i < 64; i++) r_a[i] <= 16'sd0;
                            r_q   <= w_hw[15:10];
                            r_k   <= 7'd0;
                            r_st  <= S_AC;
                        end
                    end else if (r_blk == 3'd0 && w_params_end)
                        r_st <= S_IDLE;                             // the command is done
                end

                S_AC: if (w_hw_ok) begin
                    r_k <= w_k_next;
                    if (w_k_next > 7'd63) begin
                        r_idx  <= '0;
                        r_pass <= 1'b0;
                        r_st   <= S_IDCT;
                    end
                end

                S_IDCT: if (!w_dq_busy) begin                    // the last coefficient is in
                    if (r_idx < 7'd64) begin
                        for (int z = 0; z < 8; z++)
                            r_prod[z] <= 32'(r_pass ? r_b[{3'(z), w_iy}] : r_a[{3'(z), w_iy}])
                                       * 32'(signed'(r_scale[{3'(z), w_ix}]) >>> 3);
                        r_pidx <= r_idx[5:0];
                        r_pv   <= 1'b1;
                    end
                    if (r_pv) begin
                        if (r_pass) r_a[r_pidx] <= w_pres;
                        else        r_b[r_pidx] <= w_pres;
                    end
                    r_idx <= r_idx + 7'd1;
                    if (r_idx == 7'd65) begin                       // the last sum is written
                        r_idx <= '0;
                        if (!r_pass) r_pass <= 1'b1;
                        else if (!w_colour) r_st <= S_MONO;
                        else if (r_blk == 3'd0) begin
                            for (int i = 0; i < 64; i++) r_cr[i] <= r_a[i];
                            r_blk <= 3'd1;
                            r_st  <= S_START;
                        end else if (r_blk == 3'd1) begin
                            for (int i = 0; i < 64; i++) r_cb[i] <= r_a[i];
                            r_blk <= 3'd2;
                            r_st  <= S_START;
                        end else
                            r_st <= S_COLOUR;
                    end
                end

                S_COLOUR: begin
                    if (r_idx < 7'd64) begin
                        r_c_r   <= 32'(r_cr[w_cix]) * CR_R;
                        r_c_g   <= 32'(r_cb[w_cix]) * CB_G + 32'(r_cr[w_cix]) * CR_G;
                        r_c_b   <= 32'(r_cb[w_cix]) * CB_B;
                        r_c_lum <= r_a[r_idx[5:0]];
                        r_cidx  <= {w_py, w_px};
                        r_cv    <= 1'b1;
                    end
                    r_idx <= r_idx + 7'd1;
                    if (r_idx == 7'd65) begin
                        r_idx <= '0;
                        if (r_blk == 3'd5) begin
                            r_pw <= '0; r_pp <= '0; r_ph <= '0;
                            r_st <= S_PACK;
                        end else begin
                            r_blk <= r_blk + 3'd1;
                            r_st  <= S_START;
                        end
                    end
                end

                S_MONO: begin
                    r_mono[r_idx[5:0]] <= w_mono;
                    r_idx <= r_idx + 7'd1;
                    if (r_idx == 7'd63) begin
                        r_idx <= '0;
                        r_pw <= '0;
                        r_st <= S_PACK;
                    end
                end

                S_PACK: if (!w_out_full) begin
                    r_pw <= r_pw + 8'd1;
                    case (r_ph)
                        2'd0:    begin r_pp <= r_pp + 8'd1; r_ph <= 2'd1; end
                        2'd1:    begin r_pp <= r_pp + 8'd1; r_ph <= 2'd2; end
                        default: begin r_pp <= r_pp + 8'd2; r_ph <= 2'd0; end
                    endcase
                    if (r_pw == w_pk_words - 8'd1) begin
                        r_blk <= 3'd0;
                        r_st  <= S_START;
                    end
                end

                default: r_st <= S_IDLE;
            endcase
            if (r_s2v) r_a[r_s2_pos] <= w_dq_c;          // the pipe's third clock
        end
    end

    always_ff @(posedge i_clk)                  // distributed RAM: no reset
        if (r_cv) r_mb[r_cidx] <= {clamp8(w_cb_val), clamp8(w_cg_val), clamp8(w_cr_val)};

    //-----------------------------------------------------------------------------------
    // Status and the bus
    //-----------------------------------------------------------------------------------
    wire w_busy = (r_rx_left != 16'd0) || !w_in_empty || (r_st != S_IDLE);
    // DMA0 and DMA1 each hold the bus for a whole block of 32 words: DREQ0 asks for one only
    // when it fits, DREQ1 only when one is there (or the rest at the end), so a block never
    // waits on the MDEC while the other channel waits for the bus.
    assign o_in_dreq  = r_en_in && (r_in_cnt <= 7'(IN_DEPTH - 32));
    assign o_in_wrdy  = !w_in_full;
    assign o_out_dreq = r_en_out && ((r_out_cnt >= 7'd32) || (!w_out_empty && !w_busy));
    wire [31:0] w_status = {w_out_empty, w_in_full, w_busy, o_in_dreq, o_out_dreq, r_stat_cmd,
                            4'd0, r_cur_blk, r_stat_cnt};

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_ack  <= 1'b0;
            o_rdat <= '0;
        end else begin
            o_ack <= w_commit;
            if (w_rd1) o_rdat <= w_status;
            else if (w_rd0) o_rdat <= o_out_rdat;
        end
    end

    assign o_busy = w_busy;

    wire _unused = &{1'b0, i_byte_en};

endmodule : ps1_mdec
`default_nettype wire
