// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng, Gate 7: the open BIOS boots a real cartridge and the cartridge
//  displays. Every ROM is an outside image (make cart_check gives them: ngdevkit's
//  nullbios and an ngdevkit example, built outside this repository), as $readmemh
//  files:
//    +SROM=<hex>  system ROM, 16-bit words     +PROM=<hex>  P1 ROM, 16-bit words (1 MiB)
//    +PROM2=<hex> P2 ROM, 16-bit words, P ROM MiB 1-8 (the $200000 window's banks)
//    +FIX=<hex>   S ROM bytes (128 KiB)        +MROM=<hex>  M ROM bytes
//    +C1=<hex>, +C2=<hex>  C ROM bytes (2 MiB each)   +VROM=<hex>  V ROM bytes
//  Each port answers after a random latency within its budget (P ROM 1-4 clocks, M ROM
//  1-4, S ROM 1-29, C ROM 1-12, V ROMs 1-8), junk on the buses otherwise; ROMWAIT and
//  PWAIT are 1 (+ROMWAIT=<n>, +PWAIT=<n>; +PROM_LAT=<n> and +MROM_LAT=<n> set the P and
//  M ROMs' longest latencies). Frames are counted from reset, ending at line $1F0, as
//  MAME counts them; the bench runs +FRAMES=<n> (default 8). +JOY=<hex> holds P1's
//  buttons (D, C, B, A, right, left, down, up; 1 = pressed) from the end of frame
//  +JOY_FRAME=<n> (default 2). +STATUS_A=<hex> is REG_STATUS_A (default $FF).
//  +WATCH=<hex> prints the frame, line, clock and data of each 68000 write to that word
//  during frame +WATCH_FRAME=<n> (default 4), to compare a program's timing with MAME's.
//  +PPM=<prefix> writes each frame from the video outputs as <prefix>_<n>.ppm, each
//  frame's count of VRAM writes during lines $10E-$1EF to <prefix>_writes.txt, the
//  sound from reset, o_snd_l and o_snd_r in decimal at each o_snd_tick, to
//  <prefix>_snd.txt, and the Z80's writes to the YM2610 (clock, port 0-3, data) to
//  <prefix>_ym.txt. Beside each frame, <prefix>_mame_<n>.ppm is the frame as MAME 0.242
//  would draw it from ng's VRAM and palette: each line whole at its end, from what is in
//  VRAM then, with its sprite list taken at its start. The hardware, and so ng, reads a
//  line's sprites up to 2 lines before showing them, so a program that writes VRAM while
//  the picture is drawn looks different in the two (sw/ng_mame_cmp.py uses both).
//  Named checks:
//    cart_boot    REG_SWPROM written between the BIOS's two USER calls; the second
//                 (the hand-off) reached
//    cart_pixels  every pixel of every active line after the hand-off, drawn from the
//                 VRAM read out of ng_lspc and the cartridge's S and C ROMs (the fix
//                 layer as in ng_gate6_tb, the sprites with ng_spr_ref.svh), equals
//                 the palette index ng_vout picks: the fix pixel if opaque, else the
//                 sprite pixel, else the backdrop ($FFF). A line is skipped if the
//                 68000 wrote VRAM from 3 lines before it to its end, since the LSPC
//                 reads a line's sprites up to 2 lines ahead and the fix map during the
//                 line, which the reference does not model. At least +MIN_FIX=<n> fix
//                 and +MIN_SPR=<n> sprite pixels (defaults 1 and 0), and at least
//                 +MIN_LINES=<n> lines checked (default 224)
//    cart_ports   one request outstanding on each port; no sprite line or fix row late
//    cart_run     no watchdog reset, no halt, all the frames run, the hand-off first
//    cart_input   with +EXPECT_DX=<n>: from 3 frames after the buttons are pressed,
//                 sprite 0's X (SCB4) moves by n every frame
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_cart_tb;

    `include "ng_map_ref.svh"

    localparam int USER_PC      = 'h000122;
    localparam int SWPROM       = 'h3A0013;
    localparam int FRAME_CLOCKS = 405504;           // 264 lines of 1,536 clocks
    localparam int P2_WORDS     = 8 << 19;          // P2: eight MiB at most
    localparam int MROM_MAX_LAT = 4;
    localparam int CROM_MAX_LAT = 12;
    localparam int FIX_MAX_LAT  = 29;
    localparam int VROM_MAX_LAT = 8;
    localparam int CROM_BYTES   = 1 << 21;          // Each of C1 and C2
    localparam int FIX_BYTES    = 1 << 17;
    localparam int VROM_BYTES   = 1 << 19;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic [ 7:0] status_a = 8'hFF;
    logic        snd_tick;
    logic signed [15:0] snd_l, snd_r;
    logic [15:0] zadr;
    logic [ 7:0] zwdat;
    logic        ziorq_n, zwr_n;
    logic        rst_n = 1'b0;
    logic        srom_rd, mrom_req, mrom_ack = 1'b0;
    logic [23:1] prom_adr;
    logic [16:1] srom_adr;
    logic [18:0] mrom_adr;
    logic [15:0] prom_dat = '0, srom_dat;
    logic [ 7:0] mrom_dat_rom, mrom_dat = '0;
    logic [16:0] fix_adr;
    logic        fix_req, fix_ack = 1'b0;
    logic [31:0] fix_dat = '0;
    logic        fix_late, spr_late;
    logic        crom_req, crom_ack = 1'b0;
    logic [23:0] crom_adr;
    logic [63:0] crom_dat = '0;
    logic        vrom_req, vrom_ack = 1'b0, vromb_req, vromb_ack = 1'b0;
    logic [23:0] vrom_adr, vromb_adr;
    logic [ 7:0] vrom_dat = '0, vromb_dat = '0;
    logic [21:1] dev_adr;
    logic        as_n, rd_wr_n, uds_n, lds_n, halted, ce_pix, wdog_fired;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic [ 8:0] line, hcnt;
    logic [ 2:0] auto_anim;
    logic        vid_ce, vid_de, vid_vs;
    logic [ 7:0] vid_r, vid_g, vid_b;
    logic [ 7:0] joy_n = 8'hFF;
    logic        prom_req, prom_ack = 1'b0;
    logic        romwait = 1'b1;
    logic [ 1:0] pwait = 2'd1;
    int          prom_max_lat = 4, mrom_max_lat = MROM_MAX_LAT;

    always #20.69 clk = ~clk;

    ng dut (
        .i_clk         ( clk      ), .i_rst_n       ( rst_n    ),
        .o_ce_ym       (          ), .o_ce_pix      ( ce_pix   ), .o_ce_z80 (        ),
        .i_romwait     ( romwait  ), .i_pwait       ( pwait    ),
        .o_prom_rd     (          ), .o_prom_adr    ( prom_adr ), .i_prom_dat ( prom_dat ),
        .o_prom_req    ( prom_req ), .i_prom_ack    ( prom_ack ),
        .o_pbank_wr    (          ),
        .i_cart_type   ( 3'd0 ), .i_fix_banked ( 1'b0 ),
        .o_srom_rd     ( srom_rd  ), .o_srom_adr    ( srom_adr ), .i_srom_dat ( srom_dat ),
        .o_dev_sel     (          ), .o_dev_rd      (          ), .o_dev_wr   (          ),
        .o_dev_adr     ( dev_adr  ), .o_dev_be      (          ), .o_dev_dat  (          ),
        .i_mcard_dat   ( stub_dat(R_MCARD, dev_adr) ),
        .i_p1_n        ( joy_n    ), .i_p2_n        ( 8'hFF    ),
        .i_start_n     ( 2'b11    ), .i_select_n    ( 2'b11    ), .i_status_a ( status_a ),
        .o_p1_out      (          ), .o_p2_out      (          ), .o_crdbank  (          ),
        .o_sys_latch   (          ),
        .o_mrom_req    ( mrom_req ), .o_mrom_adr    ( mrom_adr ), .i_mrom_ack ( mrom_ack ),
        .i_mrom_dat    ( mrom_dat ),
        .i_pal         ( 1'b0     ), .o_fixrom_req ( fix_req ), .o_fixrom_adr  ( fix_adr  ),
        .i_fixrom_ack  ( fix_ack  ), .i_fixrom_dat ( fix_dat ),
        .o_crom_req    ( crom_req ), .o_crom_adr ( crom_adr ), .i_crom_ack ( crom_ack ),
        .i_crom_dat    ( crom_dat ),
        .o_vid_ce      ( vid_ce   ), .o_vid_de      ( vid_de   ), .o_vid_hs   (          ),
        .o_vid_vs      ( vid_vs   ), .o_vid_r       ( vid_r    ), .o_vid_g    ( vid_g    ),
        .o_vid_b       ( vid_b    ),
        .o_snd_ssg_tick (         ), .o_snd_ssg   (            ),
        .o_snd_adpcma_tick ( ), .o_snd_adpcma_l ( ), .o_snd_adpcma_r ( ),
        .o_vrom_req ( vrom_req ), .o_vrom_adr ( vrom_adr ), .i_vrom_ack ( vrom_ack ), .i_vrom_dat ( vrom_dat ),
        .o_snd_adpcmb_tick ( ), .o_snd_adpcmb_l ( ), .o_snd_adpcmb_r ( ),
        .o_snd_fm_tick ( ), .o_snd_fm_l ( ), .o_snd_fm_r ( ),
        .o_snd_tick ( snd_tick ), .o_snd_l ( snd_l ), .o_snd_r ( snd_r ),
        .o_vromb_req ( vromb_req ), .o_vromb_adr ( vromb_adr ), .i_vromb_ack ( vromb_ack ),
        .i_vromb_dat ( vromb_dat ),
        .i_irq_vblank  ( 1'b0     ), .i_irq_timer   ( 1'b0     ),
        .o_mon_as_n    ( as_n     ), .o_mon_rd_wr_n ( rd_wr_n  ),
        .o_mon_uds_n   ( uds_n    ), .o_mon_lds_n   ( lds_n    ),
        .o_mon_adr     ( adr      ), .o_mon_fc      ( fc       ), .o_mon_dat ( dat ),
        .o_mon_dtack_n (          ), .o_mon_region  (          ),
        .o_mon_pbank   (          ), .o_mon_fix_late ( fix_late ), .o_mon_spr_late ( spr_late ),
        .o_mon_vrom_late ( ),
        .o_mon_bios_vec(          ), .o_mon_ipl_n   (          ), .o_mon_irq_pend (      ),
        .o_mon_rst_n   (          ), .o_mon_wdog_fired ( wdog_fired ),
        .o_mon_line    ( line     ), .o_mon_hcnt    ( hcnt     ), .o_mon_frame_start (  ),
        .o_mon_lspc_vblank (      ), .o_mon_lspc_timer (       ), .o_mon_auto_anim ( auto_anim ),
        .o_mon_snd_cmd_wr (       ), .o_mon_snd_cmd (          ),
        .o_zmon_adr    ( zadr     ), .o_zmon_rdat   (          ), .o_zmon_wdat ( zwdat   ),
        .o_zmon_m1_n   (          ), .o_zmon_mreq_n (          ), .o_zmon_iorq_n ( ziorq_n ),
        .o_zmon_rd_n   (          ), .o_zmon_wr_n   ( zwr_n    ), .o_zmon_nmi_n (        ),
        .o_zmon_int_n  (          ), .o_zmon_halt_n (          ),
        .o_zmon_wait_n (          ), .o_zmon_reply (        ),
        .o_zmon_banks  (          ), .o_zmon_ym_flags (        ), .o_zmon_ym_tick (      ),
        .o_halted      ( halted   )
    );

    ng_rom_model #(.AW(16), .PLUSARG("SROM")) u_srom (
        .i_clk ( clk ), .i_adr ( srom_adr ), .o_dat ( srom_dat ));
    ng_rom_model #(.AW(19), .DW(8), .PLUSARG("MROM")) u_mrom (
        .i_clk ( clk ), .i_adr ( mrom_adr ), .o_dat ( mrom_dat_rom ));

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int          failures = 0;
    longint      clk_n = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_cart_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom; a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    function automatic int lat(input int max);
        return (urand() % 3 == 0) ? 1 : int'(urand() % max) + 1;
    endfunction

    //-----------------------------------------------------------------------------------
    // Images
    //-----------------------------------------------------------------------------------
    logic [15:0] r_prom [0:(1<<19)-1];
    logic [15:0] r_prom2 [0:P2_WORDS-1];
    logic [ 7:0] r_fix  [0:FIX_BYTES-1];
    logic [ 7:0] r_c1   [0:CROM_BYTES-1];
    logic [ 7:0] r_c2   [0:CROM_BYTES-1];
    logic [ 7:0] r_vrom [0:VROM_BYTES-1];

    task automatic load(input string arg, input bit need);
        string f;
        if (!$value$plusargs({arg, "=%s"}, f)) begin
            if (need) $fatal(1, "[ng_cart_tb] FAIL: no +%s=<hex> image", arg);
            return;
        end
        case (arg)
            "PROM": $readmemh(f, r_prom);
            "PROM2": $readmemh(f, r_prom2);
            "FIX":  $readmemh(f, r_fix);
            "C1":   $readmemh(f, r_c1);
            "C2":   $readmemh(f, r_c2);
            "VROM": $readmemh(f, r_vrom);
            default: ;
        endcase
    endtask

    initial begin : LOAD
        for (int i = 0; i < (1 << 19); i++) r_prom[i] = 16'hFFFF;
        for (int i = 0; i < P2_WORDS; i++) r_prom2[i] = 16'hFFFF;
        for (int i = 0; i < FIX_BYTES; i++) r_fix[i] = 8'h00;
        for (int i = 0; i < CROM_BYTES; i++) begin r_c1[i] = 8'h00; r_c2[i] = 8'h00; end
        for (int i = 0; i < VROM_BYTES; i++) r_vrom[i] = 8'h00;
        load("PROM", 1); load("PROM2", 0); load("FIX", 1); load("C1", 1); load("C2", 1); load("VROM", 0);
    end : LOAD

    function automatic logic [15:0] promw(input logic [22:0] i);
        if (i[22:19] == 4'd0) return r_prom[i[18:0]];
        if (int'(i) < (1 << 19) + P2_WORDS) return r_prom2[int'(i) - (1 << 19)];
        return 16'hFFFF;
    endfunction

    // C ROM byte b of the interleaved image (C1 even, C2 odd), for ng_spr_ref.svh.
    function automatic logic [7:0] crom_img(input logic [31:0] b);
        return b[0] ? r_c2[b[21:1]] : r_c1[b[21:1]];
    endfunction

    //-----------------------------------------------------------------------------------
    // Sprite reference, reading ng_lspc's VRAM and the cartridge's C ROM
    //-----------------------------------------------------------------------------------
    `define NG_SPR_SLOW(a) dut.u_ng_lspc.u_slow_vram.mem[a]
    `define NG_SPR_FAST(a) dut.u_ng_lspc.u_fast_vram.mem[a]
    `define NG_SPR_AA      auto_anim
    `define NG_SPR_AA_OFF  dut.w_auto_anim_off
    `define NG_SPR_CROM(b) crom_img(b)
    `include "ng_spr_ref.svh"

    function automatic logic [7:0] srom_byte(input logic [16:0] b);
        return r_fix[b];
    endfunction

    // The fix row ng_fix takes: tile bytes $10, $18, $00 and $08 plus the row.
    function automatic logic [31:0] fix_row(input logic [14:0] a);
        logic [16:0] b;
        b = {a[14:3], 5'd0} + 17'(a[2:0]);
        return {srom_byte(b + 17'h08), srom_byte(b + 17'h00), srom_byte(b + 17'h18), srom_byte(b + 17'h10)};
    endfunction

    //-----------------------------------------------------------------------------------
    // ROM ports: random latencies, junk on the buses except at the acknowledge
    //-----------------------------------------------------------------------------------
    int          prom_left = 0, mrom_left = 0, crom_left = 0, fix_left = 0, va_left = 0, vb_left = 0;
    int          n_prom = 0, n_mrom = 0, n_crom = 0, n_fix = 0, n_vrom = 0, n_spr_late = 0, n_fix_late = 0;
    logic [15:0] prom_q;
    logic [63:0] crom_q;
    logic [31:0] fix_q;

    always @(posedge clk) begin : ROM_PORTS
        bit          p_ack, m_ack, c_ack, f_ack, a_ack, b_ack;
        logic [15:0] p_dat;
        logic [ 7:0] m_dat, a_dat, b_dat;
        logic [63:0] c_dat;
        logic [31:0] f_dat;
        {p_ack, m_ack, c_ack, f_ack, a_ack, b_ack} = '0;
        p_dat = 16'(urand()); m_dat = 8'(urand()); a_dat = 8'(urand()); b_dat = 8'(urand());
        c_dat = {urand(), urand()};
        f_dat = urand();
        if (rst_n) begin
            if (prom_req) begin
                check(prom_left == 0, "cart_ports", "a P ROM request before the last one's acknowledge");
                prom_left = $urandom_range(1, prom_max_lat);
                prom_q = promw(prom_adr[23:1]);
                n_prom++;
            end
            if (prom_left != 0 && --prom_left == 0) begin p_ack = 1'b1; p_dat = prom_q; end
            if (mrom_req) begin
                check(mrom_left == 0, "cart_ports", "an M ROM request before the last one's acknowledge");
                mrom_left = $urandom_range(1, mrom_max_lat);
                n_mrom++;
            end
            if (mrom_left != 0 && --mrom_left == 0) begin m_ack = 1'b1; m_dat = mrom_dat_rom; end
            if (crom_req) begin
                check(crom_left == 0, "cart_ports", "a C ROM request before the last one's acknowledge");
                crom_left = lat(CROM_MAX_LAT);
                crom_q = crom_row(crom_adr);
                n_crom++;
            end
            if (crom_left != 0 && --crom_left == 0) begin c_ack = 1'b1; c_dat = crom_q; end
            if (fix_req) begin
                check(fix_left == 0, "cart_ports", "an S ROM request before the last one's acknowledge");
                fix_left = lat(FIX_MAX_LAT);
                fix_q = fix_row(fix_adr[14:0]);
                n_fix++;
            end
            if (fix_left != 0 && --fix_left == 0) begin f_ack = 1'b1; f_dat = fix_q; end
            if (vrom_req) begin
                check(va_left == 0, "cart_ports", "a V ROM request before the last one's acknowledge");
                va_left = lat(VROM_MAX_LAT);
                n_vrom++;
            end
            if (va_left != 0 && --va_left == 0) begin a_ack = 1'b1; a_dat = r_vrom[vrom_adr[18:0]]; end
            if (vromb_req) begin
                check(vb_left == 0, "cart_ports", "an ADPCM-B ROM request before the last one's acknowledge");
                vb_left = lat(VROM_MAX_LAT);
                n_vrom++;
            end
            if (vb_left != 0 && --vb_left == 0) begin b_ack = 1'b1; b_dat = r_vrom[vromb_adr[18:0]]; end
            if (spr_late) begin n_spr_late++; check(0, "cart_ports", "a sprite line late"); end
            if (fix_late) begin n_fix_late++; check(0, "cart_ports", "a fix row late"); end
        end
        prom_ack <= p_ack; prom_dat <= p_dat;
        mrom_ack <= m_ack; mrom_dat <= m_dat;
        crom_ack <= c_ack; crom_dat <= c_dat;
        fix_ack  <= f_ack; fix_dat  <= f_dat;
        vrom_ack <= a_ack; vrom_dat <= a_dat;
        vromb_ack <= b_ack; vromb_dat <= b_dat;
    end : ROM_PORTS

    //-----------------------------------------------------------------------------------
    // 68000 monitor: USER calls, REG_SWPROM, VRAM writes
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          a68;
    bit          rd68;
    logic [ 1:0] be68;
    logic [ 2:0] fc68;
    logic [15:0] d68;
    int          watch = -1, watch_frame = 4;
    int          fcount = 0;                    // Frames ended since reset
    bit          swprom_seen = 0, handoff = 0;
    int          n_user = 0, n_user_before = 0, n_vram_wr = 0, act_wr = 0;
    longint      gline = 0, last_wr_line = -100;

    always @(negedge clk) begin : M68K_MONITOR
        clk_n++;
        if (rst_n && wdog_fired) check(0, "cart_run", "the watchdog fired");
        if (rst_n && !as_n) begin
            if (len == 0) begin a68 = {adr, 1'b0}; rd68 = rd_wr_n; fc68 = fc; be68 = 2'b00; end
            len++;
            be68 |= {!uds_n, !lds_n};
            d68 = dat;
        end else if (len > 0) begin
            len = 0;
            if (!rd68 && fc68 != 3'b111 && watch >= 0 && a68 == (watch & ~1) && fcount + 1 == watch_frame)
                $display("[ng_cart_tb] watch: frame %0d, line %h, clock %0d, $%h written (UDS/LDS %b)",
                         fcount + 1, line, clk_n, d68, be68);
            if (rd68 && fc68 == 3'b110 && a68 == USER_PC) begin
                n_user++;
                if (!swprom_seen) n_user_before++;
                else if (!handoff) begin
                    handoff = 1;
                    $display("[ng_cart_tb] hand-off: USER called after REG_SWPROM at clock %0d", clk_n);
                end
            end
            if (!rd68 && fc68 != 3'b111 && a68 == (SWPROM & ~1) && be68[0]) swprom_seen = 1;
            // REG_VRAMRW: $3C0002 and its mirrors in $3C0000-$3DFFFF
            if (!rd68 && fc68 != 3'b111 && a68[23:17] == 7'b0011_110 && a68[3:1] == 3'd1) begin
                n_vram_wr++;
                if (n_vram_wr == 1)
                    $display("[ng_cart_tb] first VRAM write in frame %0d, line %h, clock %0d", fcount + 1, line, clk_n);
                last_wr_line = gline;
                if (line >= 9'h10E && line <= 9'h1EF) act_wr++;
            end
        end
    end : M68K_MONITOR

    //-----------------------------------------------------------------------------------
    // Pixel check, a line at a time
    //-----------------------------------------------------------------------------------
    int          frames_want = 8, joy_frame = 2, expect_dx = 0;
    string       ppm = "";
    logic [23:0] vbuf [320*224];                // The frame from the video outputs
    int          vcount = 0, n_ppm = 0;
    int          min_fix = 1, min_spr = 0, min_lines = 224;
    logic [7:0]  joy_mask = 8'h00;
    bit          line_on = 0;
    longint      line_g;
    int          l_pix, l_fix, l_spr, l_bad, l_x;
    logic [11:0] l_got, l_want;
    logic [8:0]  l_line;
    int          n_pix = 0, n_spr = 0, n_fixp = 0, bad = 0, lines_checked = 0, lines_skipped = 0;
    logic [8:0]  q_line, q_hcnt;
    bit          q_v = 0;
    logic [11:0] fix_buf [320];
    // MAME's way of drawing (see the header)
    logic [23:0] mbuf [320*224];
    int          m_list [96];
    int          m_cnt = 0;
    bit          m_on = 0;                      // m_list is the last line's
    int          spr_x_prev = -1, dx_frames = 0, dx_bad = 0;

    task automatic fix_line(input int s);
        logic [15:0] ent;
        logic [16:0] b;
        logic [7:0]  byt;
        logic [3:0]  nib;
        int          pair_off [4] = '{'h10, 'h18, 'h00, 'h08};
        for (int x = 0; x < 320; x++) begin
            ent = `NG_SPR_SLOW(15'h7000 + 32 * (x / 8) + s / 8);
            b   = {ent[11:0], 5'd0} + 17'(pair_off[(x % 8) / 2]) + 17'(s % 8);
            byt = srom_byte(b);
            nib = (x % 2) ? byt[7:4] : byt[3:0];
            fix_buf[x] = (nib == 4'd0) ? 12'd0 : {4'd0, ent[15:12], nib};
        end
    endtask

    function automatic logic [7:0] chan(input logic [3:0] hi, input logic lo, input logic dark);
        logic [7:0] c = {hi, lo, !dark, hi[3:2]};
        return dut.w_sys_latch[0] ? {1'b0, c[7:1]} : c;
    endfunction

    // At the start of a line: draw the line before (s - 1), then take this line's list
    task automatic mame_line(input int s);
        logic [11:0] idx;
        logic [15:0] c;
        if (m_on) begin
            ref_list = m_list;
            ref_cnt  = m_cnt;
            ref_draw(s - 1);
            fix_line(s - 1);
            for (int x = 0; x < 320; x++) begin
                idx = (fix_buf[x] != 12'd0) ? fix_buf[x] : (ref_buf[x] != 12'd0) ? ref_buf[x] : 12'hFFF;
                c   = dut.u_ng_palette.u_pal_ram.mem[{!dut.w_sys_latch[7], idx}];
                mbuf[(s - 17) * 320 + x] = {chan(c[11:8], c[14], c[15]), chan(c[7:4], c[13], c[15]),
                                            chan(c[3:0], c[12], c[15])};
            end
        end
        m_on = (s >= 16) && (s <= 239);
        if (m_on) begin
            ref_parse(s);
            m_list = ref_list;
            m_cnt  = ref_cnt;
        end
    endtask

    task automatic end_line();
        if (!line_on) return;
        line_on = 0;
        if (last_wr_line >= line_g - 3) begin
            lines_skipped++;
            return;
        end
        lines_checked++;
        n_pix += l_pix; n_fixp += l_fix; n_spr += l_spr; bad += l_bad;
        if (l_bad != 0) begin
            if (bad - l_bad < 12)
                check(0, "cart_pixels", $sformatf("line %h: %0d pixels wrong, the first at x %0d: index %h, want %h",
                                                  l_line, l_bad, l_x, l_got, l_want));
            else failures++;
        end
    endtask

    always @(posedge clk) begin : SAMPLE_POS
        q_v    <= rst_n && ce_pix;
        q_line <= line;
        q_hcnt <= hcnt;
    end : SAMPLE_POS

    always @(negedge clk) begin : PIX_CHECK
        logic [11:0] want;
        int x, sx;
        if (q_v) begin
            if (q_hcnt == 9'd0) begin
                end_line();
                gline++;
                if (ppm != "") mame_line(int'(q_line) - 'h100);
                // A frame ends at line $1F0, where MAME's frame-done callback comes (the
                // start of the vertical blank).
                if (q_line == 9'h1F0) begin
                    fcount++;
                    end_frame();
                    if (fcount == joy_frame) joy_n = ~joy_mask;
                    sx = int'(`NG_SPR_FAST(11'h400) >> 7);
                    if (expect_dx != 0 && fcount >= joy_frame + 3 && spr_x_prev >= 0) begin
                        dx_frames++;
                        if (((sx - spr_x_prev) & 9'h1FF) != (expect_dx & 9'h1FF)) begin
                            dx_bad++;
                            check(0, "cart_input", $sformatf("frame %0d: sprite 0 at X %0d, %0d before", fcount,
                                                             sx, spr_x_prev));
                        end
                    end
                    spr_x_prev = sx;
                end
                if (q_line >= 9'h110 && q_line <= 9'h1EF && handoff) begin
                    ref_line(int'(q_line) - 'h100);
                    fix_line(int'(q_line) - 'h100);
                    line_on = 1;
                    line_g  = gline;
                    l_line  = q_line;
                    l_pix = 0; l_fix = 0; l_spr = 0; l_bad = 0;
                end
            end
            if (line_on && q_hcnt >= 9'd30 && q_hcnt <= 9'd349) begin
                x = int'(q_hcnt) - 30;
                want = (fix_buf[x] != 12'd0) ? fix_buf[x] : (ref_buf[x] != 12'd0) ? ref_buf[x] : 12'hFFF;
                l_pix++;
                if (fix_buf[x] != 12'd0) l_fix++;
                else if (ref_buf[x] != 12'd0) l_spr++;
                if (dut.u_ng_vout.o_pal_idx !== want) begin
                    if (l_bad == 0) begin l_x = x; l_got = dut.u_ng_vout.o_pal_idx; l_want = want; end
                    l_bad++;
                end
            end
        end
    end : PIX_CHECK

    //-----------------------------------------------------------------------------------
    // Frames from the video outputs
    //-----------------------------------------------------------------------------------

    always @(negedge clk) begin : FRAME_PIXELS
        if (rst_n && vid_ce && vid_de) begin
            if (vcount < 320 * 224) vbuf[vcount] = {vid_r, vid_g, vid_b};
            vcount++;
        end
    end : FRAME_PIXELS

    // The sound from reset (<prefix>_snd.txt), a line per mixed sample.
    int          fd_snd = 0;
    always @(posedge clk) begin : SOUND
        if (rst_n && snd_tick && ppm != "") begin
            if (fd_snd == 0) fd_snd = $fopen({ppm, "_snd.txt"}, "w");
            $fwrite(fd_snd, "%0d %0d\n", snd_l, snd_r);
        end
    end : SOUND

    // The Z80's writes to the YM2610 (ports $04-$07) with their clocks (<prefix>_ym.txt),
    // to line its sound up with MAME's.
    int          fd_ym = 0;
    bit          zwr_q = 1'b0;
    always @(posedge clk) begin : YM_LOG
        bit wr;
        wr = rst_n && !ziorq_n && !zwr_n && zadr[7:2] == 6'b000001;
        if (wr && !zwr_q && ppm != "") begin
            if (fd_ym == 0) fd_ym = $fopen({ppm, "_ym.txt"}, "w");
            $fwrite(fd_ym, "%0d %0d %h\n", clk_n, zadr[1:0], zwdat);
        end
        zwr_q = wr;
    end : YM_LOG

    // At a frame's end: write the frame just drawn (<prefix>_<n>.ppm) and its count of
    // VRAM writes during lines $10E-$1EF (<prefix>_writes.txt), where frame 1 is the first
    // after reset, as MAME numbers them.
    int          fd_wr = 0;
    task automatic end_frame();
        int fd;
        if (ppm != "") begin
            if (vcount == 320 * 224) begin
                fd = $fopen($sformatf("%s_%0d.ppm", ppm, fcount), "w");
                $fwrite(fd, "P3\n320 224\n255\n");
                for (int i = 0; i < 320 * 224; i++)
                    $fwrite(fd, "%0d %0d %0d\n", vbuf[i][23:16], vbuf[i][15:8], vbuf[i][7:0]);
                $fclose(fd);
                fd = $fopen($sformatf("%s_mame_%0d.ppm", ppm, fcount), "w");
                $fwrite(fd, "P3\n320 224\n255\n");
                for (int i = 0; i < 320 * 224; i++)
                    $fwrite(fd, "%0d %0d %0d\n", mbuf[i][23:16], mbuf[i][15:8], mbuf[i][7:0]);
                $fclose(fd);
                n_ppm++;
            end
            if (fd_wr == 0) fd_wr = $fopen({ppm, "_writes.txt"}, "w");
            $fwrite(fd_wr, "%0d %0d\n", fcount, act_wr);
            $fflush(fd_wr);
            if (fd_snd != 0) $fflush(fd_snd);
            if (fd_ym != 0) $fflush(fd_ym);
        end
        act_wr = 0;
        vcount = 0;
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks, tmp, max_clocks;
        void'($value$plusargs("FRAMES=%d", frames_want));
        void'($value$plusargs("JOY=%h", joy_mask));
        void'($value$plusargs("JOY_FRAME=%d", joy_frame));
        void'($value$plusargs("EXPECT_DX=%d", expect_dx));
        void'($value$plusargs("MIN_FIX=%d", min_fix));
        void'($value$plusargs("MIN_SPR=%d", min_spr));
        void'($value$plusargs("MIN_LINES=%d", min_lines));
        void'($value$plusargs("STATUS_A=%h", status_a));
        void'($value$plusargs("WATCH=%h", watch));
        void'($value$plusargs("WATCH_FRAME=%d", watch_frame));
        void'($value$plusargs("PPM=%s", ppm));
        if ($value$plusargs("ROMWAIT=%d", tmp)) romwait = tmp[0];
        if ($value$plusargs("PWAIT=%d", tmp)) pwait = tmp[1:0];
        void'($value$plusargs("PROM_LAT=%d", prom_max_lat));
        void'($value$plusargs("MROM_LAT=%d", mrom_max_lat));
        void'($urandom(32'h4E47_0707));
        build_lo();
        repeat (8) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        max_clocks = (frames_want + 32) * FRAME_CLOCKS;
        while (fcount < frames_want && failures < 40 && !halted && clocks < max_clocks) begin
            @(negedge clk);
            clocks++;
        end
        repeat (40) @(negedge clk);
        check(swprom_seen && n_user_before == 1, "cart_boot", "REG_SWPROM not written after the first USER call");
        check(handoff, "cart_boot", "no hand-off: USER not called again after REG_SWPROM");
        check(!halted, "cart_run", "the 68000 halted");
        check(fcount >= frames_want, "cart_run", $sformatf("%0d of %0d frames in %0d clocks",
                                                            fcount, frames_want, clocks));
        check(n_fixp >= min_fix && n_spr >= min_spr, "cart_pixels",
              $sformatf("%0d fix and %0d sprite pixels, want %0d and %0d", n_fixp, n_spr, min_fix, min_spr));
        check(lines_checked >= min_lines, "cart_pixels", $sformatf("only %0d lines checked", lines_checked));
        if (expect_dx != 0)
            check(dx_frames >= frames_want - joy_frame - 4, "cart_input", $sformatf("only %0d frames measured", dx_frames));
        $display("[ng_cart_tb] check cart_boot: %0d USER calls, %0d before REG_SWPROM", n_user, n_user_before);
        $display("[ng_cart_tb] check cart_pixels: %0d lines (%0d skipped after VRAM writes), %0d pixels (%0d fix, %0d sprite), %0d wrong",
                 lines_checked, lines_skipped, n_pix, n_fixp, n_spr, bad);
        $display("[ng_cart_tb] check cart_ports: %0d P ROM, %0d M ROM, %0d S ROM, %0d C ROM and %0d V ROM requests; %0d sprite lines and %0d fix rows late",
                 n_prom, n_mrom, n_fix, n_crom, n_vrom, n_spr_late, n_fix_late);
        $display("[ng_cart_tb] check cart_run: %0d frames, %0d clocks, %0d VRAM writes, %0d frames written (ROMWAIT %0d, PWAIT %0d, P ROM 1-%0d clocks)",
                 fcount, clocks, n_vram_wr, n_ppm, romwait, pwait, prom_max_lat);
        if (expect_dx != 0)
            $display("[ng_cart_tb] check cart_input: sprite 0 moved by %0d in %0d of %0d frames", expect_dx,
                     dx_frames - dx_bad, dx_frames);
        if (failures != 0) $fatal(1, "[ng_cart_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_cart_tb] PASS: cart_boot, cart_pixels, cart_ports, cart_run%s",
                 (expect_dx != 0) ? ", cart_input" : "");
        $finish;
    end : RUN

    `undef NG_SPR_SLOW
    `undef NG_SPR_FAST
    `undef NG_SPR_AA
    `undef NG_SPR_AA_OFF
    `undef NG_SPR_CROM

endmodule : ng_cart_tb
`default_nettype wire
