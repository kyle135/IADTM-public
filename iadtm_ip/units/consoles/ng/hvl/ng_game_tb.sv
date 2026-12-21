// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng, Gate 9: a commercial cartridge with an AES system ROM, for a long
//  run with input. The images are the user's own, made by the ZedBoard's ng_cart_image.py
//  (the .bin files that go into its DDR); none is stored here. Every ROM answers in one
//  clock, with no wait states, as in MAME; ng_zed_core_tb runs the same files through the
//  board's caches. ng_cart_tb checks pixels against the VRAM; this bench only writes
//  pictures, for sw/ng_game_cmp.py to compare with MAME's.
//    +DIR=<dir>     c.bin p.bin v.bin s.bin m.bin bios.bin desc.bin
//    +FRAMES=<n>    frames to run, counted from reset, each ending at line $1F0
//    +SHOTS=<n>     write a picture every n frames (default 60)
//    +INPUT=<file>  lines "frame buttons": P1's buttons from the end of that frame on, in
//                   hex, 1 = pressed: Select, Start, D, C, B, A, right, left, down, up
//    +OUT=<prefix>  <prefix>_<frame>.ppm, and <prefix>_ym.txt, the YM2610 writes a frame
//  Named checks:
//    game_run     the 68000 does not halt, the watchdog does not fire, all frames run
//    game_ports   one request outstanding on each port; no sprite line or fix row late
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_game_tb;

    logic [ 2:0] auto_anim;                    // The auto-animation counter
    logic        clk = 1'b0, rst_n = 1'b0;
    logic [ 2:0] ctype = 3'd0;
    logic        fbank = 1'b0;
    logic        ce_pix, prom_req, prom_ack = 1'b0, mrom_req, mrom_ack = 1'b0;
    logic        fix_req, fix_ack = 1'b0, crom_req, crom_ack = 1'b0;
    logic        vrom_req, vrom_ack = 1'b0, vromb_req, vromb_ack = 1'b0;
    logic [23:1] prom_adr;
    logic [16:1] srom_adr;
    logic [18:0] mrom_adr;
    logic [16:0] fix_adr;
    logic [23:0] crom_adr, vrom_adr, vromb_adr;
    logic [15:0] prom_dat = '0, srom_dat = '0;
    logic [ 7:0] mrom_dat = '0, vrom_dat = '0, vromb_dat = '0;
    logic [31:0] fix_dat = '0;
    logic [63:0] crom_dat = '0;
    logic        fix_late, spr_late, halted, wdog_fired;
    logic [ 8:0] line;
    logic        vid_ce, vid_de, vid_vs, snd_tick;
    logic [ 7:0] vid_r, vid_g, vid_b;
    logic signed [15:0] snd_l, snd_r;
    logic [15:0] zadr;
    logic [ 7:0] zwdat;
    logic        ziorq_n, zwr_n;
    logic [ 7:0] joy_n = 8'hFF;
    logic [ 1:0] start_n = 2'b11, select_n = 2'b11;

    always #20.69 clk = ~clk;

    ng dut (
        .i_clk         ( clk      ), .i_rst_n       ( rst_n    ),
        .o_ce_ym       (          ), .o_ce_pix      ( ce_pix   ), .o_ce_z80 (        ),
        .i_romwait     ( 1'b0     ), .i_pwait       ( 2'd0     ),
        .o_prom_rd     (          ), .o_prom_adr    ( prom_adr ), .i_prom_dat ( prom_dat ),
        .o_prom_req    ( prom_req ), .i_prom_ack    ( prom_ack ),
        .o_pbank_wr    (          ),
        .i_cart_type   ( ctype    ), .i_fix_banked ( fbank ),
        .o_srom_rd     (          ), .o_srom_adr    ( srom_adr ), .i_srom_dat ( srom_dat ),
        .o_dev_sel     (          ), .o_dev_rd      (          ), .o_dev_wr   (          ),
        .o_dev_adr     (          ), .o_dev_be      (          ), .o_dev_dat  (          ),
        .i_mcard_dat   ( 16'hFFFF ),
        .i_p1_n        ( joy_n    ), .i_p2_n        ( 8'hFF    ),
        .i_start_n     ( start_n  ), .i_select_n    ( select_n ), .i_status_a ( 8'h00    ),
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
        .o_mon_as_n    (          ), .o_mon_rd_wr_n (          ),
        .o_mon_uds_n   (          ), .o_mon_lds_n   (          ),
        .o_mon_adr     (          ), .o_mon_fc      (          ), .o_mon_dat (     ),
        .o_mon_dtack_n (          ), .o_mon_region  (          ),
        .o_mon_pbank   (          ), .o_mon_fix_late ( fix_late ), .o_mon_spr_late ( spr_late ),
        .o_mon_vrom_late ( ),
        .o_mon_bios_vec(          ), .o_mon_ipl_n   (          ), .o_mon_irq_pend (      ),
        .o_mon_rst_n   (          ), .o_mon_wdog_fired ( wdog_fired ),
        .o_mon_line    ( line     ), .o_mon_hcnt    (          ), .o_mon_frame_start (  ),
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

    //-----------------------------------------------------------------------------------
    // Images, as in the ZedBoard's DDR
    //-----------------------------------------------------------------------------------
    logic [63:0] r_c [0:(1<<23)-1];             // Byte 0 of a row in the top byte
    logic [15:0] r_p [0:(1<<23)-1];
    logic [ 7:0] r_v [0:(1<<24)-1];
    logic [31:0] r_s [0:(1<<17)-1];             // Byte 0 in the top byte
    logic [ 7:0] r_m [0:(1<<19)-1];
    logic [15:0] r_b [0:(1<<16)-1];
    logic [31:0] desc [0:7];
    string       dir;

    function automatic int file(input string name);
        int fd = $fopen({dir, "/", name}, "rb");
        if (fd == 0) $fatal(1, "[ng_game_tb] FAIL: cannot open %s/%s", dir, name);
        return fd;
    endfunction

    initial begin : LOAD
        if (!$value$plusargs("DIR=%s", dir)) $fatal(1, "[ng_game_tb] FAIL: no +DIR=<cartridge files>");
        void'($fread(r_c, file("c.bin"))); void'($fread(r_p, file("p.bin"))); void'($fread(r_v, file("v.bin")));
        void'($fread(r_s, file("s.bin"))); void'($fread(r_m, file("m.bin"))); void'($fread(r_b, file("bios.bin")));
        void'($fread(desc, file("desc.bin")));
        if (desc[0] != "IADT" || desc[1] != "M-NG") $fatal(1, "[ng_game_tb] FAIL: desc.bin has no IADTM-NG");
        ctype = desc[7][2:0];
        fbank = desc[7][4];
        $display("[ng_game_tb] cartridge type %0d, S ROM %s", ctype, fbank ? "banked by row" : "not banked");
    end : LOAD

    function automatic logic [31:0] rev4(input logic [31:0] w);
        return {w[7:0], w[15:8], w[23:16], w[31:24]};
    endfunction

    //-----------------------------------------------------------------------------------
    // ROM ports: one clock each, junk on a bus with no acknowledge
    //-----------------------------------------------------------------------------------
    int          failures = 0;
    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_game_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    logic [63:0] c_row;
    always_comb c_row = r_c[crom_adr[22:0] & {desc[3][18:0], 4'hF}];
    always_ff @(posedge clk) begin : PORTS
        srom_dat  <= r_b[srom_adr];
        prom_ack  <= rst_n && prom_req;
        mrom_ack  <= rst_n && mrom_req;
        fix_ack   <= rst_n && fix_req;
        crom_ack  <= rst_n && crom_req;
        vrom_ack  <= rst_n && vrom_req;
        vromb_ack <= rst_n && vromb_req;
        prom_dat  <= prom_req  ? r_p[prom_adr & desc[2][22:0]] : 16'hDEAD;
        mrom_dat  <= mrom_req  ? r_m[mrom_adr & desc[5][18:0]] : 8'hA5;
        fix_dat   <= fix_req   ? rev4(r_s[fix_adr & {desc[6][13:0], 3'd7}]) : 32'hDEADBEEF;
        crom_dat  <= crom_req  ? {rev4(c_row[31:0]), rev4(c_row[63:32])} : 64'hDEADBEEF_DEADBEEF;
        vrom_dat  <= vrom_req  ? r_v[vrom_adr & desc[4][23:0]] : 8'h5A;
        vromb_dat <= vromb_req ? r_v[vromb_adr & desc[4][23:0]] : 8'h5A;
    end : PORTS

    always @(negedge clk) if (rst_n) begin : LATE
        if (spr_late) check(0, "game_ports", "a sprite line late");
        if (fix_late) check(0, "game_ports", "a fix row late");
        if (wdog_fired) check(0, "game_run", "the watchdog fired");
    end : LATE

    //-----------------------------------------------------------------------------------
    // Frames, input and the YM2610's writes
    //-----------------------------------------------------------------------------------
    int          frames_want = 600, shots = 60, fcount = 0, vcount = 0, n_ppm = 0;
    string       out_prefix = "", input_file = "";
    logic [23:0] vbuf [320*224];
    logic [ 8:0] line_q = '0;
    int          fd_in = 0, in_frame = -1, in_btn = 0, fd_ym = 0, n_ym = 0;
    bit          zwr_q = 1'b0;

    task automatic next_input();
        if (fd_in == 0 || $fscanf(fd_in, "%d %h", in_frame, in_btn) != 2) in_frame = -1;
    endtask

    always @(negedge clk) begin : FRAME
        int fd;
        bit wr;
        if (rst_n) begin
            if (vid_ce && vid_de) begin
                if (vcount < 320 * 224) vbuf[vcount] = {vid_r, vid_g, vid_b};
                vcount++;
            end
            wr = !ziorq_n && !zwr_n && zadr[7:2] == 6'b000001;
            if (wr && !zwr_q) n_ym++;
            zwr_q = wr;
            if (line == 9'h1F0 && line_q != 9'h1F0) begin
                fcount++;
                if (out_prefix != "") begin
                    if (fcount % shots == 0 && vcount == 320 * 224) begin
                        fd = $fopen($sformatf("%s_%0d.ppm", out_prefix, fcount), "wb");
                        $fwrite(fd, "P6\n320 224\n255\n");
                        for (int i = 0; i < 320 * 224; i++) $fwrite(fd, "%c%c%c", vbuf[i][23:16], vbuf[i][15:8], vbuf[i][7:0]);
                        $fclose(fd);
                        n_ppm++;
                    end
                    if (fd_ym == 0) fd_ym = $fopen({out_prefix, "_ym.txt"}, "w");
                    $fwrite(fd_ym, "%0d %0d %0d\n", fcount, n_ym, auto_anim);
                end
                vcount = 0;
                n_ym = 0;
                while (in_frame >= 0 && in_frame <= fcount) begin
                    joy_n = ~in_btn[7:0]; start_n[0] = !in_btn[8]; select_n[0] = !in_btn[9];
                    next_input();
                end
            end
            line_q = line;
        end
    end : FRAME

    initial begin : RUN
        void'($value$plusargs("FRAMES=%d", frames_want));
        void'($value$plusargs("SHOTS=%d", shots));
        void'($value$plusargs("OUT=%s", out_prefix));
        if ($value$plusargs("INPUT=%s", input_file)) begin
            fd_in = $fopen(input_file, "r");
            if (fd_in == 0) $fatal(1, "[ng_game_tb] FAIL: cannot open %s", input_file);
        end
        next_input();
        repeat (8) @(negedge clk);
        rst_n = 1'b1;
        for (longint c = 0; fcount < frames_want && failures < 40 && !halted && c < (longint'(frames_want) + 4) * 405504; c++)
            @(negedge clk);
        check(!halted, "game_run", "the 68000 halted");
        check(fcount >= frames_want, "game_run", $sformatf("%0d of %0d frames", fcount, frames_want));
        if (fd_ym != 0) $fclose(fd_ym);
        if (failures != 0) $fatal(1, "[ng_game_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_game_tb] PASS: game_run, game_ports: %0d frames, %0d pictures", fcount, n_ppm);
        $finish;
    end : RUN

endmodule : ng_game_tb
`default_nettype wire
