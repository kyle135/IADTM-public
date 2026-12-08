//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_cd_drive.sv
//  Module:      tg16_cd_drive
//  Description:
//      The TurboDuo's CD-ROM drive as a SCSI target, after Mednafen's scsicd.cpp (PCE
//      mode), for tg16_cd (FEAT-049 phase 2). The disc is an image (sw/tg16_cd_image.py)
//      read through the image port: a 512-byte header with the TOC, then 2352-byte
//      sectors by LBA.
//
//      Bus phases (BSY high in all but bus free; MSG, C/D, I/O):
//        bus free 000, command 010, data in 001, status 011, message in 111.
//      SEL in bus free starts the command phase. Bytes move by levels: the target raises
//      REQ with a byte; REQ and ACK both high ends it (REQ falls, a command byte is taken
//      from i_db); REQ and ACK both low lets the next one start. After the command
//      bytes (6 for opcodes $0x-$1x, 12 for $Ax-$Bx, else 10) the command runs; then the
//      status byte (0 good, 1 check condition) and message byte 0, then bus free.
//      A rising edge on i_rst resets the drive to bus free.
//
//      Commands: $00 test unit ready; $03 request sense (18 bytes); $08 read(6) (2048
//      bytes a sector from offset 16, or 24 for mode 2; count 0 = 256); $D8/$D9 audio
//      start/end position (binary LBA, BCD MSF or BCD track, by byte 9 bits 7:6) and play
//      mode; $DA pause; $DD subchannel Q (10 bytes); $DE TOC (first/last track, lead-out,
//      a track's start and control). Others, or a disc command without a disc: check
//      condition, with the sense key and ASC Mednafen gives.
//
//      Read: data in starts with an empty 2048-byte FIFO; a sector is asked of the image
//      when the FIFO is empty and the sector timer has run out (SECTOR_CLKS from the last
//      request, three times that from the command for the first: 126,000 bytes a second,
//      however long the image takes up to SECTOR_CLKS), raising o_ready_set once it is in. An empty FIFO with sectors
//      still to come gives o_ready_clr; empty after the last, the status phase and
//      o_done_set. Bus free gives o_done_clr.
//      Audio: while playing, sectors from the play position on are read from the image
//      into a two-sector buffer, and a stereo sample (16-bit, little-endian, left first)
//      goes out every SAMPLE_CLKS (44.1 kHz). After each sector's 588 samples the
//      position steps; at the end position play stops, loops or interrupts (o_done_set).
//      A read(6) stops it (as Mednafen does). Paused or stopped, the output is 0.
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_cd_drive
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int SECTOR_CLKS   = 349091,       // 2048 bytes at 126,000 bytes/s
    parameter int SAMPLE_CLKS   = 487,          // 44,101 Hz; 588 a sector (1/75 s)
    parameter int DEBOUNCE_CLKS = 4080682       // 190 ms: a repeated audio start is ignored
) ( //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // SCSI bus                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_sel,                // Host: SEL
    input  wire           i_ack,                // Host: ACK
    input  wire           i_rst,                // Host: RST
    input  wire  [7:0]    i_db,                 // Host: data (command bytes)
    output logic          o_bsy,
    output logic          o_req,
    output logic          o_msg,
    output logic          o_cd,
    output logic          o_io,
    output logic [7:0]    o_db,                 // Target: data (data in, status, message)
    output logic          o_ready_set,          // One clock each: interrupt status bit 6
    output logic          o_ready_clr,
    output logic          o_done_set,           // Bit 5
    output logic          o_done_clr,
    //------------------------------------------//---------------------------------------
    // Disc image                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_img_present,        // An image is there
    output logic          o_img_req,            // One clock: read the header or a sector
    output logic          o_img_hdr,            // With o_img_req: the header (512 bytes)
    output logic [19:0]   o_img_lba,            // With o_img_req: the sector (2352 bytes)
    input  wire           i_img_valid,          // One byte of it, in order
    input  wire  [7:0]    i_img_data,
    //------------------------------------------//---------------------------------------
    // Audio play state (FEAT-049 phase 4)      // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [1:0]    o_play_state,         // 0 playing, 2 paused, 3 stopped
    output wire  [19:0]   o_play_lba,           // Play position
    output logic signed [15:0] o_cd_left,       // CD audio, one sample each SAMPLE_CLKS
    output logic signed [15:0] o_cd_right
);

    //-----------------------------------------------------------------------------------
    //  Constants
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { P_FREE, P_CMD, P_DIN, P_STATUS, P_MSG } t_phase;
    typedef enum logic [4:0] {
        X_IDLE, X_DECODE, X_LOAD, X_READ2, X_DE2, X_DE3, X_DE4, X_D8_TRK, X_D8_TRK2,
        X_AUDIO, X_DD2, X_DD3, X_DD4, X_LK, X_LK2, X_CV, X_CV2, X_CV3
    } t_ex;
    localparam logic [1:0] A_PLAY = 2'd0, A_PAUSE = 2'd2, A_STOP = 2'd3;
    localparam logic [1:0] M_SILENT = 2'd0, M_LOOP = 2'd1, M_INT = 2'd2, M_NORMAL = 2'd3;

    //-----------------------------------------------------------------------------------
    //  State
    //-----------------------------------------------------------------------------------
    t_phase      r_ph;
    t_ex         r_ex, r_ret;                   // Executor and subroutine return
    logic        r_rst_q;
    logic [7:0]  r_cdb [0:9];
    logic [3:0]  r_cdb_n, r_cdb_len;
    logic        r_status_sent;
    logic [7:0]  r_status;

    // Sense
    logic [3:0]  r_key;
    logic [7:0]  r_asc;

    // Response bytes for the short commands
    logic [7:0]  r_resp [0:17];
    logic [4:0]  r_resp_n, r_resp_i;

    // FIFO (2048 bytes)
    logic [7:0]  r_fifo [0:2047];
    logic [10:0] r_wp, r_rp;
    logic [11:0] r_cnt;
    logic [7:0]  r_fifo_q;
    logic        r_rp_settled;                  // r_fifo_q is for r_rp
    logic        w_fifo_we;
    logic [7:0]  w_fifo_wd;
    logic        w_pop;
    logic        v_flush;                       // (DRIVE) empty the FIFO this clock

    // Read
    logic        r_reading, r_done;
    logic [19:0] r_sec;
    logic [8:0]  r_sec_left;
    logic [31:0] r_timer;

    // Image stream
    logic        r_rx, r_rx_hdr;
    logic        r_rx_live;                     // The sector streaming in is still wanted
    logic        r_rx_aud, r_rx_ahalf;          // ... and is audio, for that buffer half
    logic [23:0] r_aword;                       // Audio bytes, gathered into a sample
    logic [11:0] r_rx_i;
    logic [4:0]  r_rx_off;                      // 16 or 24
    logic        r_hdr_ok, r_hdr_need;
    logic [23:0] r_rx_word;

    // TOC: entry t (1-99) is {control, start LBA}
    logic [31:0] r_toc [0:127];
    logic [6:0]  r_toc_a;
    logic [31:0] r_toc_q;
    logic        w_toc_we;
    logic [6:0]  w_toc_wa;
    logic [31:0] w_toc_wd;
    logic [7:0]  r_first, r_last;
    logic [19:0] r_leadout;
    logic [7:0]  r_last_ctrl;

    // Track lookup (r_lk_lba -> r_lk_t, r_lk_start, r_lk_ctrl) and LBA to BCD MSF
    logic [19:0] r_lk_lba, r_lk_start;
    logic [6:0]  r_lk_t;
    logic [7:0]  r_lk_ctrl;
    logic [19:0] r_cv_f;                        // Frames in
    logic [7:0]  r_cv_m, r_cv_s, r_cv_fr;       // Binary, then BCD
    logic [1:0]  r_cv_step;

    // Audio
    logic [1:0]  r_astate, r_amode;
    logic [19:0] r_alba, r_astart, r_aend;
    logic [9:0]  r_atick;                       // Clocks to the next sample
    logic [1:0]  r_aval;                        // Buffer halves holding a sector
    logic        r_aph;                         // The half playing
    logic [9:0]  r_aidx;                        // Its sample
    logic [19:0] r_afetch;                      // The next sector to fetch
    logic        r_aflush;                      // Refill from r_alba
    logic [31:0] r_abuf [0:2047];               // {right, left} by {half, sample}
    logic [31:0] r_abuf_q;
    wire         w_abuf_we = r_rx && r_rx_aud && r_rx_live && i_img_valid &&
                             (r_rx_i[1:0] == 2'd3) && (r_rx_i < 12'd2352);
    logic [31:0] r_debounce;                    // Clocks since the last audio start
    logic [7:0]  r_rel_m, r_rel_s, r_rel_f;     // Subchannel Q, relative time
    logic [7:0]  r_trk_bcd;
    logic [19:0] r_dd_lba;

    assign o_play_state = r_astate;
    assign o_play_lba   = r_alba;

    //-----------------------------------------------------------------------------------
    //  Helpers
    //-----------------------------------------------------------------------------------
    function automatic logic [7:0] f_bin2bcd(input logic [7:0] b);   // 0-99
        logic [7:0] t;
        t = b / 8'd10;
        return {t[3:0], 4'(b - t * 8'd10)};
    endfunction
    function automatic logic [7:0] f_bcd2bin(input logic [7:0] b);
        return 8'(b[7:4] * 4'd10) + {4'd0, b[3:0]};
    endfunction
    // BCD MSF to LBA (frames - 150)
    function automatic logic [19:0] f_msf2lba(input logic [7:0] m, input logic [7:0] s,
                                              input logic [7:0] f);
        logic [21:0] v;
        v = 22'(f_bcd2bin(m)) * 22'd4500 + 22'(f_bcd2bin(s)) * 22'd75 + 22'(f_bcd2bin(f));
        return 20'(v - 22'd150);
    endfunction

    function automatic logic [3:0] f_cdb_len(input logic [7:0] op);
        case (op[7:5])
            3'd0:    return 4'd6;
            3'd5:    return 4'd12;               // (none of these is a PCE command)
            default: return 4'd10;
        endcase
    endfunction

    wire         w_medium   = r_hdr_ok;
    wire  [7:0]  w_op       = r_cdb[0];
    wire         w_need_med = (w_op == 8'h00) || (w_op == 8'h08) || (w_op == 8'hD8) ||
                              (w_op == 8'hD9) || (w_op == 8'hDA) || (w_op == 8'hDD) ||
                              (w_op == 8'hDE);
    wire  [19:0] w_rd_lba   = {r_cdb[1][3:0], r_cdb[2], r_cdb[3]};   // (bit 20 beyond any disc)
    wire  [8:0]  w_rd_cnt   = (r_cdb[4] == 8'd0) ? 9'd256 : {1'b0, r_cdb[4]};
    wire  [7:0]  w_trk_bin  = f_bcd2bin(r_cdb[2]);
    wire  [19:0] w_bin_lba  = {r_cdb[3][3:0], r_cdb[4], r_cdb[5]};
    wire  [19:0] w_msf_lba  = f_msf2lba(r_cdb[2], r_cdb[3], r_cdb[4]);

    //-----------------------------------------------------------------------------------
    //  FIFO and TOC memories
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : FIFO_MEM
        if (w_fifo_we) r_fifo[r_wp] <= w_fifo_wd;
        r_fifo_q <= r_fifo[r_rp];
    end : FIFO_MEM

    always_ff @(posedge i_clk) begin : AUDIO_MEM
        if (w_abuf_we) r_abuf[{r_rx_ahalf, r_rx_i[11:2]}] <= {i_img_data, r_aword};
        r_abuf_q <= r_abuf[{r_aph, r_aidx}];
    end : AUDIO_MEM

    always_ff @(posedge i_clk) begin : TOC_MEM
        if (w_toc_we) r_toc[w_toc_wa] <= w_toc_wd;
        r_toc_q <= r_toc[r_toc_a];
    end : TOC_MEM

    // Writes into the FIFO: response bytes, or a sector's user data
    always_comb begin : FIFO_WR
        w_fifo_we = 1'b0;
        w_fifo_wd = i_img_data;
        if (r_ex == X_LOAD) begin
            w_fifo_we = 1'b1;
            w_fifo_wd = r_resp[r_resp_i];
        end else if (r_rx && !r_rx_hdr && !r_rx_aud && r_rx_live && i_img_valid &&
                     (r_rx_i >= {7'd0, r_rx_off}) && (r_rx_i < {7'd0, r_rx_off} + 12'd2048))
            w_fifo_we = 1'b1;
    end : FIFO_WR

    // TOC entries from the header: track t at 32 + 4 (t - 1)
    assign w_toc_we = r_rx && r_rx_hdr && i_img_valid && (r_rx_i >= 12'd32) &&
                      (r_rx_i < 12'd428) && (r_rx_i[1:0] == 2'd3);
    assign w_toc_wa = 7'(((r_rx_i - 12'd32) >> 2) + 12'd1);
    assign w_toc_wd = {i_img_data, r_rx_word};

    // Data in: the next byte goes out when REQ and ACK are both low
    assign w_pop = (r_ph == P_DIN) && !o_req && !i_ack && (r_cnt != 12'd0) && r_rp_settled;

    //-----------------------------------------------------------------------------------
    //  The drive
    //-----------------------------------------------------------------------------------
    task automatic enter_status(input logic [7:0] st);
        r_ph     <= P_STATUS;
        o_msg    <= 1'b0; o_cd <= 1'b1; o_io <= 1'b1; o_req <= 1'b1;
        o_db     <= st;
        r_status_sent <= 1'b0;
        r_ex     <= X_IDLE;
    endtask

    task automatic fail(input logic [3:0] key, input logic [7:0] asc);
        r_key <= key; r_asc <= asc;
        enter_status(8'h01);
    endtask

    task automatic start_load(input logic [4:0] n);
        r_resp_n <= n; r_resp_i <= '0;
        r_ex     <= X_LOAD;
    endtask

    always_ff @(posedge i_clk) begin : DRIVE
        if (!i_rst_n) begin
            r_ph <= P_FREE; r_ex <= X_IDLE; r_ret <= X_IDLE; r_rst_q <= 1'b0;
            r_cdb_n <= '0; r_cdb_len <= 4'd6; r_status_sent <= 1'b0; r_status <= '0;
            o_bsy <= 1'b0; o_req <= 1'b0; o_msg <= 1'b0; o_cd <= 1'b0; o_io <= 1'b0; o_db <= '0;
            o_ready_set <= 1'b0; o_ready_clr <= 1'b0; o_done_set <= 1'b0; o_done_clr <= 1'b0;
            r_key <= '0; r_asc <= '0; r_resp_n <= '0; r_resp_i <= '0;
            r_wp <= '0; r_rp <= '0; r_cnt <= '0; r_rp_settled <= 1'b0;
            r_reading <= 1'b0; r_done <= 1'b0; r_sec <= '0; r_sec_left <= '0; r_timer <= '0;
            r_rx <= 1'b0; r_rx_hdr <= 1'b0; r_rx_live <= 1'b0; r_rx_i <= '0; r_rx_off <= 5'd16;
            r_rx_aud <= 1'b0; r_rx_ahalf <= 1'b0; r_aword <= '0;
            r_atick <= '0; r_aval <= '0; r_aph <= 1'b0; r_aidx <= '0; r_afetch <= '0;
            r_aflush <= 1'b0; o_cd_left <= '0; o_cd_right <= '0;
            r_rx_word <= '0;
            r_hdr_ok <= 1'b0; r_hdr_need <= 1'b1;
            o_img_req <= 1'b0; o_img_hdr <= 1'b0; o_img_lba <= '0;
            r_toc_a <= '0; r_first <= 8'd1; r_last <= 8'd1; r_leadout <= '0; r_last_ctrl <= '0;
            r_lk_lba <= '0; r_lk_start <= '0; r_lk_t <= '0; r_lk_ctrl <= '0;
            r_cv_f <= '0; r_cv_m <= '0; r_cv_s <= '0; r_cv_fr <= '0; r_cv_step <= '0;
            r_astate <= A_STOP; r_amode <= M_SILENT; r_alba <= '0; r_astart <= '0; r_aend <= '0;
            r_debounce <= '0;
            r_rel_m <= '0; r_rel_s <= '0; r_rel_f <= '0; r_trk_bcd <= '0; r_dd_lba <= '0;
        end else begin
            o_ready_set <= 1'b0; o_ready_clr <= 1'b0; o_done_set <= 1'b0; o_done_clr <= 1'b0;
            o_img_req   <= 1'b0;
            v_flush      = 1'b0;
            r_rst_q     <= i_rst;
            r_rp_settled <= 1'b1;
            if (r_debounce != 32'hFFFF_FFFF) r_debounce <= r_debounce + 32'd1;

            //---------------------------------------------------------------------------
            // Image stream in
            //---------------------------------------------------------------------------
            if (r_rx && i_img_valid) begin
                r_rx_i <= r_rx_i + 12'd1;
                if (r_rx_hdr) begin
                    r_rx_word <= {i_img_data, r_rx_word[23:8]};
                    case (r_rx_i)
                        12'd0:  r_hdr_ok <= (i_img_data == "I");
                        12'd1:  if (i_img_data != "A") r_hdr_ok <= 1'b0;
                        12'd2:  if (i_img_data != "D") r_hdr_ok <= 1'b0;
                        12'd3:  if (i_img_data != "T") r_hdr_ok <= 1'b0;
                        12'd4:  if (i_img_data != "M") r_hdr_ok <= 1'b0;
                        12'd5:  if (i_img_data != "P") r_hdr_ok <= 1'b0;
                        12'd6:  if (i_img_data != "C") r_hdr_ok <= 1'b0;
                        12'd7:  if (i_img_data != "E") r_hdr_ok <= 1'b0;
                        12'd9:  r_first <= i_img_data;
                        12'd10: r_last  <= i_img_data;
                        12'd12: r_leadout[7:0]   <= i_img_data;
                        12'd13: r_leadout[15:8]  <= i_img_data;
                        12'd14: r_leadout[19:16] <= i_img_data[3:0];
                        default: ;
                    endcase
                    if (w_toc_we && (w_toc_wa == r_last[6:0])) r_last_ctrl <= i_img_data;
                    if (r_rx_i == 12'd511) r_rx <= 1'b0;
                end else begin
                    if (r_rx_i == 12'd15) r_rx_off <= (i_img_data == 8'h02) ? 5'd24 : 5'd16;
                    if (r_rx_i == 12'd2351) r_rx <= 1'b0;
                    r_aword <= {i_img_data, r_aword[23:8]};
                    if (r_rx_i == 12'd2351 && r_rx_live && r_rx_aud) begin  // Audio sector in
                        r_aval[r_rx_ahalf] <= 1'b1;
                        r_afetch <= r_afetch + 20'd1;
                    end
                    if (r_rx_i == 12'd2351 && r_rx_live && !r_rx_aud) begin  // The sector is in
                        o_ready_set <= 1'b1;
                        r_sec <= r_sec + 20'd1;
                        r_sec_left <= r_sec_left - 9'd1;
                        if (r_sec_left == 9'd1) begin r_reading <= 1'b0; r_done <= 1'b1; end
                    end
                end
            end
            if (w_fifo_we) r_wp <= r_wp + 11'd1;
            // A write into an empty FIFO lands where r_fifo_q reads: read it again
            if (w_fifo_we && (r_cnt == 12'd0)) r_rp_settled <= 1'b0;

            // The header: after reset, and again whenever an image appears
            if (!i_img_present) begin
                r_hdr_ok <= 1'b0; r_hdr_need <= 1'b1;
            end else if (r_hdr_need && !r_rx) begin
                r_hdr_need <= 1'b0;
                r_rx <= 1'b1; r_rx_hdr <= 1'b1; r_rx_i <= '0;
                o_img_req <= 1'b1; o_img_hdr <= 1'b1;
            end

            // A sector, when the FIFO is empty and the timer has run out
            if (r_timer != 32'd0) r_timer <= r_timer - 32'd1;
            if (r_reading && !r_rx && (r_timer == 32'd0) && (r_cnt == 12'd0) && !r_hdr_need) begin
                r_rx <= 1'b1; r_rx_hdr <= 1'b0; r_rx_live <= 1'b1; r_rx_i <= '0; r_rx_off <= 5'd16;
                r_rx_aud <= 1'b0;
                o_img_req <= 1'b1; o_img_hdr <= 1'b0; o_img_lba <= r_sec;
                r_timer <= 32'(SECTOR_CLKS);    // From the request: the image's latency overlaps it
            end else if ((r_astate == A_PLAY) && !r_reading && !r_rx && !r_hdr_need &&
                         !r_aflush && (r_aval != 2'b11)) begin
                // Audio: the next sector, into the half that plays next
                r_rx <= 1'b1; r_rx_hdr <= 1'b0; r_rx_live <= 1'b1; r_rx_i <= '0;
                r_rx_aud <= 1'b1; r_rx_ahalf <= r_aval[r_aph] ? !r_aph : r_aph;
                o_img_req <= 1'b1; o_img_hdr <= 1'b0; o_img_lba <= r_afetch;
            end

            //---------------------------------------------------------------------------
            // Audio play position
            //---------------------------------------------------------------------------
            if (r_aflush) begin                                     // Refill from r_alba
                r_aflush <= 1'b0;
                r_aval <= 2'b00; r_aph <= 1'b0; r_aidx <= '0; r_afetch <= r_alba;
                if (r_rx_aud) r_rx_live <= 1'b0;
            end else if (r_astate == A_PLAY) begin
                if (r_atick != 10'd0) r_atick <= r_atick - 10'd1;
                else begin
                    r_atick <= 10'(SAMPLE_CLKS - 1);
                    if (r_aval[r_aph]) begin
                        o_cd_left  <= signed'(r_abuf_q[15:0]);
                        o_cd_right <= signed'(r_abuf_q[31:16]);
                        if (r_aidx == 10'd587) begin                // The sector has played
                            r_aidx <= '0; r_aval[r_aph] <= 1'b0; r_aph <= !r_aph;
                            if (r_alba + 20'd1 >= r_aend) begin
                                case (r_amode)
                                    M_LOOP:  begin r_alba <= r_astart; r_aflush <= 1'b1; end
                                    M_INT:   begin r_astate <= A_STOP; o_done_set <= 1'b1; end
                                    default: r_astate <= A_STOP;
                                endcase
                            end else
                                r_alba <= r_alba + 20'd1;
                        end else
                            r_aidx <= r_aidx + 10'd1;
                    end else begin                                  // Not there yet
                        o_cd_left <= '0; o_cd_right <= '0;
                    end
                end
            end else begin
                o_cd_left <= '0; o_cd_right <= '0;
            end

            //---------------------------------------------------------------------------
            // Bus phases
            //---------------------------------------------------------------------------
            if (i_rst && !r_rst_q) begin                            // RST: back to bus free
                r_ph <= P_FREE; r_ex <= X_IDLE;
                o_bsy <= 1'b0; o_req <= 1'b0; o_msg <= 1'b0; o_cd <= 1'b0; o_io <= 1'b0;
                v_flush = 1'b1; r_reading <= 1'b0; r_done <= 1'b0; r_timer <= '0;
                r_rx_live <= 1'b0;                                  // (the rest of a sector is dropped)
                r_aval <= 2'b00;
                r_astate <= A_STOP;
                o_done_clr <= 1'b1;
            end else begin
                case (r_ph)
                    P_FREE: if (i_sel) begin
                        r_ph <= P_CMD; r_cdb_n <= '0; r_cdb_len <= 4'd6;
                        o_bsy <= 1'b1; o_msg <= 1'b0; o_cd <= 1'b1; o_io <= 1'b0; o_req <= 1'b1;
                    end
                    P_CMD: begin
                        if (o_req && i_ack) begin
                            if (r_cdb_n < 4'd10) r_cdb[r_cdb_n] <= i_db;
                            if (r_cdb_n == 4'd0) r_cdb_len <= f_cdb_len(i_db);
                            r_cdb_n <= r_cdb_n + 4'd1;
                            o_req <= 1'b0;
                        end else if (!o_req && !i_ack && r_ex == X_IDLE) begin
                            if (r_cdb_n == r_cdb_len) r_ex <= X_DECODE;
                            else                     o_req <= 1'b1;
                        end
                    end
                    P_DIN: begin
                        if (o_req && i_ack)
                            o_req <= 1'b0;
                        else if (!o_req && !i_ack && r_ex == X_IDLE) begin
                            if (w_pop) begin
                                o_db <= r_fifo_q; o_req <= 1'b1;
                            end else if (r_cnt == 12'd0 && !r_rx && !(w_fifo_we)) begin
                                if (r_done) begin
                                    r_done <= 1'b0;
                                    o_done_set <= 1'b1;
                                    enter_status(8'h00);
                                end else
                                    o_ready_clr <= 1'b1;
                            end
                        end
                    end
                    P_STATUS: begin
                        if (o_req && i_ack) begin
                            o_req <= 1'b0; r_status_sent <= 1'b1;
                        end else if (!o_req && !i_ack && r_status_sent) begin
                            r_ph <= P_MSG; o_msg <= 1'b1; o_db <= 8'h00; o_req <= 1'b1;
                        end
                    end
                    P_MSG: begin
                        if (o_req && i_ack)
                            o_req <= 1'b0;
                        else if (!o_req && !i_ack) begin
                            r_ph <= P_FREE;
                            o_bsy <= 1'b0; o_msg <= 1'b0; o_cd <= 1'b0; o_io <= 1'b0;
                            o_done_clr <= 1'b1;
                        end
                    end
                    default: r_ph <= P_FREE;
                endcase
            end

            //---------------------------------------------------------------------------
            // Commands
            //---------------------------------------------------------------------------
            case (r_ex)
                X_DECODE: begin
                    if (w_need_med && !w_medium)
                        fail(4'h2, 8'h0B);                          // Not ready: no disc
                    else case (w_op)
                        8'h00: enter_status(8'h00);
                        8'h03: begin                                // Request sense
                            for (int i = 0; i < 18; i++) r_resp[i] <= 8'h00;
                            r_resp[0] <= 8'h70; r_resp[2] <= {4'd0, r_key};
                            r_resp[7] <= 8'h0A; r_resp[12] <= r_asc;
                            r_key <= '0; r_asc <= '0;
                            start_load(5'd18);
                        end
                        8'h08: begin                                // Read(6)
                            if (r_cdb[1][4] || (w_rd_lba >= r_leadout)) fail(4'h5, 8'h25);
                            else begin
                                r_lk_lba <= w_rd_lba; r_ret <= X_READ2; r_ex <= X_LK;
                            end
                        end
                        8'hDE: begin                                // Get directory info
                            case (r_cdb[1])
                                8'h01: begin
                                    r_cv_f <= r_leadout + 20'd150; r_ret <= X_DE3; r_ex <= X_CV;
                                end
                                8'h02: begin
                                    if (r_cdb[2] == 8'hAA) begin
                                        r_lk_start <= r_leadout; r_lk_ctrl <= r_last_ctrl;
                                        r_ex <= X_DE2;
                                    end else if (w_trk_bin > 8'd99) fail(4'h5, 8'h22);
                                    else begin
                                        r_toc_a <= (w_trk_bin == 8'd0) ? 7'd1 : w_trk_bin[6:0];
                                        r_ret <= X_DE2; r_ex <= X_D8_TRK;
                                    end
                                end
                                default: begin
                                    r_resp[0] <= f_bin2bcd(r_first); r_resp[1] <= f_bin2bcd(r_last);
                                    start_load(5'd2);
                                end
                            endcase
                        end
                        8'hD8, 8'hD9: begin                         // Audio start / end
                            case (r_cdb[9][7:6])
                                2'b01: begin r_lk_start <= w_msf_lba; r_ex <= X_AUDIO; end
                                2'b10: begin
                                    if ((w_trk_bin > r_last) || (w_trk_bin > 8'd99)) begin
                                        r_lk_start <= r_leadout; r_ex <= X_AUDIO;
                                    end else begin
                                        r_toc_a <= (w_trk_bin == 8'd0) ? 7'd1 : w_trk_bin[6:0];
                                        r_ret <= X_AUDIO; r_ex <= X_D8_TRK;
                                    end
                                end
                                default: begin r_lk_start <= w_bin_lba; r_ex <= X_AUDIO; end
                            endcase
                        end
                        8'hDA: begin                                // Pause
                            if (r_astate == A_STOP) fail(4'h5, 8'h2C);
                            else begin r_astate <= A_PAUSE; enter_status(8'h00); end
                        end
                        8'hDD: begin                                // Subchannel Q
                            r_dd_lba <= r_alba; r_lk_lba <= r_alba;
                            r_ret <= X_DD2; r_ex <= X_LK;
                        end
                        default: fail(4'h5, 8'h20);                 // Invalid command
                    endcase
                end

                //-----------------------------------------------------------------------
                X_LOAD: begin                                       // Response into the FIFO
                    r_resp_i <= r_resp_i + 5'd1;
                    if (r_resp_i == r_resp_n - 5'd1) begin
                        r_ex <= X_IDLE; r_done <= 1'b1;
                        r_ph <= P_DIN; o_msg <= 1'b0; o_cd <= 1'b0; o_io <= 1'b1; o_req <= 1'b0;
                    end
                end

                //-----------------------------------------------------------------------
                X_READ2: begin                                      // Track found
                    if (!r_lk_ctrl[2]) fail(4'h3, 8'h1D);           // Not a data track
                    else begin
                        r_sec <= w_rd_lba; r_sec_left <= w_rd_cnt;
                        r_reading <= 1'b1; r_done <= 1'b0;
                        r_astate <= A_STOP; r_aval <= 2'b00;            // A read stops audio
                        if (r_rx_aud) r_rx_live <= 1'b0;
                        r_timer <= 32'(3 * SECTOR_CLKS);
                        v_flush = 1'b1;
                        r_ph <= P_DIN; o_msg <= 1'b0; o_cd <= 1'b0; o_io <= 1'b1; o_req <= 1'b0;
                        r_ex <= X_IDLE;
                    end
                end

                //-----------------------------------------------------------------------
                X_D8_TRK:  r_ex <= X_D8_TRK2;                       // TOC read (r_toc_a)
                X_D8_TRK2: begin
                    r_lk_start <= r_toc_q[19:0]; r_lk_ctrl <= r_toc_q[31:24];
                    r_ex <= r_ret;
                end

                X_DE2: begin                                        // Track start to MSF
                    r_cv_f <= r_lk_start + 20'd150; r_ret <= X_DE4; r_ex <= X_CV;
                end
                X_DE3: begin                                        // Lead-out MSF
                    r_resp[0] <= r_cv_m; r_resp[1] <= r_cv_s; r_resp[2] <= r_cv_fr;
                    start_load(5'd3);
                end
                X_DE4: begin
                    r_resp[0] <= r_cv_m; r_resp[1] <= r_cv_s; r_resp[2] <= r_cv_fr;
                    r_resp[3] <= r_lk_ctrl;
                    start_load(5'd4);
                end

                //-----------------------------------------------------------------------
                X_AUDIO: begin                                      // r_lk_start: the address
                    if (w_op == 8'hD8) begin
                        if ((r_astate == A_PLAY) && (r_astart == r_lk_start) &&
                            (r_debounce < 32'(DEBOUNCE_CLKS))) begin
                            o_done_set <= 1'b1;                     // Repeated: ignored
                        end else begin
                            r_alba <= r_lk_start; r_astart <= r_lk_start; r_aend <= r_leadout;
                            r_debounce <= '0; r_atick <= 10'(SAMPLE_CLKS - 1); r_aflush <= 1'b1;
                            if (r_cdb[1] != 8'h00) begin r_astate <= A_PLAY; r_amode <= M_NORMAL; end
                            else                   begin r_astate <= A_PAUSE; r_amode <= M_SILENT; end
                            o_done_set <= 1'b1;
                        end
                    end else begin
                        r_aend <= r_lk_start;
                        if (r_astate == A_STOP && r_cdb[1][1:0] != 2'd0) r_aflush <= 1'b1;
                        case (r_cdb[1][1:0])
                            2'd0: begin r_amode <= M_SILENT; r_astate <= A_STOP; end
                            2'd1: begin r_amode <= M_LOOP;   r_astate <= A_PLAY; end
                            2'd2: begin r_amode <= M_INT;    r_astate <= A_PLAY; end
                            default: begin r_amode <= M_NORMAL; r_astate <= A_PLAY; end
                        endcase
                    end
                    enter_status(8'h00);
                end

                //-----------------------------------------------------------------------
                X_DD2: begin                                        // Relative time
                    r_trk_bcd <= f_bin2bcd({1'b0, r_lk_t});
                    r_cv_f <= (r_dd_lba >= r_lk_start) ? 20'(r_dd_lba - r_lk_start)
                                                       : 20'(r_lk_start - r_dd_lba);
                    r_ret <= X_DD3; r_ex <= X_CV;
                end
                X_DD3: begin
                    r_rel_m <= r_cv_m; r_rel_s <= r_cv_s; r_rel_f <= r_cv_fr;
                    r_cv_f <= r_dd_lba + 20'd150; r_ret <= X_DD4; r_ex <= X_CV;
                end
                X_DD4: begin
                    r_resp[0] <= {6'd0, r_astate}; r_resp[1] <= 8'h00;
                    r_resp[2] <= r_trk_bcd;
                    r_resp[3] <= (r_dd_lba >= r_lk_start) ? 8'h01 : 8'h00;
                    r_resp[4] <= r_rel_m; r_resp[5] <= r_rel_s; r_resp[6] <= r_rel_f;
                    r_resp[7] <= r_cv_m;  r_resp[8] <= r_cv_s;  r_resp[9] <= r_cv_fr;
                    start_load(5'd10);
                end

                //-----------------------------------------------------------------------
                // Subroutine: the track holding r_lk_lba (the last whose start <= it)
                X_LK: begin
                    r_lk_t <= 7'd1; r_toc_a <= 7'd1;
                    r_lk_start <= '0; r_lk_ctrl <= '0;
                    r_ex <= X_LK2; r_cv_step <= 2'd0;
                end
                X_LK2: begin
                    if (r_cv_step == 2'd0) r_cv_step <= 2'd1;       // Wait for the TOC read
                    else begin
                        r_cv_step <= 2'd0;
                        if ((r_toc_a <= r_last[6:0]) && (r_toc_q[19:0] <= r_lk_lba)) begin
                            r_lk_t <= r_toc_a; r_lk_start <= r_toc_q[19:0]; r_lk_ctrl <= r_toc_q[31:24];
                            r_toc_a <= r_toc_a + 7'd1;
                        end else
                            r_ex <= r_ret;
                    end
                end

                //-----------------------------------------------------------------------
                // Subroutine: r_cv_f frames to BCD minutes, seconds, frames
                X_CV: begin
                    r_cv_m <= '0; r_cv_s <= '0; r_cv_fr <= '0; r_ex <= X_CV2;
                end
                X_CV2: begin
                    if (r_cv_f >= 20'd4500) begin
                        r_cv_f <= r_cv_f - 20'd4500; r_cv_m <= r_cv_m + 8'd1;
                    end else if (r_cv_f >= 20'd75) begin
                        r_cv_f <= r_cv_f - 20'd75; r_cv_s <= r_cv_s + 8'd1;
                    end else begin
                        r_cv_fr <= r_cv_f[7:0]; r_ex <= X_CV3;
                    end
                end
                X_CV3: begin
                    r_cv_m <= f_bin2bcd(r_cv_m); r_cv_s <= f_bin2bcd(r_cv_s);
                    r_cv_fr <= f_bin2bcd(r_cv_fr);
                    r_ex <= r_ret;
                end
                default: ;
            endcase

            // FIFO pointers (after the commands: X_READ2 flushes)
            if (v_flush) begin
                r_rp <= r_wp + {10'd0, w_fifo_we};      // (past a byte written now)
                r_cnt <= '0; r_rp_settled <= 1'b0;
            end else begin
                if (w_pop) begin r_rp <= r_rp + 11'd1; r_rp_settled <= 1'b0; end
                r_cnt <= r_cnt + {11'd0, w_fifo_we} - {11'd0, w_pop};
            end
        end
    end : DRIVE

    wire unused_ok = &{1'b0, r_status, r_toc_q[23:20]};

endmodule
`default_nettype wire
