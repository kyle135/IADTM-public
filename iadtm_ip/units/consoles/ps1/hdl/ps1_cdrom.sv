//---------------------------------------------------------------------------------------
// File Name: ps1_cdrom.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 CD-ROM drive and controller (Gate 8), from psx-spx "CDROM Drive"
//      The disc is an image (sw/tools/ps1_cd_image.py) read through the image port: a
//      512-byte header with the table of contents, then raw 2352-byte sectors by LBA
//      (LBA 0 = 00:02:00). What holds the image is the board's business: an SD card
//      reader there, ps1_cd_disc_model in simulation.
//
//      Registers (0x1F801800-03, by bank). The CPU bus reaches this block as one word and
//      byte enables. A read is of the register of its lowest lane; wider reads repeat that
//      register, as the PS1's bus interface does without address increment (a halfword
//      from 1802h takes two data bytes, a word from 1800h the status four times). In a
//      write every enabled lane is an access, all with the bank from before it.
//        1800 R/W bank (1:0); R: parameter FIFO empty (3), not full (4), response (5),
//                 data (6), command not yet executed (7), XA-ADPCM playing (2).
//        1801 R   response FIFO: 16 bytes, 00h past the response, then around again
//        1802 R   sector data; past the end, the byte 8 (2048) or 4 (2340) from the end
//        1803 R   interrupt enable (banks 0, 2) or flag (1, 3); bits 7:5 read 1
//        W bank 0: command, parameter, request (bit 7: take the sector)
//        W bank 1: -, interrupt enable, flag acknowledge (bit 6 empties the parameters)
//        W banks 2, 3: audio volumes L>L, L>R; R>R, R>L; ADPCTL: XA-ADPCM mute (bit 0),
//                 apply the volumes (bit 5)
//
//      Commands wait ACK_CLKS after their write and while an interrupt is unacknowledged,
//      then give INT3 (or INT5: status, error). Implemented: 01-16h, 19h (04, 05, 20-25h),
//      1Ah-1Eh. 1Fh and the rest answer 40h, invalid command.
//      GetQ (1Dh, adr, point; FEAT-040), from psx-spx (the drive reports vC1, which has
//      it): INT3 (status), then after a seek to the lead-in (SEEK_CLKS + 64 clocks a
//      sector from the head, as Setloc's seeks) INT2 with the point's 10 bytes of
//      subchannel Q and the low byte of the audio peak: ADR/control (41h a data track,
//      01h audio; A0h is track 1's, A1h and A2h the last track's), 00 (TNO), the point,
//      00 00 00 (the lead-in's running time: VERIFY, the image does not hold it), 00,
//      then PMIN PSEC PFRAME: a track's start (as GetTD's, with frames), for A0h the
//      first track and 20h (CD-XA, track 1 data) or 00h, for A1h the last track, for
//      A2h the lead-out. It stops a read or play, as SetSession does; the head's place
//      is kept. ADR other than 1 or a point not on the disc: INT3, then after
//      GETQ_TIMEOUT_CLKS (psx-spx's 6 seconds) INT5 (status | 04h, 04h: VERIFY; psx-spx
//      gives two INT5s and the drive then plays track 1, which is not modelled). With
//      no disc or the motor off: INT5 (80h). DuckStation has no GetQ.
//      One interrupt at a time, at least INT_GAP_CLKS after the last acknowledge: door,
//      command, second response, sector, report, end of disc.
//
//      Reading: a sector every SECTOR_CLKS (half in double speed), after a seek of
//      SEEK_CLKS plus 64 clocks a sector of distance (plus SPIN_CLKS with the motor off;
//      psx-spx has no seek figures). Four sector slots: the one the CPU is reading, the
//      one of the last INT1, the newest complete one waiting for its INT1 (a newer one
//      replaces it: the CPU was too slow) and the one arriving. Mode bits 6 and 3 keep
//      real-time audio sectors from the CPU, as the drive does; XA-ADPCM sectors playing
//      and waiting take slots too, and with none free the next request waits (the disc
//      does not: psx-spx's drive would overwrite one).
//
//      XA-ADPCM (sw/tools/ps1_xa_ref.py is the model; psx-spx "CDROM File Formats"): with
//      mode bit 6, a real-time audio sector (mode 2, submode bits 2 and 6) of a data track
//      goes to the decoder, with bit 3 only of Setfilter's file and channel. It waits as
//      the next sector to play (a newer one replaces it: VERIFY). Each 44.1 kHz tick takes
//      one output, and the engine then works out the next: at 37800 Hz (psx-spx's zigzag
//      tables) six samples in give seven out, at 18900 Hz a phase steps by 3/7 (psx-spx has
//      no algorithm; the taps are its tables re-indexed: VERIFY). A sample needs two reads of
//      the sector buffer (its block header and data word, the host waiting) and is decoded
//      with 4- or 8-bit samples, mono or stereo, filters 0-3, (old x f0 + older x f1 + 32)
//      >> 6 (VERIFY: psx-spx divides by 64); 29 taps a channel then make the output, from
//      rings of 32 samples. With no sector the output stops (silence) until one comes.
//      Seeks, Init and Reset clear the history, rings and phases (VERIFY: psx-spx does not
//      know); Pause and Stop drop the sectors and keep them. Outputs go through the volumes,
//      ADPCTL's mute and Mute. Emphasis and the coding info's reserved values are ignored.
//
//      Audio: Play puts a sample out every SAMPLE_CLKS (768, the SPU's frame, so none is
//      repeated or lost), through the volumes; data tracks play as silence. Report and
//      autopause as psx-spx gives them. Forward and backward step 8 sectors.
//
//      TOC entry t (image header, 32 + 4 (t - 1)): start LBA (18:0), pregap frames before
//      it (30:19), data track (31).
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_cdrom
#(  //----------------------------------//-----------------------------------------------
    // Timing, in 33.8688 MHz clocks    // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int SECTOR_CLKS   = 451584,   // a sector at single speed: 588 x 768
    parameter int SAMPLE_CLKS   = 768,      // an audio sample at single speed
    parameter int ACK_CLKS      = 50401,    // command to first response (C4E1h)
    parameter int INIT_ACK_CLKS = 81102,    // the same for Init and ReadTOC (13CCEh)
    parameter int INT_GAP_CLKS  = 2000,     // acknowledge to the next interrupt
    parameter int GETID_CLKS    = 18944,    // second responses: GetID (4A00h),
    parameter int PAUSED_CLKS   = 7666,     // Pause or Stop with nothing to stop (1DF2h),
    parameter int PAUSE_CLKS    = 2168860,  // Pause at single speed (21181Ch),
    parameter int STOP_CLKS     = 13863114, // Stop (0D38ACAh),
    parameter int INIT_CLKS     = 4000000,  // Init
    parameter int SPIN_CLKS     = 33868800, // motor on; ReadTOC
    parameter int SEEK_CLKS     = 2000000,  // the shortest seek
    parameter int GETQ_TIMEOUT_CLKS = 203212800  // GetQ with no such point: about 6 s
)
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire  [31:0] i_wdat,         // Write data (register n in lane n)
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables (lane n = 0x1F801800 + n)
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data (register n in lane n)
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // DMA3 (CDROM) sector readout      // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_dma_rd,       // DMA read strobe, takes the word
    output wire  [31:0] o_dma_rdat,     // The next sector data word
    output wire         o_dma_req,      // Sector data is ready
    //----------------------------------//-----------------------------------------------
    // CD digital audio (to SPU mixer)  // Descriptions
    //----------------------------------//-----------------------------------------------
    output logic [15:0] o_cdda_l,       // Left channel CD-DA sample (signed)
    output logic [15:0] o_cdda_r,       // Right channel CD-DA sample (signed)
    output logic        o_cdda_valid,   // A new sample
    //----------------------------------//-----------------------------------------------
    // Disc image                       // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_img_present,  // An image is there; falling: the door was opened
    output logic        o_img_req,      // One clock: send the header or a sector
    output logic        o_img_hdr,      // With o_img_req: the header (512 bytes)
    output logic [19:0] o_img_lba,      // With o_img_req: the sector (2352 bytes)
    input  wire         i_img_valid,    // One byte of it, in order
    input  wire  [ 7:0] i_img_data,
    //----------------------------------//-----------------------------------------------
    // Interrupt                        // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_irq           // CD-ROM interrupt request (IRQ2, active high)
);

    localparam int FRAME     = 2352;        // bytes of a raw sector
    localparam int SLOTWORDS = FRAME / 4;
    localparam int FF_STEP   = 8;           // sectors a step of forward and backward

    typedef enum logic [1:0] { D_IDLE, D_SEEK, D_READ, D_PLAY } t_drv;
    typedef enum logic [1:0] { A_SEEKL, A_SEEKP, A_READ, A_PLAY } t_after;
    typedef enum logic [2:0] { S_STAT, S_MOTOR, S_STOP, S_ID, S_ERR, S_SESS, S_GETQ } t_sec;
    typedef enum logic [4:0] {
        X_IDLE, X_EXEC, X_LK, X_LK2, X_CV, X_CV2, X_CV3, X_POS, X_REP, X_REP2, X_REP3,
        X_READ, X_PLAYT, X_GOPLAY, X_TD, X_TD2, X_LP, X_LP2, X_GQ
    } t_ex;

    //-----------------------------------------------------------------------------------
    //  State
    //-----------------------------------------------------------------------------------
    // Host side
    logic [ 1:0] r_index;
    logic [ 4:0] r_ie;
    logic [ 2:0] r_if;
    logic [ 7:0] r_par [0:15];
    logic [ 4:0] r_par_n;
    logic [ 7:0] r_cmd;
    logic        r_cmd_pend;
    logic [ 7:0] r_rsp [0:15];
    logic [ 4:0] r_rsp_n;                   // bytes in the response
    logic [ 4:0] r_rsp_rd;                  // bytes read (bits 3:0 the next one's place)
    logic [31:0] r_cmd_tmr, r_sec_tmr, r_seek_tmr, r_sect_tmr;
    logic [15:0] r_gap;
    logic [ 7:0] r_atv_w [0:3], r_atv [0:3];  // volumes written, applied: LL, LR, RR, RL

    // Sector data to the host
    logic        r_bfrd;
    logic [ 1:0] r_fslot, r_dslot, r_pslot; // being read, of the last INT1, waiting
    logic        r_dfull, r_dnew;           // r_dslot: 2340 bytes; not taken yet
    logic        r_dvalid;                  // r_dslot holds a sector
    logic [ 3:0] r_sm2;                     // slot n holds a mode 2 sector
    logic [11:0] r_fptr, r_fleft, r_fpad_at;
    logic [31:0] r_fword;
    logic        r_fword_v, r_frd;          // r_fword is the word of r_fptr; its read is out
    logic [ 7:0] r_fpad;
    logic        r_half;                    // the first byte of a halfword has been taken

    // Executor
    t_ex         r_ex, r_lk_ret, r_cv_ret;
    logic [18:0] r_lk_lba;
    logic [ 6:0] r_lk_i;
    logic [ 6:0] r_lk_trk;
    logic [18:0] r_lk_start, r_lk_next;     // the track's INDEX 01; the next one's first frame
    logic        r_lk_data;
    logic [18:0] r_cv_f;
    logic [ 7:0] r_cv_m, r_cv_s;
    logic [ 7:0] r_cv_mm, r_cv_ss, r_cv_ff; // BCD
    logic [ 7:0] r_rel_m, r_rel_s, r_rel_f;
    logic [ 7:0] r_rep [0:7];
    logic [ 7:0] r_gq_ctl, r_gq_pt, r_gq_m, r_gq_s, r_gq_f;   // GetQ's answer
    logic [31:0] r_gq_tmr;                                   // its seek to the lead-in

    // Interrupts to come
    logic        r_door_pend, r_sec_pend, r_dat_pend, r_rep_pend, r_end_pend;
    t_sec        r_sec_kind;
    logic        r_init_busy;

    // Drive
    t_drv        r_drv;
    t_after      r_after;
    logic [ 7:0] r_mode, r_file, r_chan;
    logic        r_full;                    // sector size: 2340 bytes
    logic        r_mute, r_motor, r_shell, r_iderr;
    logic [18:0] r_loc, r_cur, r_fetch;     // Setloc, where the head is, the next to read
    logic        r_loc_pend;
    logic        r_pos_dirty;               // r_cur moved: look its track up
    logic [ 6:0] r_trk;
    logic [18:0] r_trk_start, r_trk_next;
    logic        r_trk_data;
    logic [63:0] r_hdr;                     // header and subheader, byte 0 in 7:0
    logic        r_hdr_v;
    logic        r_seek_hdr;                // SeekL: waiting for the target's header

    // Image stream
    logic        r_rx, r_rx_hdr, r_rx_live, r_rx_done;
    logic [ 1:0] r_rx_slot;
    logic [11:0] r_rx_i;
    logic [23:0] r_rx_word;
    logic [63:0] r_rxh;
    logic        r_toc_need, r_toc_ok, r_present_q;
    logic        r_magic, r_data1;          // the header's magic; track 1 is data
    logic [ 6:0] r_last;
    logic [18:0] r_leadout;
    logic [31:0] r_region;                  // "SCEx", first letter in 7:0; 0: none
    logic [31:0] r_toc [0:127];

    // Audio
    logic [ 1:0] r_aslot, r_nslot;          // the sector playing and the next
    logic        r_aval, r_nval, r_afirst;
    logic [18:0] r_nlba;
    logic [ 9:0] r_aidx;
    logic [15:0] r_atick;
    logic [ 1:0] r_ff;                      // 1 forward, 2 backward
    logic [ 2:0] r_mix;
    logic        r_mix_on, r_mix_s;         // a tick's mix under way, with a sample in it
    logic signed [15:0] r_sl, r_sr;
    logic signed [25:0] r_ml, r_mr;
    logic [14:0] r_peak_l, r_peak_r;
    logic [15:0] r_peak;
    logic        r_mix_x;                   // a tick's mix with an XA-ADPCM output in it

    // XA-ADPCM: the sector playing and the next (in sector slots), where in the one playing
    typedef enum logic [3:0] {
        XE_IDLE, XE_HDR, XE_HCAP, XE_DRD, XE_DCAP, XE_L, XE_R, XE_MAC, XE_OUT
    } t_xe;
    t_xe         r_xe;
    logic        r_xval, r_xnval;
    logic [ 1:0] r_xslot, r_xnslot;
    logic [ 7:0] r_xci, r_xnci;             // their coding info
    logic [ 4:0] r_xpt, r_xj;               // portion (0-17), word (0-27)
    logic [ 2:0] r_xg;                      // block, or block pair in stereo
    logic        r_xrate, r_xst;            // the last sector's: 18900 Hz; stereo
    logic        r_xact;                    // playing (ADPBUSY)
    logic        r_xdrop, r_xrst;           // to do once the engine is idle
    logic [ 6:0] r_xclr;                    // clearing the rings: 64 down to 0
    logic [ 2:0] r_xk;                      // 37800 Hz phase (0: six samples in)
    logic [ 3:0] r_xs;                      // 18900 Hz phase (7-9: a sample in)
    logic [ 2:0] r_xn;                      // samples still to take in
    logic [ 4:0] r_xpos;                    // the rings' next place
    logic [ 4:0] r_xm;                      // tap
    logic        r_xch;                     // channel of the taps (1 right)
    logic [31:0] r_xhdr, r_xw;              // header and data words read
    logic signed [15:0] r_xold [0:1], r_xolder [0:1];
    logic signed [39:0] r_xacc;
    logic signed [15:0] r_xo_l, r_xo_r;     // the next output
    logic        r_xo_v;
    logic        r_adpmute;                 // ADPCTL bit 0
    logic signed [15:0] r_ring [0:63];      // {channel, place}: distributed RAM

    // Sector buffer: four slots of 588 words (2048 + 512 words: 2.5 block RAM tiles)
    logic [31:0] r_buf  [0:2047];
    logic [31:0] r_bufx [0:511];
    logic [31:0] r_buf_q, r_bufx_q;
    logic        r_buf_x;

    //-----------------------------------------------------------------------------------
    //  Helpers
    //-----------------------------------------------------------------------------------
    function automatic logic [11:0] slot_base(input logic [1:0] s);
        case (s)
            2'd0:    return 12'd0;
            2'd1:    return 12'(SLOTWORDS);
            2'd2:    return 12'(2 * SLOTWORDS);
            default: return 12'(3 * SLOTWORDS);
        endcase
    endfunction
    function automatic logic [7:0] bcd(input logic [7:0] b);            // 0-99
        logic [7:0] t;
        t = b / 8'd10;
        return {t[3:0], 4'(b - t * 8'd10)};
    endfunction
    function automatic logic [7:0] unbcd(input logic [7:0] b);
        return 8'(b[7:4] * 4'd10) + {4'd0, b[3:0]};
    endfunction
    function automatic logic is_bcd(input logic [7:0] b);
        return (b[7:4] < 4'd10) && (b[3:0] < 4'd10);
    endfunction
    function automatic logic signed [15:0] clamp16(input logic signed [25:0] v);
        return (v > 26'sd32767) ? 16'sh7FFF : (v < -26'sd32768) ? 16'sh8000 : v[15:0];
    endfunction
    function automatic logic [14:0] mag(input logic signed [15:0] v);
        return (v == 16'sh8000) ? 15'h7FFF : v[15] ? 15'(-v) : v[14:0];
    endfunction
    // psx-spx's zigzag Table1-7, index 1-29 (generated by sw/tools/ps1_xa_ref.py --sv)
    function automatic logic signed [15:0] zigzag(input logic [2:0] t, input logic [4:0] m);
        case ({t, m})
            {3'd0, 5'd5}: return -16'sh0002;
            {3'd0, 5'd6}: return 16'sh000A;
            {3'd0, 5'd7}: return -16'sh0022;
            {3'd0, 5'd8}: return 16'sh0041;
            {3'd0, 5'd9}: return -16'sh0054;
            {3'd0, 5'd10}: return 16'sh0034;
            {3'd0, 5'd11}: return 16'sh0009;
            {3'd0, 5'd12}: return -16'sh010A;
            {3'd0, 5'd13}: return 16'sh0400;
            {3'd0, 5'd14}: return -16'sh0A78;
            {3'd0, 5'd15}: return 16'sh234C;
            {3'd0, 5'd16}: return 16'sh6794;
            {3'd0, 5'd17}: return -16'sh1780;
            {3'd0, 5'd18}: return 16'sh0BCD;
            {3'd0, 5'd19}: return -16'sh0623;
            {3'd0, 5'd20}: return 16'sh0350;
            {3'd0, 5'd21}: return -16'sh016D;
            {3'd0, 5'd22}: return 16'sh006B;
            {3'd0, 5'd23}: return 16'sh000A;
            {3'd0, 5'd24}: return -16'sh0010;
            {3'd0, 5'd25}: return 16'sh0011;
            {3'd0, 5'd26}: return -16'sh0008;
            {3'd0, 5'd27}: return 16'sh0003;
            {3'd0, 5'd28}: return -16'sh0001;
            {3'd1, 5'd3}: return -16'sh0002;
            {3'd1, 5'd5}: return 16'sh0003;
            {3'd1, 5'd6}: return -16'sh0013;
            {3'd1, 5'd7}: return 16'sh003C;
            {3'd1, 5'd8}: return -16'sh004B;
            {3'd1, 5'd9}: return 16'sh00A2;
            {3'd1, 5'd10}: return -16'sh00E3;
            {3'd1, 5'd11}: return 16'sh0132;
            {3'd1, 5'd12}: return -16'sh0043;
            {3'd1, 5'd13}: return -16'sh0267;
            {3'd1, 5'd14}: return 16'sh0C9D;
            {3'd1, 5'd15}: return 16'sh74BB;
            {3'd1, 5'd16}: return -16'sh11B4;
            {3'd1, 5'd17}: return 16'sh09B8;
            {3'd1, 5'd18}: return -16'sh05BF;
            {3'd1, 5'd19}: return 16'sh0372;
            {3'd1, 5'd20}: return -16'sh01A8;
            {3'd1, 5'd21}: return 16'sh00A6;
            {3'd1, 5'd22}: return -16'sh001B;
            {3'd1, 5'd23}: return 16'sh0005;
            {3'd1, 5'd24}: return 16'sh0006;
            {3'd1, 5'd25}: return -16'sh0008;
            {3'd1, 5'd26}: return 16'sh0003;
            {3'd1, 5'd27}: return -16'sh0001;
            {3'd2, 5'd2}: return -16'sh0001;
            {3'd2, 5'd3}: return 16'sh0003;
            {3'd2, 5'd4}: return -16'sh0002;
            {3'd2, 5'd5}: return -16'sh0005;
            {3'd2, 5'd6}: return 16'sh001F;
            {3'd2, 5'd7}: return -16'sh004A;
            {3'd2, 5'd8}: return 16'sh00B3;
            {3'd2, 5'd9}: return -16'sh0192;
            {3'd2, 5'd10}: return 16'sh02B1;
            {3'd2, 5'd11}: return -16'sh039E;
            {3'd2, 5'd12}: return 16'sh04F8;
            {3'd2, 5'd13}: return -16'sh05A6;
            {3'd2, 5'd14}: return 16'sh7939;
            {3'd2, 5'd15}: return -16'sh05A6;
            {3'd2, 5'd16}: return 16'sh04F8;
            {3'd2, 5'd17}: return -16'sh039E;
            {3'd2, 5'd18}: return 16'sh02B1;
            {3'd2, 5'd19}: return -16'sh0192;
            {3'd2, 5'd20}: return 16'sh00B3;
            {3'd2, 5'd21}: return -16'sh004A;
            {3'd2, 5'd22}: return 16'sh001F;
            {3'd2, 5'd23}: return -16'sh0005;
            {3'd2, 5'd24}: return -16'sh0002;
            {3'd2, 5'd25}: return 16'sh0003;
            {3'd2, 5'd26}: return -16'sh0001;
            {3'd3, 5'd1}: return -16'sh0001;
            {3'd3, 5'd2}: return 16'sh0003;
            {3'd3, 5'd3}: return -16'sh0008;
            {3'd3, 5'd4}: return 16'sh0006;
            {3'd3, 5'd5}: return 16'sh0005;
            {3'd3, 5'd6}: return -16'sh001B;
            {3'd3, 5'd7}: return 16'sh00A6;
            {3'd3, 5'd8}: return -16'sh01A8;
            {3'd3, 5'd9}: return 16'sh0372;
            {3'd3, 5'd10}: return -16'sh05BF;
            {3'd3, 5'd11}: return 16'sh09B8;
            {3'd3, 5'd12}: return -16'sh11B4;
            {3'd3, 5'd13}: return 16'sh74BB;
            {3'd3, 5'd14}: return 16'sh0C9D;
            {3'd3, 5'd15}: return -16'sh0267;
            {3'd3, 5'd16}: return -16'sh0043;
            {3'd3, 5'd17}: return 16'sh0132;
            {3'd3, 5'd18}: return -16'sh00E3;
            {3'd3, 5'd19}: return 16'sh00A2;
            {3'd3, 5'd20}: return -16'sh004B;
            {3'd3, 5'd21}: return 16'sh003C;
            {3'd3, 5'd22}: return -16'sh0013;
            {3'd3, 5'd23}: return 16'sh0003;
            {3'd3, 5'd25}: return -16'sh0002;
            {3'd4, 5'd0}: return -16'sh0001;
            {3'd4, 5'd1}: return 16'sh0003;
            {3'd4, 5'd2}: return -16'sh0008;
            {3'd4, 5'd3}: return 16'sh0011;
            {3'd4, 5'd4}: return -16'sh0010;
            {3'd4, 5'd5}: return 16'sh000A;
            {3'd4, 5'd6}: return 16'sh006B;
            {3'd4, 5'd7}: return -16'sh016D;
            {3'd4, 5'd8}: return 16'sh0350;
            {3'd4, 5'd9}: return -16'sh0623;
            {3'd4, 5'd10}: return 16'sh0BCD;
            {3'd4, 5'd11}: return -16'sh1780;
            {3'd4, 5'd12}: return 16'sh6794;
            {3'd4, 5'd13}: return 16'sh234C;
            {3'd4, 5'd14}: return -16'sh0A78;
            {3'd4, 5'd15}: return 16'sh0400;
            {3'd4, 5'd16}: return -16'sh010A;
            {3'd4, 5'd17}: return 16'sh0009;
            {3'd4, 5'd18}: return 16'sh0034;
            {3'd4, 5'd19}: return -16'sh0054;
            {3'd4, 5'd20}: return 16'sh0041;
            {3'd4, 5'd21}: return -16'sh0022;
            {3'd4, 5'd22}: return 16'sh000A;
            {3'd4, 5'd23}: return -16'sh0001;
            {3'd4, 5'd25}: return 16'sh0001;
            {3'd5, 5'd0}: return 16'sh0002;
            {3'd5, 5'd1}: return -16'sh0008;
            {3'd5, 5'd2}: return 16'sh0010;
            {3'd5, 5'd3}: return -16'sh0023;
            {3'd5, 5'd4}: return 16'sh002B;
            {3'd5, 5'd5}: return 16'sh001A;
            {3'd5, 5'd6}: return -16'sh00EB;
            {3'd5, 5'd7}: return 16'sh027B;
            {3'd5, 5'd8}: return -16'sh0548;
            {3'd5, 5'd9}: return 16'sh0AFA;
            {3'd5, 5'd10}: return -16'sh16FA;
            {3'd5, 5'd11}: return 16'sh53E0;
            {3'd5, 5'd12}: return 16'sh3C07;
            {3'd5, 5'd13}: return -16'sh1249;
            {3'd5, 5'd14}: return 16'sh080E;
            {3'd5, 5'd15}: return -16'sh0347;
            {3'd5, 5'd16}: return 16'sh015B;
            {3'd5, 5'd17}: return -16'sh0044;
            {3'd5, 5'd18}: return -16'sh0017;
            {3'd5, 5'd19}: return 16'sh0046;
            {3'd5, 5'd20}: return -16'sh0023;
            {3'd5, 5'd21}: return 16'sh0011;
            {3'd5, 5'd22}: return -16'sh0005;
            {3'd6, 5'd0}: return -16'sh0005;
            {3'd6, 5'd1}: return 16'sh0011;
            {3'd6, 5'd2}: return -16'sh0023;
            {3'd6, 5'd3}: return 16'sh0046;
            {3'd6, 5'd4}: return -16'sh0017;
            {3'd6, 5'd5}: return -16'sh0044;
            {3'd6, 5'd6}: return 16'sh015B;
            {3'd6, 5'd7}: return -16'sh0347;
            {3'd6, 5'd8}: return 16'sh080E;
            {3'd6, 5'd9}: return -16'sh1249;
            {3'd6, 5'd10}: return 16'sh3C07;
            {3'd6, 5'd11}: return 16'sh53E0;
            {3'd6, 5'd12}: return -16'sh16FA;
            {3'd6, 5'd13}: return 16'sh0AFA;
            {3'd6, 5'd14}: return -16'sh0548;
            {3'd6, 5'd15}: return 16'sh027B;
            {3'd6, 5'd16}: return -16'sh00EB;
            {3'd6, 5'd17}: return 16'sh001A;
            {3'd6, 5'd18}: return 16'sh002B;
            {3'd6, 5'd19}: return -16'sh0023;
            {3'd6, 5'd20}: return 16'sh0010;
            {3'd6, 5'd21}: return -16'sh0008;
            {3'd6, 5'd22}: return 16'sh0002;
            default: return 16'sd0;
        endcase
    endfunction
    // An XA-ADPCM sample of block b from its header and data word, after old and older
    function automatic logic signed [15:0] xa_dec(input logic [31:0] hdrw, input logic [31:0] w,
                                                   input logic [2:0] b, input logic b8,
                                                   input logic signed [15:0] old,
                                                   input logic signed [15:0] older);
        logic [ 3:0]        hn;             // the header's shift; bits 7:6 are not used
        logic [ 1:0]        f;              // and filter
        logic signed [15:0] x;
        logic [ 3:0]        sh;
        logic signed [24:0] p;
        logic signed [18:0] s;
        hn  = hdrw[8 * b[1:0] +: 4];
        f   = hdrw[8 * b[1:0] + 4 +: 2];
        x   = b8 ? signed'({w[8 * b[1:0] +: 8], 8'd0}) : signed'({w[4 * b +: 4], 12'd0});
        sh  = (hn > 4'd12) ? 4'd9 : hn;
        case (f)
            2'd0:    p = 25'sd0;
            2'd1:    p = 25'(old * 25'sd60);
            2'd2:    p = 25'(old * 25'sd115) - 25'(older * 25'sd52);
            default: p = 25'(old * 25'sd98)  - 25'(older * 25'sd55);
        endcase
        s = 19'(x >>> sh) + 19'((p + 25'sd32) >>> 6);
        return (s > 19'sd32767) ? 16'sh7FFF : (s < -19'sd32768) ? 16'sh8000 : s[15:0];
    endfunction
    function automatic logic signed [15:0] clamp_acc(input logic signed [39:0] v);
        logic signed [39:0] q;
        q = v >>> 15;
        return (q > 40'sd32767) ? 16'sh7FFF : (q < -40'sd32768) ? 16'sh8000 : q[15:0];
    endfunction

    wire         w_disc    = r_toc_ok;
    wire  [ 7:0] w_stat    = {r_drv == D_PLAY, r_drv == D_SEEK, r_drv == D_READ, r_shell,
                              r_iderr || r_mode[4], 1'b0, r_motor, 1'b0};
    // Setloc's parameters as an LBA: below 00:02:00 is LBA 0
    wire  [19:0] w_par_frm = 20'(unbcd(r_par[0])) * 20'd4500 + 20'(unbcd(r_par[1])) * 20'd75
                           + 20'(unbcd(r_par[2]));
    wire  [19:0] w_par_lba = (w_par_frm < 20'd150) ? 20'd0 : w_par_frm - 20'd150;
    wire  [18:0] w_target  = r_loc_pend ? r_loc : r_cur;
    wire  [31:0] w_toc_lk  = r_toc[r_lk_i];
    wire  [31:0] w_toc_par = r_toc[7'(unbcd(r_par[0]))];
    // GetQ: the point (a track on the disc, or A0h-A2h), its TOC entry, the last track's
    wire  [31:0] w_toc_q    = r_toc[7'(unbcd(r_par[1]))];
    wire  [31:0] w_toc_last = r_toc[r_last];
    wire         w_gq_point = (r_par[1] == 8'hA0) || (r_par[1] == 8'hA1) || (r_par[1] == 8'hA2)
                           || (is_bcd(r_par[1]) && (r_par[1] != 8'h00)
                               && (unbcd(r_par[1]) <= {1'b0, r_last}));
    wire         w_gq_unused = &{1'b0, w_toc_q[30:19], w_toc_last[30:0]};
    wire  [18:0] w_lk_from = w_toc_lk[18:0] - {7'd0, w_toc_lk[30:19]};   // first frame, pregap and all
    wire  [31:0] w_period  = r_mode[7] ? 32'(SECTOR_CLKS / 2) : 32'(SECTOR_CLKS);

    // The arriving sector (r_rxh: bytes 12-19)
    wire         w_rx_m2   = (r_rxh[31:24] == 8'h02);
    wire         w_rx_rta  = w_rx_m2 && r_rxh[50] && r_rxh[54];          // real-time audio
    // With mode bit 6 it goes to the XA-ADPCM decoder (with bit 3 only of Setfilter's file and
    // channel), with bit 3 one of another file or channel goes nowhere; either way the CPU
    // does not get it
    wire         w_rx_drop = r_trk_data && w_rx_rta && (r_mode[3] || r_mode[6]);
    wire         w_rx_xa   = r_trk_data && w_rx_rta && r_mode[6]
                          && (!r_mode[3] || ((r_rxh[39:32] == r_file) && (r_rxh[47:40] == r_chan)));
    wire         w_rx_take = (r_drv == D_READ) && r_rx_done && (r_sect_tmr == 32'd0);

    // A slot nobody is using
    logic [ 1:0] w_free;
    logic [ 3:0] w_used;
    always_comb begin
        w_used = 4'd0;
        w_used[r_fslot] = 1'b1;
        w_used[r_dslot] = 1'b1;
        if (r_dat_pend) w_used[r_pslot] = 1'b1;
        if (r_aval)     w_used[r_aslot] = 1'b1;
        if (r_nval)     w_used[r_nslot] = 1'b1;
        if (r_xval)     w_used[r_xslot] = 1'b1;
        if (r_xnval)    w_used[r_xnslot] = 1'b1;
        w_free = !w_used[0] ? 2'd0 : !w_used[1] ? 2'd1 : !w_used[2] ? 2'd2 : 2'd3;
    end

    //-----------------------------------------------------------------------------------
    //  Sector buffer: the stream writes, audio and the host read (audio first)
    //-----------------------------------------------------------------------------------
    wire         w_aud_rd  = r_mix_on && (r_mix == 3'd0);
    // XA-ADPCM: a header word (7 + 32 x portion + block / 4) or a data word (10 + 32 x
    // portion + word) of the sector playing; the left block is the pair's even one
    wire         w_xa_rd   = !w_aud_rd && ((r_xe == XE_HDR) || (r_xe == XE_DRD));
    wire  [ 2:0] w_xblk    = r_xci[0] ? {r_xg[1:0], 1'b0} : r_xg;
    wire  [ 9:0] w_xa_wa   = {r_xpt, 5'd0} + ((r_xe == XE_HDR) ? 10'd7 + {8'd0, w_xblk[2]}
                                                                : 10'd10 + {5'd0, r_xj});
    wire         w_host_rd = !w_aud_rd && !w_xa_rd && !r_fword_v && !r_frd && (r_fleft != 12'd0);
    wire  [11:0] w_buf_ra  = w_aud_rd ? slot_base(r_aslot) + {2'd0, r_aidx}
                           : w_xa_rd  ? slot_base(r_xslot) + {2'd0, w_xa_wa}
                                      : slot_base(r_fslot) + {2'd0, r_fptr[11:2]};
    wire         w_buf_we  = r_rx && !r_rx_hdr && r_rx_live && i_img_valid && (r_rx_i[1:0] == 2'd3);
    wire  [11:0] w_buf_wa  = slot_base(r_rx_slot) + {2'd0, r_rx_i[11:2]};
    wire  [31:0] w_buf_wd  = {i_img_data, r_rx_word};
    wire  [31:0] w_buf_q   = r_buf_x ? r_bufx_q : r_buf_q;

    always_ff @(posedge i_clk) begin : BUFFER
        if (w_buf_we && !w_buf_wa[11]) r_buf[w_buf_wa[10:0]] <= w_buf_wd;
        r_buf_q <= r_buf[w_buf_ra[10:0]];
    end : BUFFER
    always_ff @(posedge i_clk) begin : BUFFER_X
        if (w_buf_we && w_buf_wa[11]) r_bufx[w_buf_wa[8:0]] <= w_buf_wd;
        r_bufx_q <= r_bufx[w_buf_ra[8:0]];
        r_buf_x  <= w_buf_ra[11];
    end : BUFFER_X

    //-----------------------------------------------------------------------------------
    //  XA-ADPCM rings and taps (ps1_xa_ref.py has the model)
    //-----------------------------------------------------------------------------------
    // 37800 Hz: output r_xk takes ring[place - 1 - m] x Table(r_xk + 1)[m + 1], m = 0-28.
    // 18900 Hz: phase r_xs (0-6) takes the sample of age a (1-25) x Table(j + 1)[25 + o - a
    // + 1], (j, o) from the phase; the newest (age 0) is not used.
    logic [ 2:0] w_xmj;
    logic signed [6:0] w_xmo;
    always_comb begin
        case (r_xs[2:0])
            3'd0:    begin w_xmj = 3'd6; w_xmo = -7'sd1; end
            3'd1:    begin w_xmj = 3'd0; w_xmo =  7'sd4; end
            3'd2:    begin w_xmj = 3'd1; w_xmo =  7'sd3; end
            3'd3:    begin w_xmj = 3'd2; w_xmo =  7'sd2; end
            3'd4:    begin w_xmj = 3'd3; w_xmo =  7'sd1; end
            3'd5:    begin w_xmj = 3'd4; w_xmo =  7'sd0; end
            default: begin w_xmj = 3'd5; w_xmo = -7'sd1; end
        endcase
    end
    wire signed [ 6:0] w_xage  = r_xrate ? 7'sd25 + w_xmo - signed'({2'd0, r_xm}) : signed'({2'd0, r_xm});
    wire               w_xtap  = !r_xrate || ((w_xage >= 7'sd1) && (w_xage <= 7'sd25));
    wire signed [15:0] w_xcoef = w_xtap ? zigzag(r_xrate ? w_xmj : r_xk, r_xm) : 16'sd0;
    wire        [ 4:0] w_xridx = r_xpos - 5'd1 - w_xage[4:0];
    wire signed [15:0] w_xrd   = r_ring[{r_xch, w_xridx}];
    // A sample in: left (or mono) from the block, right from the next
    wire signed [15:0] w_xdl   = xa_dec(r_xhdr, r_xw, w_xblk, r_xci[4], r_xold[0], r_xolder[0]);
    wire signed [15:0] w_xdr   = xa_dec(r_xhdr, r_xw, w_xblk + 3'd1, r_xci[4], r_xold[1], r_xolder[1]);
    wire               w_ring_we = (r_xclr != 7'd0) || (r_xe == XE_L) || (r_xe == XE_R);
    wire        [ 5:0] w_ring_wa = (r_xclr != 7'd0) ? 6'(r_xclr - 7'd1) : {r_xe == XE_R, r_xpos};
    wire signed [15:0] w_ring_wd = (r_xclr != 7'd0) ? 16'sd0 : (r_xe == XE_R) ? w_xdr : w_xdl;
    always_ff @(posedge i_clk) begin : RING
        if (w_ring_we) r_ring[w_ring_wa] <= w_ring_wd;
    end : RING
    // The engine's steps, for ps1_cdrom_tb's log: a reset, a drop, a sector moved in
    wire         w_xa_idle  = (r_xe == XE_IDLE) && (r_xclr == 7'd0);
    wire         w_xa_rst   = w_xa_idle && r_xrst;
    wire         w_xa_drop  = w_xa_idle && !r_xrst && r_xdrop;
    wire         w_xneed    = r_xrate ? (r_xs >= 4'd7) : (r_xk == 3'd0);
    wire         w_xa_go    = w_xa_idle && !r_xrst && !r_xdrop && !r_xo_v;
    wire         w_xa_move  = w_xa_go && r_xnval && (w_xneed ? !r_xval : !r_xact);

    always_ff @(posedge i_clk) begin : TOC
        if (r_rx && r_rx_hdr && i_img_valid && (r_rx_i >= 12'd32) && (r_rx_i < 12'd428)
            && (r_rx_i[1:0] == 2'd3)) begin
            r_toc[7'((r_rx_i - 12'd28) >> 2)] <= {i_img_data, r_rx_word};
        end
    end : TOC

    //-----------------------------------------------------------------------------------
    //  Host accesses
    //-----------------------------------------------------------------------------------
    wire         w_commit  = i_sel && (i_we || i_re) && !o_ack;
    wire         w_write   = w_commit && i_we;
    wire         w_read    = w_commit && i_re && !i_we;
    wire         w_rd_hsts = w_read && i_byte_en[0];
    wire         w_rd_rsp  = w_read && (i_byte_en[1:0] == 2'b10);
    wire         w_rd_dat  = w_read && (i_byte_en[2:0] == 3'b100);
    wire         w_dat_rdy = (r_fleft == 12'd0) || r_fword_v;   // a data byte can be taken
    wire         w_dat_take = w_rd_dat && w_dat_rdy;
    wire  [ 7:0] w_dat_byte = (r_fleft == 12'd0) ? r_fpad : r_fword[8 * r_fptr[1:0] +: 8];
    wire  [ 7:0] w_hsts    = {r_cmd_pend, r_fleft != 12'd0, r_rsp_rd < r_rsp_n,
                              r_par_n != 5'd16, r_par_n == 5'd0, r_xact, r_index};
    wire  [ 7:0] w_hint    = {3'b111, r_index[0] ? {2'b00, r_if} : r_ie};
    wire  [ 7:0] w_rsp     = ({1'b0, r_rsp_rd[3:0]} < r_rsp_n) ? r_rsp[r_rsp_rd[3:0]] : 8'h00;

    wire  [ 2:0] w_if_ack  = (w_write && i_byte_en[3] && r_index == 2'd1) ? i_wdat[26:24] : 3'd0;
    wire         w_req_wr  = w_write && i_byte_en[3] && (r_index == 2'd0);

    assign o_irq      = |(r_if & r_ie[2:0]);
    assign o_dma_req  = r_fword_v;
    assign o_dma_rdat = (r_fleft == 12'd0) ? {4{r_fpad}} : r_fword;

    // Bytes leaving the data FIFO this clock: one for the CPU, the rest of a word for DMA
    wire  [ 2:0] w_pop     = (r_fleft == 12'd0) ? 3'd0
                           : i_dma_rd           ? 3'd4 - {1'b0, r_fptr[1:0]}
                           : w_dat_take         ? 3'd1 : 3'd0;

    //-----------------------------------------------------------------------------------
    //  Tasks (all nonblocking: a later assignment in the clock wins)
    //-----------------------------------------------------------------------------------
    // An interrupt with n response bytes; the first two here, others by the caller
    task automatic raise(input logic [2:0] int_no, input logic [4:0] n,
                         input logic [7:0] b0, input logic [7:0] b1);
        r_if     <= int_no;
        r_rsp_n  <= n;
        r_rsp_rd <= 5'd0;
        r_rsp[0] <= b0;
        r_rsp[1] <= b1;
    endtask
    // The command is done: its first response
    task automatic answer(input logic [2:0] int_no, input logic [4:0] n,
                          input logic [7:0] b0, input logic [7:0] b1);
        raise(int_no, n, b0, b1);
        r_cmd_pend <= 1'b0;
        r_par_n    <= 5'd0;
        r_ex       <= X_IDLE;
    endtask
    task automatic ok();
        answer(3'd3, 5'd1, w_stat, 8'h00);
    endtask
    task automatic refuse(input logic [7:0] code);
        answer(3'd5, 5'd2, w_stat | 8'h01, code);
    endtask
    task automatic second(input t_sec kind, input logic [31:0] clks);
        r_sec_pend <= 1'b1;
        r_sec_kind <= kind;
        r_sec_tmr  <= clks;
    endtask
    // Forget the sectors on their way
    task automatic drop_stream();
        r_rx_live  <= 1'b0;
        r_rx_done  <= 1'b0;
        r_dat_pend <= 1'b0;
        r_rep_pend <= 1'b0;
        r_end_pend <= 1'b0;
        r_aval     <= 1'b0;
        r_nval     <= 1'b0;
        r_seek_hdr <= 1'b0;
        r_ff       <= 2'd0;
        r_xdrop    <= 1'b1;                     // XA-ADPCM sectors too, once the engine is idle
    endtask
    task automatic seek(input logic [18:0] lba, input t_after after, input logic here);
        drop_stream();
        r_drv       <= D_SEEK;
        r_after     <= after;
        r_seek_tmr  <= (here ? 32'd0 : 32'(SEEK_CLKS)
                        + {7'd0, (lba > r_cur) ? lba - r_cur : r_cur - lba, 6'd0})
                     + (r_motor ? 32'd0 : 32'(SPIN_CLKS));
        r_cur       <= lba;
        r_pos_dirty <= 1'b1;
        r_loc_pend  <= 1'b0;
        r_hdr_v     <= 1'b0;
        r_sec_pend  <= 1'b0;
        r_xrst      <= 1'b1;                    // XA-ADPCM decoder reset (VERIFY)
    endtask
    // XA-ADPCM: a sample in from the sector playing; on to the next or to the taps
    task automatic xa_next();
        r_xpos <= r_xpos + 5'd1;
        r_xn   <= r_xn - 3'd1;
        if (r_xn == 3'd1) begin
            r_xe <= XE_MAC; r_xm <= 5'd0; r_xch <= 1'b0; r_xacc <= 40'sd0;
        end else r_xe <= XE_HDR;
        if (r_xj != 5'd27) r_xj <= r_xj + 5'd1;
        else begin
            r_xj <= 5'd0;
            if (r_xg != ((r_xci[4] ? 3'd3 : 3'd7) >> r_xci[0])) r_xg <= r_xg + 3'd1;
            else begin
                r_xg <= 3'd0;
                if (r_xpt != 5'd17) r_xpt <= r_xpt + 5'd1;
                else r_xval <= 1'b0;            // the sector has played: its slot is free
            end
        end
    endtask
    task automatic request(input logic [18:0] lba);
        r_rx      <= 1'b1;
        r_rx_hdr  <= 1'b0;
        r_rx_live <= 1'b1;
        r_rx_i    <= 12'd0;
        r_rx_slot <= w_free;
        o_img_req <= 1'b1;
        o_img_hdr <= 1'b0;
        o_img_lba <= {1'b0, lba};
    endtask
    task automatic name9(input logic [71:0] s);
        answer(3'd3, 5'd9, s[71:64], s[63:56]);
        for (int i = 2; i < 9; i++) r_rsp[i] <= s[8 * (8 - i) +: 8];
    endtask

    // Parameters a command takes: w_par_ok
    logic        w_par_ok, w_need_disc;
    always_comb begin
        case (r_cmd)
            8'h02:                w_par_ok = (r_par_n == 5'd3);
            8'h03:                w_par_ok = (r_par_n <= 5'd1);
            8'h0D:                w_par_ok = (r_par_n == 5'd2);
            8'h0E, 8'h12, 8'h14:  w_par_ok = (r_par_n == 5'd1);
            8'h1D:                w_par_ok = (r_par_n == 5'd2);
            8'h19:                w_par_ok = (r_par_n != 5'd0);
            8'h1C:                w_par_ok = 1'b1;
            default:              w_par_ok = (r_par_n == 5'd0);
        endcase
        w_need_disc = ((r_cmd >= 8'h02) && (r_cmd <= 8'h09)) || ((r_cmd >= 8'h0B) && (r_cmd <= 8'h0D))
                   || ((r_cmd >= 8'h10) && (r_cmd <= 8'h16)) || (r_cmd == 8'h1B) || (r_cmd == 8'h1D);
    end

    // A tick with a sample to play (Play's first waits for its track to be looked up)
    wire         w_tick_run = r_aval && !(r_afirst && (r_pos_dirty || (r_ex != X_IDLE)));
    wire         w_nlba_end = (r_fetch >= r_leadout);

    always_ff @(posedge i_clk or negedge i_rst_n) begin : MAIN
        if (!i_rst_n) begin
            o_ack <= 1'b0; o_rdat <= 32'd0;
            r_index <= 2'd0; r_ie <= 5'd0; r_if <= 3'd0; r_par_n <= 5'd0;
            r_cmd <= 8'd0; r_cmd_pend <= 1'b0; r_rsp_n <= 5'd0; r_rsp_rd <= 5'd0;
            r_cmd_tmr <= 32'd0; r_sec_tmr <= 32'd0; r_seek_tmr <= 32'd0; r_sect_tmr <= 32'd0;
            r_gap <= 16'd0;
            for (int i = 0; i < 16; i++) begin r_par[i] <= 8'd0; r_rsp[i] <= 8'd0; end
            for (int i = 0; i < 4; i++) begin
                r_atv_w[i] <= i[0] ? 8'h00 : 8'h80;
                r_atv[i]   <= i[0] ? 8'h00 : 8'h80;
            end
            for (int i = 0; i < 8; i++) r_rep[i] <= 8'd0;
            r_gq_ctl <= 8'd0; r_gq_pt <= 8'd0; r_gq_m <= 8'd0; r_gq_s <= 8'd0; r_gq_f <= 8'd0;
            r_gq_tmr <= 32'd0;
            r_bfrd <= 1'b0; r_fslot <= 2'd0; r_dslot <= 2'd0; r_pslot <= 2'd0;
            r_dfull <= 1'b0; r_dnew <= 1'b0; r_dvalid <= 1'b0; r_sm2 <= 4'd0;
            r_fptr <= 12'd0; r_fleft <= 12'd0; r_fpad_at <= 12'd0; r_fword <= 32'd0;
            r_fword_v <= 1'b0; r_frd <= 1'b0; r_fpad <= 8'd0; r_half <= 1'b0;
            r_ex <= X_IDLE; r_lk_ret <= X_IDLE; r_cv_ret <= X_IDLE;
            r_lk_lba <= 19'd0; r_lk_i <= 7'd1; r_lk_trk <= 7'd1; r_lk_start <= 19'd0;
            r_lk_next <= 19'd0; r_lk_data <= 1'b0;
            r_cv_f <= 19'd0; r_cv_m <= 8'd0; r_cv_s <= 8'd0;
            r_cv_mm <= 8'd0; r_cv_ss <= 8'd0; r_cv_ff <= 8'd0;
            r_rel_m <= 8'd0; r_rel_s <= 8'd0; r_rel_f <= 8'd0;
            r_door_pend <= 1'b0; r_sec_pend <= 1'b0; r_dat_pend <= 1'b0;
            r_rep_pend <= 1'b0; r_end_pend <= 1'b0; r_sec_kind <= S_STAT; r_init_busy <= 1'b0;
            r_drv <= D_IDLE; r_after <= A_SEEKL; r_mode <= 8'h20; r_file <= 8'd0; r_chan <= 8'd0;
            r_full <= 1'b1; r_mute <= 1'b0; r_motor <= 1'b0; r_shell <= 1'b0; r_iderr <= 1'b0;
            r_loc <= 19'd0; r_cur <= 19'd0; r_fetch <= 19'd0; r_loc_pend <= 1'b0;
            r_pos_dirty <= 1'b0; r_trk <= 7'd1; r_trk_start <= 19'd0; r_trk_next <= 19'd0;
            r_trk_data <= 1'b1; r_hdr <= 64'd0; r_hdr_v <= 1'b0; r_seek_hdr <= 1'b0;
            r_rx <= 1'b0; r_rx_hdr <= 1'b0; r_rx_live <= 1'b0; r_rx_done <= 1'b0;
            r_rx_slot <= 2'd0; r_rx_i <= 12'd0; r_rx_word <= 24'd0; r_rxh <= 64'd0;
            r_toc_need <= 1'b1; r_toc_ok <= 1'b0; r_present_q <= 1'b0; r_magic <= 1'b0; r_data1 <= 1'b0;
            r_last <= 7'd0; r_leadout <= 19'd0; r_region <= 32'd0;
            r_aslot <= 2'd0; r_nslot <= 2'd0; r_aval <= 1'b0; r_nval <= 1'b0; r_afirst <= 1'b0;
            r_nlba <= 19'd0; r_aidx <= 10'd0; r_atick <= 16'd0; r_ff <= 2'd0;
            r_mix <= 3'd0; r_mix_on <= 1'b0; r_mix_s <= 1'b0; r_sl <= 16'sd0; r_sr <= 16'sd0;
            r_ml <= 26'sd0; r_mr <= 26'sd0; r_peak_l <= 15'd0; r_peak_r <= 15'd0; r_peak <= 16'd0;
            o_cdda_l <= 16'd0; o_cdda_r <= 16'd0; o_cdda_valid <= 1'b0; r_mix_x <= 1'b0;
            r_xe <= XE_IDLE; r_xval <= 1'b0; r_xnval <= 1'b0; r_xslot <= 2'd0; r_xnslot <= 2'd0;
            r_xci <= 8'd0; r_xnci <= 8'd0; r_xpt <= 5'd0; r_xj <= 5'd0; r_xg <= 3'd0;
            r_xrate <= 1'b0; r_xst <= 1'b0; r_xact <= 1'b0; r_xdrop <= 1'b0; r_xrst <= 1'b1;
            r_xclr <= 7'd0; r_xk <= 3'd0; r_xs <= 4'd9; r_xn <= 3'd0; r_xpos <= 5'd0;
            r_xm <= 5'd0; r_xch <= 1'b0; r_xhdr <= 32'd0; r_xw <= 32'd0; r_xacc <= 40'sd0;
            r_xo_l <= 16'sd0; r_xo_r <= 16'sd0; r_xo_v <= 1'b0; r_adpmute <= 1'b0;
            for (int i = 0; i < 2; i++) begin r_xold[i] <= 16'sd0; r_xolder[i] <= 16'sd0; end
            o_img_req <= 1'b0; o_img_hdr <= 1'b0; o_img_lba <= 20'd0;
        end else begin
            o_img_req    <= 1'b0;
            o_cdda_valid <= 1'b0;
            if (r_cmd_tmr  != 32'd0) r_cmd_tmr  <= r_cmd_tmr  - 32'd1;
            if (r_sec_tmr  != 32'd0) r_sec_tmr  <= r_sec_tmr  - 32'd1;
            if (r_seek_tmr != 32'd0) r_seek_tmr <= r_seek_tmr - 32'd1;
            if (r_sect_tmr != 32'd0) r_sect_tmr <= r_sect_tmr - 32'd1;
            if (r_gap      != 16'd0) r_gap      <= r_gap      - 16'd1;

            //---------------------------------------------------------------------------
            // Host reads, and the acknowledge of an interrupt (before the executor, which
            // raises the next one only when there is none)
            //---------------------------------------------------------------------------
            o_ack <= w_write || w_rd_hsts || w_rd_rsp || (w_read && !w_rd_hsts && !w_rd_rsp && !w_rd_dat)
                  || (w_dat_take && (!i_byte_en[3] || r_half));
            if (w_rd_hsts) o_rdat <= {4{w_hsts}};
            else if (w_rd_rsp) begin
                o_rdat   <= {4{w_rsp}};
                r_rsp_rd <= (r_rsp_rd == 5'd31) ? 5'd16 : r_rsp_rd + 5'd1;
            end else if (w_dat_take) begin
                if (r_half) o_rdat[31:24] <= w_dat_byte;
                else        o_rdat        <= {4{w_dat_byte}};
                r_half <= i_byte_en[3] && !r_half;
            end else if (w_read && !w_rd_dat) o_rdat <= {4{w_hint}};

            r_if <= r_if & ~w_if_ack;
            if ((r_if != 3'd0) && ((r_if & ~w_if_ack) == 3'd0)) begin
                r_rsp_n  <= 5'd0;
                r_rsp_rd <= 5'd0;
                r_gap    <= 16'(INT_GAP_CLKS);
            end

            //---------------------------------------------------------------------------
            // Sector data FIFO
            //---------------------------------------------------------------------------
            r_frd <= w_host_rd;
            if (r_frd) begin
                r_fword   <= w_buf_q;
                r_fword_v <= 1'b1;
                if (r_fptr[11:2] == r_fpad_at[11:2]) r_fpad <= w_buf_q[7:0];
            end
            if (w_pop != 3'd0) begin
                r_fptr  <= r_fptr + {9'd0, w_pop};
                r_fleft <= r_fleft - {9'd0, w_pop};
                if (({1'b0, r_fptr[1:0]} + w_pop) == 3'd4) r_fword_v <= 1'b0;
            end
            if (w_req_wr) begin
                r_bfrd <= i_wdat[31];
                if (!i_wdat[31]) begin
                    r_fleft <= 12'd0; r_fword_v <= 1'b0; r_frd <= 1'b0;
                end else if (r_dvalid && (!r_bfrd || r_dnew || (r_fleft == 12'd0))) begin
                    // Take the sector of the last INT1
                    r_fslot   <= r_dslot;
                    r_dnew    <= 1'b0;
                    r_fptr    <= r_dfull ? 12'd12 : r_sm2[r_dslot] ? 12'd24 : 12'd16;
                    r_fleft   <= r_dfull ? 12'h924 : 12'h800;
                    r_fpad_at <= r_dfull ? 12'd12 + 12'h920
                                         : (r_sm2[r_dslot] ? 12'd24 : 12'd16) + 12'h7F8;
                    r_fword_v <= 1'b0; r_frd <= 1'b0;
                end
            end

            //---------------------------------------------------------------------------
            // Image stream
            //---------------------------------------------------------------------------
            if (r_rx && i_img_valid) begin
                r_rx_i    <= r_rx_i + 12'd1;
                r_rx_word <= {i_img_data, r_rx_word[23:8]};
                if (r_rx_hdr) begin
                    case (r_rx_i)
                        12'd3:   r_magic <= ({i_img_data, r_rx_word} == "TDAI");    // "IADT"
                        12'd7:   if ({i_img_data, r_rx_word} != "1SPM") r_magic <= 1'b0;  // "MPS1"
                        12'd10:  r_last <= i_img_data[6:0];
                        12'd15:  r_leadout <= r_rx_word[18:0];
                        12'd23:  r_region <= {i_img_data, r_rx_word};
                        12'd35:  r_data1 <= i_img_data[7];
                        12'd511: begin
                            r_rx        <= 1'b0;
                            r_toc_ok    <= r_magic;
                            r_motor     <= r_magic;
                            r_iderr     <= 1'b0;
                            r_cur       <= 19'd0;
                            r_pos_dirty <= 1'b1;
                        end
                        default: ;
                    endcase
                end else begin
                    if (r_rx_i >= 12'd12 && r_rx_i < 12'd20) r_rxh <= {i_img_data, r_rxh[63:8]};
                    if (r_rx_i == 12'(FRAME - 1)) begin
                        r_rx      <= 1'b0;
                        r_rx_done <= r_rx_live;
                    end
                end
            end

            // The door: a disc taken out stops everything; a new one's contents are read
            r_present_q <= i_img_present;
            if (!i_img_present) begin
                r_toc_need <= 1'b1;
                r_toc_ok   <= 1'b0;
            end else if (r_toc_need && !r_rx) begin
                r_toc_need <= 1'b0;
                r_rx <= 1'b1; r_rx_hdr <= 1'b1; r_rx_live <= 1'b0; r_rx_i <= 12'd0;
                o_img_req <= 1'b1; o_img_hdr <= 1'b1; o_img_lba <= 20'd0;
            end
            if (!i_img_present && r_rx) r_rx <= 1'b0;           // (its bytes will not come)

            //---------------------------------------------------------------------------
            // XA-ADPCM engine: the next output, taking in the samples it needs (six at
            // 37800 Hz phase 0, one at 18900 Hz phase 7-9) from the sector playing, else
            // moving the next one in, else waiting (before the drive: a sector arriving
            // there as the next is moved out is kept)
            //---------------------------------------------------------------------------
            if (r_xclr != 7'd0) r_xclr <= r_xclr - 7'd1;
            case (r_xe)
                XE_IDLE:
                    if (w_xa_rst) begin                 // history, rings and phases
                        r_xrst <= 1'b0; r_xdrop <= 1'b0; r_xclr <= 7'd64;
                        r_xval <= 1'b0; r_xnval <= 1'b0; r_xact <= 1'b0; r_xo_v <= 1'b0;
                        for (int i = 0; i < 2; i++) begin r_xold[i] <= 16'sd0; r_xolder[i] <= 16'sd0; end
                        r_xpos <= 5'd0; r_xk <= 3'd0; r_xs <= 4'd9; r_xrate <= 1'b0; r_xst <= 1'b0;
                    end else if (w_xa_drop) begin
                        r_xdrop <= 1'b0;
                        r_xval <= 1'b0; r_xnval <= 1'b0; r_xact <= 1'b0; r_xo_v <= 1'b0;
                    end else if (w_xa_move) begin
                        r_xval  <= 1'b1;   r_xslot <= r_xnslot; r_xci <= r_xnci;
                        r_xrate <= r_xnci[2]; r_xnval <= 1'b0; r_xact <= 1'b1;
                        r_xpt   <= 5'd0;   r_xg    <= 3'd0;     r_xj  <= 5'd0;
                    end else if (w_xa_go) begin
                        if (w_xneed && r_xval) begin
                            r_xn <= r_xrate ? 3'd1 : 3'd6;
                            if (r_xrate) r_xs <= r_xs - 4'd7;
                            r_xe <= XE_HDR;
                        end else if (!w_xneed && r_xact) begin
                            r_xe <= XE_MAC; r_xm <= 5'd0; r_xch <= 1'b0; r_xacc <= 40'sd0;
                        end else if (w_xneed) r_xact <= 1'b0;   // nothing to play
                    end
                XE_HDR:  if (w_xa_rd) r_xe <= XE_HCAP;
                XE_HCAP: begin r_xhdr <= w_buf_q; r_xe <= XE_DRD; end
                XE_DRD:  if (w_xa_rd) r_xe <= XE_DCAP;
                XE_DCAP: begin r_xw <= w_buf_q; r_xe <= XE_L; end
                XE_L: begin
                    r_xold[0] <= w_xdl; r_xolder[0] <= r_xold[0];
                    r_xst     <= r_xci[0];
                    if (r_xci[0]) r_xe <= XE_R;
                    else xa_next();
                end
                XE_R: begin
                    r_xold[1] <= w_xdr; r_xolder[1] <= r_xold[1];
                    xa_next();
                end
                XE_MAC: begin
                    if (r_xm != 5'd28) begin
                        r_xacc <= r_xacc + 40'(w_xrd * w_xcoef);
                        r_xm   <= r_xm + 5'd1;
                    end else if (!r_xch) begin
                        r_xo_l <= clamp_acc(r_xacc + 40'(w_xrd * w_xcoef));
                        r_xo_r <= clamp_acc(r_xacc + 40'(w_xrd * w_xcoef));
                        if (r_xst) begin r_xch <= 1'b1; r_xm <= 5'd0; r_xacc <= 40'sd0; end
                        else r_xe <= XE_OUT;
                    end else begin
                        r_xo_r <= clamp_acc(r_xacc + 40'(w_xrd * w_xcoef));
                        r_xe   <= XE_OUT;
                    end
                end
                XE_OUT: begin
                    r_xo_v <= 1'b1;
                    if (r_xrate) r_xs <= r_xs + 4'd3;
                    else r_xk <= (r_xk == 3'd6) ? 3'd0 : r_xk + 3'd1;
                    r_xe   <= XE_IDLE;
                end
                default: r_xe <= XE_IDLE;
            endcase

            //---------------------------------------------------------------------------
            // The drive
            //---------------------------------------------------------------------------
            case (r_drv)
                D_SEEK: if (r_seek_tmr == 32'd0 && !r_pos_dirty && (r_ex == X_IDLE)) begin
                    r_motor <= 1'b1;
                    if (r_cur >= r_leadout) begin               // nothing there
                        r_drv <= D_IDLE;
                        second(S_ERR, 32'd0);
                    end else case (r_after)
                        A_SEEKL: begin                          // data: up to a sector's header
                            if (!r_trk_data) begin
                                r_drv   <= D_IDLE;
                                r_motor <= 1'b0;
                                second(S_ERR, 32'd0);
                            end else if (r_rx_done) begin
                                r_rx_done  <= 1'b0;
                                r_seek_hdr <= 1'b0;
                                r_hdr      <= r_rxh;
                                r_hdr_v    <= 1'b1;
                                r_drv      <= D_IDLE;
                                second(S_STAT, 32'd0);
                            end else if (!r_rx && !r_seek_hdr) begin
                                r_seek_hdr <= 1'b1;
                                request(r_cur);
                            end
                        end
                        A_SEEKP: begin
                            r_drv <= D_IDLE;
                            second(S_STAT, 32'd0);
                        end
                        A_READ: begin
                            r_drv      <= D_READ;
                            r_fetch    <= r_cur;
                            r_sect_tmr <= w_period - 32'd1;
                        end
                        default: begin
                            r_drv    <= D_PLAY;
                            r_fetch  <= r_cur;
                            r_afirst <= 1'b1;
                        end
                    endcase
                end
                D_READ: begin
                    if (w_rx_take) begin                        // a sector is in
                        r_sect_tmr  <= w_period - 32'd1;
                        r_rx_done   <= 1'b0;
                        r_cur       <= r_fetch;
                        r_pos_dirty <= 1'b1;
                        r_fetch     <= r_fetch + 19'd1;
                        r_hdr       <= r_rxh;
                        r_hdr_v     <= 1'b1;
                        if (!w_rx_drop) begin
                            r_dat_pend       <= 1'b1;
                            r_pslot          <= r_rx_slot;
                            r_sm2[r_rx_slot] <= w_rx_m2;
                        end
                        if (w_rx_xa) begin                      // the next to play (a newer
                            r_xnval  <= 1'b1;                   // one replaces it: VERIFY)
                            r_xnslot <= r_rx_slot;
                            r_xnci   <= r_rxh[63:56];
                        end
                    end else if (!r_rx && !r_rx_done) begin
                        if (w_nlba_end) begin                   // past the last sector
                            if (!r_dat_pend) begin
                                r_drv <= D_IDLE; r_motor <= 1'b0; r_end_pend <= 1'b1;
                            end
                        end else if (!(&w_used)) request(r_fetch);  // (with a slot free)
                    end
                end
                D_PLAY: begin
                    if (r_rx_done && !r_nval) begin
                        r_rx_done <= 1'b0;
                        r_nval    <= 1'b1;
                        r_nslot   <= r_rx_slot;
                        r_nlba    <= r_fetch;
                        case (r_ff)
                            2'd1:    r_fetch <= r_fetch + 19'(FF_STEP);
                            2'd2:    if (r_fetch < 19'(FF_STEP)) begin
                                         r_fetch <= 19'd0; r_ff <= 2'd0;
                                     end else r_fetch <= r_fetch - 19'(FF_STEP);
                            default: r_fetch <= r_fetch + 19'd1;
                        endcase
                    end else if (!r_rx && !r_rx_done && !r_nval && !w_nlba_end)
                        request(r_fetch);
                    if (!r_aval) begin
                        if (r_nval) begin                       // on to the next sector
                            if (r_mode[1] && !r_afirst && (r_nlba >= r_trk_next)) begin
                                drop_stream();                  // autopause, at the track's end
                                r_drv      <= D_IDLE;
                                r_end_pend <= 1'b1;
                            end else begin
                                r_aval      <= 1'b1;
                                r_aslot     <= r_nslot;
                                r_nval      <= 1'b0;
                                r_aidx      <= 10'd0;
                                r_cur       <= r_nlba;
                                r_pos_dirty <= 1'b1;
                            end
                        end else if (w_nlba_end && !r_rx && !r_rx_done) begin
                            drop_stream();                      // the end of the disc
                            r_drv <= D_IDLE; r_motor <= 1'b0; r_end_pend <= 1'b1;
                        end
                    end
                end
                default: ;
            endcase

            //---------------------------------------------------------------------------
            // Audio out: read the sample, two products a side, clamp
            //---------------------------------------------------------------------------
            if (r_atick != 16'd0) r_atick <= r_atick - 16'd1;
            else begin                                          // (always: the SPU's phase)
                r_atick  <= (r_mode[7] && (r_drv == D_PLAY)) ? 16'(SAMPLE_CLKS / 2 - 1)
                                                             : 16'(SAMPLE_CLKS - 1);
                r_mix_on <= 1'b1;
                r_mix    <= 3'd0;
                r_mix_s  <= w_tick_run;
                r_mix_x  <= r_xo_v;
            end
            if (r_mix_on) begin
                r_mix <= r_mix + 3'd1;
                case (r_mix)
                    3'd1: begin
                        r_sl <= (r_mix_s && !r_trk_data) ? signed'(w_buf_q[15: 0])
                              : (r_mix_x && !r_adpmute)  ? r_xo_l : 16'sd0;
                        r_sr <= (r_mix_s && !r_trk_data) ? signed'(w_buf_q[31:16])
                              : (r_mix_x && !r_adpmute)  ? r_xo_r : 16'sd0;
                        if (r_mix_x) r_xo_v <= 1'b0;
                    end
                    3'd2: begin
                        r_ml <= 26'(r_sl * signed'({1'b0, r_atv[0]}));
                        r_mr <= 26'(r_sr * signed'({1'b0, r_atv[2]}));
                        if (mag(r_sl) > r_peak_l) r_peak_l <= mag(r_sl);
                        if (mag(r_sr) > r_peak_r) r_peak_r <= mag(r_sr);
                    end
                    3'd3: begin
                        r_ml <= r_ml + 26'(r_sr * signed'({1'b0, r_atv[3]}));
                        r_mr <= r_mr + 26'(r_sl * signed'({1'b0, r_atv[1]}));
                    end
                    3'd4: begin
                        o_cdda_l     <= r_mute ? 16'd0 : clamp16(r_ml >>> 7);
                        o_cdda_r     <= r_mute ? 16'd0 : clamp16(r_mr >>> 7);
                        o_cdda_valid <= 1'b1;
                        r_mix_on     <= 1'b0;
                        if (r_mix_s && r_aval) begin
                            if (r_aidx == 10'(SLOTWORDS - 1)) begin     // the sector has played
                                r_aval   <= 1'b0;
                                r_afirst <= 1'b0;
                                r_peak   <= r_peak[15] ? {1'b0, r_peak_l} : {1'b1, r_peak_r};
                                r_peak_l <= 15'd0;
                                r_peak_r <= 15'd0;
                            end else r_aidx <= r_aidx + 10'd1;
                        end
                    end
                    default: ;
                endcase
            end

            //---------------------------------------------------------------------------
            // Executor: commands, interrupts, and where the head is
            //---------------------------------------------------------------------------
            case (r_ex)
                X_IDLE: begin
                    if (r_pos_dirty) begin
                        r_pos_dirty <= 1'b0;
                        r_lk_lba    <= r_cur;
                        r_lk_ret    <= X_POS;
                        r_ex        <= X_LK;
                    end else if ((r_if == 3'd0) && (r_gap == 16'd0)) begin
                        if (r_door_pend) begin
                            r_door_pend <= 1'b0;
                            raise(3'd5, 5'd2, 8'h11, 8'h08);
                        end else if (r_cmd_pend && (r_cmd_tmr == 32'd0))
                            r_ex <= X_EXEC;
                        else if (r_sec_pend && (r_sec_tmr == 32'd0)) begin
                            r_sec_pend  <= 1'b0;
                            r_init_busy <= 1'b0;
                            case (r_sec_kind)
                                S_STOP: begin
                                    r_motor <= 1'b0; r_cur <= 19'd0; r_pos_dirty <= 1'b1;
                                    raise(3'd2, 5'd1, w_stat & ~8'h02, 8'h00);
                                end
                                S_ID: begin
                                    for (int i = 2; i < 8; i++) r_rsp[i] <= 8'h00;
                                    if (!w_disc) raise(3'd5, 5'd8, 8'h08, 8'h40);
                                    else if (r_region == 32'd0) begin           // not licensed
                                        r_iderr  <= 1'b1;
                                        raise(3'd5, 5'd8, w_stat | 8'h08, r_data1 ? 8'h80 : 8'h90);
                                        r_rsp[2] <= r_data1 ? 8'h20 : 8'h00;
                                    end else begin
                                        raise(3'd2, 5'd8, w_stat, 8'h00);
                                        r_rsp[2] <= r_data1 ? 8'h20 : 8'h00;
                                        for (int i = 0; i < 4; i++) r_rsp[4 + i] <= r_region[8 * i +: 8];
                                    end
                                end
                                S_ERR:   raise(3'd5, 5'd2, w_stat | 8'h04, 8'h04);
                                S_SESS:  raise(3'd5, 5'd2, w_stat | 8'h04, 8'h40);
                                S_GETQ: begin                   // 10 bytes of Q, the peak's low byte
                                    raise(3'd2, 5'd11, r_gq_ctl, 8'h00);
                                    r_rsp[2] <= r_gq_pt;
                                    for (int i = 3; i < 7; i++) r_rsp[i] <= 8'h00;
                                    r_rsp[7] <= r_gq_m; r_rsp[8] <= r_gq_s; r_rsp[9] <= r_gq_f;
                                    r_rsp[10] <= r_peak[7:0];
                                end
                                S_MOTOR: begin
                                    r_motor <= w_disc;
                                    raise(3'd2, 5'd1, (w_stat & ~8'h02) | {6'd0, w_disc, 1'b0}, 8'h00);
                                end
                                default: raise(3'd2, 5'd1, w_stat, 8'h00);
                            endcase
                        end else if (r_dat_pend && !w_rx_take) begin    // (a newer one this clock: next)
                            r_dat_pend <= 1'b0;
                            r_dslot    <= r_pslot;
                            r_dfull    <= r_full;
                            r_dnew     <= 1'b1;
                            r_dvalid   <= 1'b1;
                            raise(3'd1, 5'd1, w_stat, 8'h00);
                        end else if (r_rep_pend) begin
                            r_rep_pend <= 1'b0;
                            raise(3'd1, 5'd8, w_stat, r_rep[1]);
                            for (int i = 2; i < 8; i++) r_rsp[i] <= r_rep[i];
                        end else if (r_end_pend) begin
                            r_end_pend <= 1'b0;
                            raise(3'd4, 5'd1, w_stat, 8'h00);
                        end
                    end
                end

                //-----------------------------------------------------------------------
                X_EXEC: begin
                    if ((r_cmd == 8'h00) || (r_cmd == 8'h17) || (r_cmd == 8'h18)
                        || (r_cmd > 8'h1E))                   refuse(8'h40);
                    else if (!w_par_ok)                       refuse(8'h20);
                    else if (w_need_disc && !w_disc)          refuse(8'h80);
                    else case (r_cmd)
                        8'h01: begin                            // Nop
                            ok();
                            if (i_img_present) r_shell <= 1'b0;
                        end
                        8'h02:                                  // Setloc
                            if (!is_bcd(r_par[0]) || !is_bcd(r_par[1]) || !is_bcd(r_par[2])
                                || (r_par[1] >= 8'h60) || (r_par[2] >= 8'h75)) refuse(8'h10);
                            else begin
                                r_loc      <= w_par_lba[18:0];
                                r_loc_pend <= 1'b1;
                                ok();
                            end
                        8'h03:                                  // Play
                            if ((r_par_n != 5'd0) && (r_par[0] != 8'h00)) r_ex <= X_PLAYT;
                            else if ((r_drv == D_PLAY) && !r_loc_pend && (r_ff == 2'd0)) ok();
                            else r_ex <= X_GOPLAY;
                        8'h04, 8'h05:                           // Forward, backward
                            if ((r_drv != D_PLAY) || r_afirst) refuse(8'h80);
                            else begin
                                r_ff <= r_cmd[0] ? 2'd2 : 2'd1;
                                ok();
                            end
                        8'h06, 8'h1B: begin                     // ReadN, ReadS: the target's track
                            r_lk_lba <= w_target;
                            r_lk_ret <= X_READ;
                            r_ex     <= X_LK;
                        end
                        8'h07:                                  // MotorOn
                            if (r_motor) refuse(8'h20);
                            else begin ok(); second(S_MOTOR, 32'(SPIN_CLKS)); end
                        8'h08: begin                            // Stop
                            answer(3'd3, 5'd1, w_stat & 8'h1F, 8'h00);
                            drop_stream();
                            r_drv      <= D_IDLE;
                            r_loc_pend <= 1'b0;
                            r_hdr_v    <= 1'b0;
                            second(S_STOP, r_motor ? 32'(STOP_CLKS) : 32'(PAUSED_CLKS));
                        end
                        8'h09:                                  // Pause
                            if (r_drv == D_SEEK) refuse(8'h80);
                            else begin
                                ok();
                                drop_stream();
                                r_drv <= D_IDLE;
                                second(S_STAT, (r_drv == D_IDLE) ? 32'(PAUSED_CLKS)
                                             : r_mode[7]         ? 32'(PAUSE_CLKS / 2)
                                                                 : 32'(PAUSE_CLKS));
                            end
                        8'h0A:                                  // Init
                            if (r_init_busy) begin              // dropped without an answer
                                r_cmd_pend <= 1'b0; r_par_n <= 5'd0; r_ex <= X_IDLE;
                            end else begin
                                ok();
                                drop_stream();
                                r_drv       <= D_IDLE;
                                r_mode      <= 8'h20;
                                r_full      <= 1'b1;
                                r_mute      <= 1'b0;
                                r_loc_pend  <= 1'b0;
                                r_init_busy <= 1'b1;
                                r_xrst      <= 1'b1;
                                second(S_MOTOR, 32'(INIT_CLKS));
                            end
                        8'h0B: begin ok(); r_mute <= 1'b1; end
                        8'h0C: begin ok(); r_mute <= 1'b0; end
                        8'h0D: begin                            // Setfilter
                            ok();
                            r_file <= r_par[0];
                            r_chan <= r_par[1];
                        end
                        8'h0E: begin                            // Setmode
                            ok();
                            r_mode <= r_par[0];
                            if (!r_par[0][4]) r_full <= r_par[0][5];
                        end
                        8'h0F: begin                            // Getparam
                            answer(3'd3, 5'd5, w_stat, r_mode);
                            r_rsp[2] <= 8'h00; r_rsp[3] <= r_file; r_rsp[4] <= r_chan;
                        end
                        8'h10:                                  // GetlocL
                            if (!r_hdr_v || (r_drv == D_SEEK) || (r_drv == D_PLAY)) refuse(8'h80);
                            else begin
                                answer(3'd3, 5'd8, r_hdr[7:0], r_hdr[15:8]);
                                for (int i = 2; i < 8; i++) r_rsp[i] <= r_hdr[8 * i +: 8];
                            end
                        8'h11: begin                            // GetlocP: in the track first
                            r_cv_f   <= (r_cur >= r_trk_start) ? r_cur - r_trk_start
                                                               : r_trk_start - r_cur;
                            r_cv_ret <= X_LP;
                            r_ex     <= X_CV;
                        end
                        8'h12:                                  // SetSession
                            if (r_par[0] == 8'h00) refuse(8'h10);
                            else if ((r_drv == D_READ) || (r_drv == D_PLAY)) refuse(8'h80);
                            else begin
                                ok();
                                drop_stream();
                                r_drv <= D_IDLE;
                                second((r_par[0] == 8'h01) ? S_MOTOR : S_SESS, 32'(SEEK_CLKS));
                            end
                        8'h13: begin                            // GetTN
                            answer(3'd3, 5'd3, w_stat, 8'h01);
                            r_rsp[2] <= bcd({1'b0, r_last});
                        end
                        8'h14:                                  // GetTD
                            if (!is_bcd(r_par[0]) || (unbcd(r_par[0]) > {1'b0, r_last})) refuse(8'h10);
                            else r_ex <= X_TD;
                        8'h15: begin ok(); seek(w_target, A_SEEKL, 1'b0); end
                        8'h16: begin ok(); seek(w_target, A_SEEKP, 1'b0); end
                        8'h19: case (r_par[0])                  // Test
                            8'h04: ok();
                            8'h05: answer(3'd3, 5'd2, 8'h01, {7'd0, r_region != 32'd0});
                            8'h20: begin                        // BIOS date and version: vC1 (a)
                                answer(3'd3, 5'd4, 8'h95, 8'h05);
                                r_rsp[2] <= 8'h16; r_rsp[3] <= 8'hC1;
                            end
                            8'h21: answer(3'd3, 5'd1, {6'd0, r_shell, r_cur == 19'd0}, 8'h00);
                            8'h22: begin                        // "for U/C"
                                answer(3'd3, 5'd7, "f", "o");
                                r_rsp[2] <= "r"; r_rsp[3] <= " "; r_rsp[4] <= "U";
                                r_rsp[5] <= "/"; r_rsp[6] <= "C";
                            end
                            8'h23:   name9("CXD1782BR");
                            8'h24:   name9("CXD2510Q ");
                            8'h25:   name9("CXD1199BQ");
                            default: refuse(8'h10);
                        endcase
                        8'h1D:                                  // GetQ
                            if (!r_motor) refuse(8'h80);        // the disc is spun down
                            else begin
                                ok();
                                drop_stream();
                                r_drv    <= D_IDLE;
                                r_gq_tmr <= 32'(SEEK_CLKS) + {6'd0, r_cur + 19'd150, 6'd0};
                                r_gq_pt  <= r_par[1];
                                if (r_par[0] != 8'h01 || !w_gq_point)
                                    second(S_ERR, 32'(GETQ_TIMEOUT_CLKS));
                                else if (r_par[1] == 8'hA0 || r_par[1] == 8'hA1) begin
                                    r_gq_ctl <= {1'b0, (r_par[1] == 8'hA0) ? r_data1 : w_toc_last[31],
                                                 6'h01};
                                    r_gq_m   <= (r_par[1] == 8'hA0) ? 8'h01 : bcd({1'b0, r_last});
                                    r_gq_s   <= (r_par[1] == 8'hA0 && r_data1) ? 8'h20 : 8'h00;
                                    r_gq_f   <= 8'h00;
                                    second(S_GETQ, 32'(SEEK_CLKS) + {6'd0, r_cur + 19'd150, 6'd0});
                                end else begin                  // a track's start, or the lead-out
                                    r_gq_ctl <= {1'b0, (r_par[1] == 8'hA2) ? w_toc_last[31]
                                                                            : w_toc_q[31], 6'h01};
                                    r_cv_f   <= ((r_par[1] == 8'hA2) ? r_leadout : w_toc_q[18:0]) + 19'd150;
                                    r_cv_ret <= X_GQ;
                                    r_ex     <= X_CV;
                                end
                            end
                        8'h1A:                                  // GetID
                            if (r_rx_hdr && r_rx) refuse(8'h80);
                            else begin ok(); second(S_ID, 32'(GETID_CLKS)); end
                        8'h1C: begin                            // Reset
                            ok();
                            drop_stream();
                            r_drv <= D_IDLE; r_mode <= 8'h20; r_full <= 1'b1; r_mute <= 1'b0;
                            r_loc_pend <= 1'b0; r_sec_pend <= 1'b0; r_init_busy <= 1'b0;
                            r_xrst <= 1'b1;
                        end
                        default: begin                          // ReadTOC
                            ok();
                            drop_stream();
                            r_drv <= D_IDLE;
                            second(S_MOTOR, 32'(SPIN_CLKS));
                        end
                    endcase
                end

                //-----------------------------------------------------------------------
                X_READ:                                         // the target's track is known
                    if (!r_lk_data && !r_mode[0]) refuse(8'h40);
                    else begin
                        ok();
                        if (!((r_drv == D_READ) && !r_loc_pend))
                            seek(w_target, A_READ, !r_loc_pend && (r_drv == D_IDLE) && r_motor);
                    end
                X_PLAYT: begin                                  // Play with a track
                    r_loc      <= (is_bcd(r_par[0]) && (unbcd(r_par[0]) <= {1'b0, r_last}))
                                  ? w_toc_par[18:0] : r_trk_start;
                    r_loc_pend <= 1'b1;
                    r_ex       <= X_GOPLAY;
                end
                X_GOPLAY: begin
                    ok();
                    seek(w_target, A_PLAY, !r_loc_pend && (r_drv == D_IDLE) && r_motor);
                end

                //-----------------------------------------------------------------------
                X_TD: begin                                     // GetTD: the track's start
                    r_cv_f   <= ((r_par[0] == 8'h00) ? r_leadout : w_toc_par[18:0]) + 19'd150;
                    r_cv_ret <= X_TD2;
                    r_ex     <= X_CV;
                end
                X_TD2: begin
                    answer(3'd3, 5'd3, w_stat, r_cv_mm);
                    r_rsp[2] <= r_cv_ss;
                end
                X_GQ: begin                                     // GetQ: the track's start
                    r_gq_m <= r_cv_mm; r_gq_s <= r_cv_ss; r_gq_f <= r_cv_ff;
                    second(S_GETQ, r_gq_tmr);
                    r_ex   <= X_IDLE;
                end
                X_LP: begin                                     // GetlocP: then on the disc
                    r_rel_m <= r_cv_mm; r_rel_s <= r_cv_ss; r_rel_f <= r_cv_ff;
                    r_cv_f   <= r_cur + 19'd150;
                    r_cv_ret <= X_LP2;
                    r_ex     <= X_CV;
                end
                X_LP2: begin
                    answer(3'd3, 5'd8, (r_cur >= r_leadout) ? 8'hAA : bcd({1'b0, r_trk}),
                           {7'd0, r_cur >= r_trk_start});
                    r_rsp[2] <= r_rel_m; r_rsp[3] <= r_rel_s; r_rsp[4] <= r_rel_f;
                    r_rsp[5] <= r_cv_mm; r_rsp[6] <= r_cv_ss; r_rsp[7] <= r_cv_ff;
                end

                //-----------------------------------------------------------------------
                X_POS: begin                                    // where r_cur is
                    r_trk       <= r_lk_trk;
                    r_trk_start <= r_lk_start;
                    r_trk_next  <= r_lk_next;
                    r_trk_data  <= r_lk_data;
                    if ((r_drv == D_PLAY) && r_aval && r_mode[2]) begin
                        r_cv_f   <= r_lk_lba + 19'd150;
                        r_cv_ret <= X_REP;
                        r_ex     <= X_CV;
                    end else r_ex <= X_IDLE;
                end
                X_REP: begin                                    // a report every 10 sectors
                    r_rep[1] <= bcd({1'b0, r_trk});
                    r_rep[2] <= {7'd0, r_lk_lba >= r_trk_start};
                    r_rep[3] <= r_cv_mm; r_rep[4] <= r_cv_ss; r_rep[5] <= r_cv_ff;
                    r_rep[6] <= r_peak[7:0]; r_rep[7] <= r_peak[15:8];
                    if (r_cv_ff[3:0] != 4'd0)      r_ex <= X_IDLE;
                    else if (!r_cv_ff[4])          r_ex <= X_REP3;
                    else begin                                  // odd tens: time in the track
                        r_cv_f   <= (r_lk_lba >= r_trk_start) ? r_lk_lba - r_trk_start
                                                              : r_trk_start - r_lk_lba;
                        r_cv_ret <= X_REP2;
                        r_ex     <= X_CV;
                    end
                end
                X_REP2: begin
                    r_rep[3] <= r_cv_mm; r_rep[4] <= r_cv_ss | 8'h80; r_rep[5] <= r_cv_ff;
                    r_ex     <= X_REP3;
                end
                X_REP3: begin
                    r_rep_pend <= (r_drv == D_PLAY);
                    r_ex       <= X_IDLE;
                end

                //-----------------------------------------------------------------------
                // The track holding r_lk_lba: the last one whose first frame is not after it
                X_LK: begin
                    r_lk_i    <= 7'd1;
                    r_lk_trk  <= 7'd1;
                    r_lk_next <= r_leadout;
                    r_ex      <= X_LK2;
                end
                X_LK2:
                    if ((r_lk_i > r_last) || ((r_lk_i != 7'd1) && (w_lk_from > r_lk_lba))) begin
                        if (r_lk_i <= r_last) r_lk_next <= w_lk_from;
                        r_ex <= r_lk_ret;
                    end else begin
                        r_lk_trk   <= r_lk_i;
                        r_lk_start <= w_toc_lk[18:0];
                        r_lk_data  <= w_toc_lk[31];
                        r_lk_i     <= r_lk_i + 7'd1;
                    end

                // r_cv_f frames as BCD minutes, seconds, frames
                X_CV: begin r_cv_m <= 8'd0; r_cv_s <= 8'd0; r_ex <= X_CV2; end
                X_CV2:
                    if (r_cv_f >= 19'd4500) begin
                        r_cv_f <= r_cv_f - 19'd4500; r_cv_m <= r_cv_m + 8'd1;
                    end else if (r_cv_f >= 19'd75) begin
                        r_cv_f <= r_cv_f - 19'd75;   r_cv_s <= r_cv_s + 8'd1;
                    end else r_ex <= X_CV3;
                X_CV3: begin
                    r_cv_mm <= bcd(r_cv_m); r_cv_ss <= bcd(r_cv_s); r_cv_ff <= bcd(r_cv_f[7:0]);
                    r_ex    <= r_cv_ret;
                end
                default: r_ex <= X_IDLE;
            endcase

            // The door (after the executor: it wins over a command of the same clock)
            if (r_present_q && !i_img_present && r_toc_ok) begin
                drop_stream();
                r_drv <= D_IDLE; r_motor <= 1'b0; r_shell <= 1'b1; r_door_pend <= 1'b1;
                r_loc_pend <= 1'b0; r_sec_pend <= 1'b0; r_hdr_v <= 1'b0; r_init_busy <= 1'b0;
            end

            //---------------------------------------------------------------------------
            // Host writes (after the executor: a command written now is the next one)
            //---------------------------------------------------------------------------
            if (w_write) begin
                if (i_byte_en[0]) r_index <= i_wdat[1:0];
                if (i_byte_en[1]) case (r_index)
                    2'd0: begin
                        r_cmd      <= i_wdat[15:8];
                        r_cmd_pend <= 1'b1;
                        r_cmd_tmr  <= ((i_wdat[15:8] == 8'h0A) || (i_wdat[15:8] == 8'h1E))
                                      ? 32'(INIT_ACK_CLKS) : 32'(ACK_CLKS);
                    end
                    2'd3:    r_atv_w[2] <= i_wdat[15:8];
                    default: ;                                  // sound map
                endcase
                if (i_byte_en[2]) case (r_index)
                    2'd0: if (r_par_n != 5'd16) begin
                        r_par[r_par_n[3:0]] <= i_wdat[23:16];
                        r_par_n             <= r_par_n + 5'd1;
                    end
                    2'd1:    r_ie       <= i_wdat[20:16];
                    2'd2:    r_atv_w[0] <= i_wdat[23:16];
                    default: r_atv_w[3] <= i_wdat[23:16];
                endcase
                if (i_byte_en[3]) case (r_index)
                    2'd1:    if (i_wdat[30]) r_par_n <= 5'd0;
                    2'd2:    r_atv_w[1] <= i_wdat[31:24];
                    2'd3: begin                         // ADPCTL: XA mute; apply
                        r_adpmute <= i_wdat[24];
                        if (i_wdat[29]) for (int i = 0; i < 4; i++) r_atv[i] <= r_atv_w[i];
                    end
                    default: ;                                  // the request, above
                endcase
            end
        end
    end : MAIN

    wire w_unused = &{1'b0, i_wdat[7:2], i_wdat[28:27], w_xage[6:5], r_xci[7:5], r_xci[3:1], w_par_lba[19], w_toc_par[31:19]};

endmodule : ps1_cdrom
`default_nettype wire
