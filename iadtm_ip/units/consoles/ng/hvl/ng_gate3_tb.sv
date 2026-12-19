// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng, Gate 3: the Z80 sound subsystem without sound. The 68000 boots
//  sw/ng_gate3.s from the system ROM model (+SROM=<hex> overrides it) and the Z80 runs
//  sw/ng_gate3_z80.s from the M ROM model, whose other bytes hold the ng_rom_model
//  pattern (+MROM=<hex> overrides the image). The two programs talk through REG_SOUND;
//  the bench models ng_zmc from both buses and checks the hardware against it. Named
//  checks:
//    g3_mrom         every Z80 M ROM read: the M ROM address the bank model gives, and
//                    the byte the Z80 receives
//    g3_mrom_port    the M ROM port (Gate 7) under random acknowledge latency: one
//                    request at a time, /WAIT low exactly from each request to its
//                    acknowledge, and each read stretched by exactly the Z80 clocks its
//                    latency needs (none within 4 clocks); every latency 1-MROM_MAX_LAT
//                    seen, at least 10000 requests and 1000 stretched reads
//    g3_zram         every Z80 RAM read returns what the Z80 last wrote there
//    g3_banks        ng_zmc's banks against the model, every clock; every window moved,
//                    through both IN A,(n) and IN r,(C) bank bytes and port mirrors
//    g3_latches      command, reply and /NMI against the model every clock; every 68000
//                    REG_SOUND read gives the reply the Z80 last wrote
//    g3_nmi          each /NMI is followed by a fetch at $0066; none while disabled
//    g3_irq          each YM2610 interrupt acknowledge is followed by a fetch at $0038,
//                    and timer flags set exactly one period apart: 10,368 master
//                    clocks for timer A at N = 1000, 13,824 for timer B at N = 254
//    g3_ssg          in test 8 the SSG output (Gate 8) alternates between 0 and 8191
//                    (level 15 is volume 31) every 8 SSG clocks, at least 20 times, and
//                    is 0 in every other test
//    g3_adpcma       in test 9 (Gate 8) ADPCM-A reads V ROM bytes $000000-$0000FF once
//                    each, in order, and its output is not all 0; no V ROM reads in the
//                    other tests
//    g3_adpcmb       in test 10 (Gate 8) ADPCM-B reads its ROM bytes $000000-$0000FF once
//                    each, in order, and its output is not all 0; no reads elsewhere
//    g3_vrom_port    the V ROM ports (Gate 7) answer ADPCM-A after a random 1-198 clocks
//                    and ADPCM-B after 1-382, their budgets: one read at a time on each,
//                    and no sample late
//    g3_fm           in test 11 (Gate 8) FM samples come every 432 master clocks, the
//                    left output (port B's channel 5) and the right (port A's channel 1)
//                    are each nonzero in at least 300 samples, and both are 0 again
//                    before the test ends; the FM output is 0 in every other test
//    g3_mix          ng_snd_mix's output (Gate 8) one clock after each FM sample equals
//                    its rule applied to ng's FM and SSG of 3 samples before, ADPCM-B of 1
//                    before and ADPCM-A of this one, the SSG over exactly 36 SSG clocks a
//                    sample; 0 in tests
//                    1-7; nonzero for the length of test 8's tone (36 SSG clocks a
//                    sample, less 2) and in at least 100 samples of each of tests 9-11
//    g3_pass_pc      tests 1-13 in order, the Z80 never reports a failure, and the
//                    68000 fetches PASS_PC
//  plus the program's own tests (names in TEST_NAME). Failures accumulate; a nonzero
//  count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_gate3_tb;

    `include "ng_map_ref.svh"

    localparam int PASS_PC    = 'hC00100;
    localparam int BENCH_TEST = 'hFFFFF0;
    localparam int BENCH_FAIL = 'hFFFFF4;
    localparam int LAST_TEST  = 13;
    localparam int TEST_SSG   = 8;
    localparam int TEST_ADPCMA = 9;
    localparam int TEST_ADPCMB = 10;
    localparam int TEST_FM    = 11;
    localparam int TEST_TIMER_A = 4, TEST_TIMER_B = 5;
    localparam int PERIOD_A   = (1024 - 1000) * 144 * 3;   // Master clocks
    localparam int PERIOD_B   = (256 - 254) * 2304 * 3;
    localparam int MAX_CLOCKS = 3000000;
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "z80_ready", "round_trip",
        "command_clear", "timer_a", "timer_b", "timer_poll", "nmi_gate", "ssg_tone",
        "adpcma", "adpcmb", "fm", "last_round_trip", "done"};

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        prom_rd, srom_rd, mrom_req;
    logic [23:1] prom_adr;
    logic [16:1] srom_adr;
    logic [18:0] mrom_adr;
    logic        mrom_ack = 1'b0;
    logic [15:0] prom_dat, srom_dat;
    logic [ 7:0] mrom_dat, mrom_q, mrom_junk = 8'h00;
    logic        ce_z80, z_wait_n;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [21:1] dev_adr;
    logic        as_n, rd_wr_n, uds_n, lds_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic        snd_cmd_wr;
    logic [ 7:0] snd_cmd;
    logic [15:0] z_adr;
    logic [ 7:0] z_rdat, z_wdat, z_reply;
    logic        z_m1_n, z_mreq_n, z_iorq_n, z_rd_n, z_wr_n, z_nmi_n, z_int_n, z_halt_n;
    logic [31:0] z_banks;
    logic [ 1:0] ym_flags;
    logic        ssg_tick;
    logic [15:0] ssg_out;
    logic        a_tick, vrom_req, vrom_ack = 1'b0, vrom_late;
    logic signed [18:0] a_l, a_r;
    logic [23:0] vrom_adr;
    logic [ 7:0] vrom_dat, vrom_q, vrom_junk = 8'h00;
    logic        b_tick, vromb_req, vromb_ack = 1'b0;
    logic signed [15:0] b_l, b_r;
    logic        fm_tick;
    logic signed [17:0] fm_l, fm_r;
    logic [23:0] vromb_adr;
    logic [ 7:0] vromb_dat, vromb_q;
    logic        ym_tick;
    logic        snd_tick;
    logic signed [15:0] snd_l, snd_r;

    always #20.69 clk = ~clk;

    // P ROM port: acknowledge one clock after each request, the registered read of
    // ng_rom_model, which keeps the bus timing of Gates 1-6.
    logic        prom_req, prom_ack = 1'b0;
    always @(posedge clk) prom_ack <= prom_req;

    // C ROM (Gate 6): no sprite graphics; each row is answered one clock later, blank.
    logic        crom_req, crom_ack = 1'b0;
    always_ff @(posedge clk) crom_ack <= crom_req;

    ng dut (
        .i_clk         ( clk      ), .i_rst_n       ( rst_n    ),
        .o_ce_ym       (          ), .o_ce_pix      (          ), .o_ce_z80 ( ce_z80 ),
        .i_romwait     ( 1'b0     ), .i_pwait       ( 2'd0     ),
        .o_prom_rd     ( prom_rd  ), .o_prom_adr    ( prom_adr ), .i_prom_dat ( prom_dat ),
        .o_prom_req    ( prom_req ), .i_prom_ack    ( prom_ack ),
        .o_pbank_wr    (          ),
        .i_cart_type   ( 2'd0 ), .i_fix_banked ( 1'b0 ),
        .o_srom_rd     ( srom_rd  ), .o_srom_adr    ( srom_adr ), .i_srom_dat ( srom_dat ),
        .o_dev_sel     ( dev_sel  ), .o_dev_rd      ( dev_rd   ), .o_dev_wr   ( dev_wr   ),
        .o_dev_adr     ( dev_adr  ), .o_dev_be      (          ), .o_dev_dat  (          ),
        .i_pal         ( 1'b0     ), .o_fixrom_req ( ), .o_fixrom_adr  ( ), .i_fixrom_ack ( 1'b0 ), .i_fixrom_dat ( 32'h0 ),
        .o_crom_req    ( crom_req ), .o_crom_adr ( ), .i_crom_ack ( crom_ack ), .i_crom_dat ( 64'h0 ),
        .o_vid_ce      (          ), .o_vid_de      (          ), .o_vid_hs   (          ),
        .o_vid_vs      (          ), .o_vid_r       (          ), .o_vid_g    (          ),
        .o_vid_b       (          ),
        .o_snd_ssg_tick ( ssg_tick ), .o_snd_ssg  ( ssg_out    ),
        .o_snd_adpcma_tick ( a_tick ), .o_snd_adpcma_l ( a_l ), .o_snd_adpcma_r ( a_r ),
        .o_vrom_req ( vrom_req ), .o_vrom_adr ( vrom_adr ), .i_vrom_ack ( vrom_ack ),
        .i_vrom_dat ( vrom_dat ),
        .o_snd_adpcmb_tick ( b_tick ), .o_snd_adpcmb_l ( b_l ), .o_snd_adpcmb_r ( b_r ),
        .o_vromb_req ( vromb_req ), .o_vromb_adr ( vromb_adr ), .i_vromb_ack ( vromb_ack ),
        .i_vromb_dat ( vromb_dat ),
        .o_snd_fm_tick ( fm_tick ), .o_snd_fm_l ( fm_l ), .o_snd_fm_r ( fm_r ),
        .o_snd_tick ( snd_tick ), .o_snd_l ( snd_l ), .o_snd_r ( snd_r ),
        .o_mon_line    (          ), .o_mon_hcnt    (          ), .o_mon_frame_start (  ),
        .o_mon_lspc_vblank (      ), .o_mon_lspc_timer (       ), .o_mon_auto_anim (    ),
        .i_mcard_dat   ( stub_dat(R_MCARD, dev_adr) ),
        .i_p1_n        ( 8'hFF    ), .i_p2_n        ( 8'hFF    ),
        .i_start_n     ( 2'b11    ), .i_select_n    ( 2'b11    ), .i_status_a ( 8'hFF    ),
        .o_p1_out      (          ), .o_p2_out      (          ), .o_crdbank  (          ),
        .o_sys_latch   (          ),
        .o_mrom_req    ( mrom_req ), .o_mrom_adr    ( mrom_adr ), .i_mrom_ack ( mrom_ack ),
        .i_mrom_dat    ( mrom_dat ),
        .i_irq_vblank  ( 1'b0     ), .i_irq_timer   ( 1'b0     ),
        .o_mon_as_n    ( as_n     ), .o_mon_rd_wr_n ( rd_wr_n  ),
        .o_mon_uds_n   ( uds_n    ), .o_mon_lds_n   ( lds_n    ),
        .o_mon_adr     ( adr      ), .o_mon_fc      ( fc       ), .o_mon_dat ( dat ),
        .o_mon_dtack_n (          ), .o_mon_region  (          ),
        .o_mon_pbank   (          ), .o_mon_fix_late ( ), .o_mon_spr_late ( ),
        .o_mon_vrom_late ( vrom_late ),
        .o_mon_bios_vec(          ), .o_mon_ipl_n   (          ), .o_mon_irq_pend (      ),
        .o_mon_rst_n   (          ), .o_mon_wdog_fired (       ),
        .o_mon_snd_cmd_wr ( snd_cmd_wr ), .o_mon_snd_cmd ( snd_cmd ),
        .o_zmon_adr    ( z_adr    ), .o_zmon_rdat   ( z_rdat   ), .o_zmon_wdat ( z_wdat  ),
        .o_zmon_m1_n   ( z_m1_n   ), .o_zmon_mreq_n ( z_mreq_n ), .o_zmon_iorq_n ( z_iorq_n ),
        .o_zmon_rd_n   ( z_rd_n   ), .o_zmon_wr_n   ( z_wr_n   ), .o_zmon_nmi_n ( z_nmi_n ),
        .o_zmon_int_n  ( z_int_n  ), .o_zmon_halt_n ( z_halt_n ),
        .o_zmon_wait_n ( z_wait_n ), .o_zmon_reply ( z_reply ),
        .o_zmon_banks  ( z_banks  ), .o_zmon_ym_flags ( ym_flags ), .o_zmon_ym_tick ( ym_tick ),
        .o_halted      ( halted   )
    );

    ng_rom_model #(.AW(18), .DW(8), .PLUSARG("VROMB"), .PATTERN(1'b1)) u_vromb (
        .i_clk ( clk ), .i_adr ( vromb_adr[17:0] ), .o_dat ( vromb_q ));
    ng_rom_model #(.AW(18), .DW(8), .PLUSARG("VROM"), .PATTERN(1'b1)) u_vrom (
        .i_clk ( clk ), .i_adr ( vrom_adr[17:0] ), .o_dat ( vrom_q ));
    ng_rom_model #(.AW(16), .INIT_FILE("sw/out/ng_gate3.hex"), .PLUSARG("SROM")) u_srom (
        .i_clk ( clk ), .i_adr ( srom_adr ), .o_dat ( srom_dat ));
    ng_rom_model #(.AW(20), .PLUSARG("PROM"), .PATTERN(1'b1)) u_prom (
        .i_clk ( clk ), .i_adr ( prom_adr[20:1] ), .o_dat ( prom_dat ));
    ng_rom_model #(.AW(19), .DW(8), .INIT_FILE("sw/out/ng_gate3_z80.hex"), .PLUSARG("MROM"),
                   .PATTERN(1'b1)) u_mrom (
        .i_clk ( clk ), .i_adr ( mrom_adr ), .o_dat ( mrom_q ));

    //-----------------------------------------------------------------------------------
    // Model and bookkeeping
    //-----------------------------------------------------------------------------------
    int          failures = 0;
    int          test_id = 0;
    bit          passed = 0;
    longint      clk_n = 0;
    int          m_bank [4] = '{'h1E, 'h0E, 'h06, 'h02};
    logic [ 7:0] m_cmd = 0, m_reply = 0, m_reply_prev = 0;
    longint      reply_clk = -100;             // When the Z80 last wrote the reply
    bit          m_en = 0, m_pend = 0;
    logic [ 7:0] zram [0:2047];
    bit          zram_ok [0:2047];
    int          n_mrom = 0, n_zram = 0, n_snd_rd = 0, n_nmi = 0, n_irq = 0;
    int          n_sel [4], n_sel_mirror = 0;
    bit          bank_seen [4][256];
    longint      last_set [2] = '{-1, -1};
    int          n_period [2];
    int          nmi_wait = -1, irq_wait = -1; // M1 fetches since /NMI fell or since IACK

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_gate3_tb] FAIL %s: %s (t=%0t, test %0d %s)",
                                        name, msg, $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom (or $urandom_range); a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    //-----------------------------------------------------------------------------------
    // M ROM port: each request is acknowledged a random 1 to MROM_MAX_LAT clocks later
    // (+MROM_MAX_LAT=<n>, default 16), half of them within the 4 clocks that cost the
    // Z80 no time; the data bus carries junk except in the acknowledge clock. g3_mrom_port
    // checks /WAIT every clock (low from the request to the acknowledge, high otherwise)
    // and counts the Z80 clock enables that see it low in each read: ceil((L - 4) / 6)
    // for latency L > 4, none for L <= 4.
    //-----------------------------------------------------------------------------------
    localparam int MROM_FREE = 4;
    int          mrom_max_lat = 16;
    int          mrom_lat = 0, mrom_left = 0, mrom_waits = 0;
    int          n_mrom_req = 0, n_mrom_waited = 0, n_mrom_wait_clk = 0;
    bit          mrom_lat_seen [1:64];

    assign mrom_dat = mrom_ack ? mrom_q : mrom_junk;

    function automatic int mrom_want_waits(input int lat);
        return (lat <= MROM_FREE) ? 0 : (lat - MROM_FREE + 5) / 6;
    endfunction

    task automatic mrom_close;
        if (mrom_lat != 0)
            check(mrom_waits == mrom_want_waits(mrom_lat), "g3_mrom_port",
                  $sformatf("latency %0d: the Z80 waited %0d clocks, want %0d", mrom_lat,
                            mrom_waits, mrom_want_waits(mrom_lat)));
        if (mrom_waits != 0) n_mrom_waited++;
        n_mrom_wait_clk += mrom_waits;
        mrom_lat = 0; mrom_waits = 0;
    endtask

    always @(posedge clk) begin : MROM_PORT
        bit ack_next;
        ack_next = 1'b0;
        mrom_junk <= 8'(urand());
        if (!rst_n) begin
            mrom_left = 0; mrom_lat = 0; mrom_waits = 0;
        end else begin
            check(z_wait_n == !(mrom_req || mrom_left != 0 || mrom_ack), "g3_mrom_port",
                  $sformatf("/WAIT %0d, request %0d, %0d clocks to the acknowledge", z_wait_n,
                            mrom_req, mrom_left));
            if (ce_z80 && !z_wait_n) mrom_waits++;
            if (mrom_req) begin
                check(mrom_left == 0, "g3_mrom_port", "a request before the last one's acknowledge");
                mrom_close();
                mrom_lat  = 1 + int'(urand() % ((urand() % 2) ? MROM_FREE : mrom_max_lat));
                mrom_left = mrom_lat;
                mrom_lat_seen[mrom_lat] = 1;
                n_mrom_req++;
            end
            if (mrom_left != 0) begin
                mrom_left--;
                ack_next = (mrom_left == 0);
            end
        end
        mrom_ack <= ack_next;
    end : MROM_PORT

    function automatic int ref_mrom(input int z);
        if (z < 'h8000)      return z;
        else if (z < 'hC000) return (m_bank[3] % 32) * 'h4000 + (z - 'h8000);
        else if (z < 'hE000) return (m_bank[2] % 64) * 'h2000 + (z - 'hC000);
        else if (z < 'hF000) return (m_bank[1] % 128) * 'h1000 + (z - 'hE000);
        else                 return m_bank[0] * 'h800 + (z - 'hF000);
    endfunction

    //-----------------------------------------------------------------------------------
    // Z80 monitor, every negedge: first compare the registered state with the model,
    // then apply the events of this clock (the DUT registers them at the next posedge).
    //-----------------------------------------------------------------------------------
    bit          p_mem_rd = 0, p_mem_wr = 0, p_io_rd = 0, p_io_wr = 0, p_iack = 0, p_fetch = 0;
    logic [15:0] c_zadr;
    logic [ 7:0] c_zdat;
    logic [ 1:0] p_flags = 0;
    bit          p_nmi_n = 1;

    always @(negedge clk) begin : Z80_MONITOR
        bit mem_rd, mem_wr, io_rd, io_wr, iack, fetch;
        clk_n++;
        if (!rst_n) begin
            p_mem_rd = 0; p_mem_wr = 0; p_io_rd = 0; p_io_wr = 0; p_iack = 0; p_fetch = 0;
        end else begin
            check(z_reply == m_reply && dut.u_ng_zmc.o_cmd == m_cmd, "g3_latches",
                  $sformatf("reply %h command %h, want %h %h", z_reply, dut.u_ng_zmc.o_cmd,
                            m_reply, m_cmd));
            check(z_nmi_n == !(m_en && m_pend), "g3_latches",
                  $sformatf("/NMI %0d, want enabled %0d pending %0d", z_nmi_n, m_en, m_pend));
            check(z_banks == {3'd0, 5'(m_bank[3]), 2'd0, 6'(m_bank[2]), 1'b0, 7'(m_bank[1]),
                              8'(m_bank[0])}, "g3_banks", $sformatf("banks %h", z_banks));

            mem_rd = !z_mreq_n && !z_rd_n;
            mem_wr = !z_mreq_n && !z_wr_n;
            io_rd  = !z_iorq_n && !z_rd_n && z_m1_n;
            io_wr  = !z_iorq_n && !z_wr_n && z_m1_n;
            iack   = !z_iorq_n && !z_m1_n;
            fetch  = mem_rd && !z_m1_n;

            // /NMI and IACK: the handler fetches follow.
            if (!z_nmi_n && p_nmi_n) begin
                check(m_en, "g3_nmi", "/NMI while disabled");
                nmi_wait = 0;
                n_nmi++;
            end
            if (iack && !p_iack) begin
                irq_wait = 0;
                n_irq++;
                check(!z_int_n, "g3_irq", "an acknowledge without /INT");
            end
            if (fetch && !p_fetch) begin
                if (irq_wait >= 0) begin
                    check(z_adr == 16'h0038, "g3_irq", $sformatf("first fetch after IACK at $%04h", z_adr));
                    irq_wait = -1;
                end
                if (nmi_wait >= 0) begin
                    if (z_adr == 16'h0066) nmi_wait = -1;
                    else if (++nmi_wait > 3) begin
                        check(0, "g3_nmi", "no fetch at $0066 after /NMI");
                        nmi_wait = -1;
                    end
                end
            end

            // Memory: the address at the start, the data at the end of the read.
            if (mem_rd && !p_mem_rd) begin
                c_zadr = z_adr;
                if (z_adr < 16'hF800) begin
                    check(mrom_adr == 19'(ref_mrom(int'(z_adr))), "g3_mrom",
                          $sformatf("Z80 $%04h: M ROM $%05h, want $%05h", z_adr, mrom_adr,
                                    ref_mrom(int'(z_adr))));
                end
            end
            if (mem_rd) c_zdat = z_rdat;
            if (!mem_rd && p_mem_rd) begin
                if (c_zadr < 16'hF800) begin
                    check(c_zdat == u_mrom.r_mem[ref_mrom(int'(c_zadr))], "g3_mrom",
                          $sformatf("Z80 $%04h read %h, want %h", c_zadr, c_zdat,
                                    u_mrom.r_mem[ref_mrom(int'(c_zadr))]));
                    n_mrom++;
                end else if (zram_ok[c_zadr[10:0]]) begin
                    check(c_zdat == zram[c_zadr[10:0]], "g3_zram",
                          $sformatf("Z80 $%04h read %h, want %h", c_zadr, c_zdat, zram[c_zadr[10:0]]));
                    n_zram++;
                end
            end
            if (mem_wr && !p_mem_wr && z_adr >= 16'hF800) begin
                zram[z_adr[10:0]] = z_wdat;
                zram_ok[z_adr[10:0]] = 1;
            end

            // I/O: the model's side effects at the start, port $00 data at the end.
            if (io_rd && !p_io_rd) begin
                c_zadr = z_adr;
                if (z_adr[7:0] == 8'h00) m_pend = 0;
                if (z_adr[3:2] == 2'b10) begin
                    m_bank[z_adr[1:0]] = int'(z_adr[15:8]) % (256 >> z_adr[1:0]);
                    n_sel[z_adr[1:0]]++;
                    bank_seen[z_adr[1:0]][z_adr[15:8]] = 1;
                    if (z_adr[7:4] != 4'h0) n_sel_mirror++;
                end
            end
            if (io_rd) c_zdat = z_rdat;
            if (!io_rd && p_io_rd && c_zadr[7:0] == 8'h00)
                check(c_zdat == m_cmd, "g3_latches",
                      $sformatf("IN ($00) read %h, want %h", c_zdat, m_cmd));
            if (io_wr && !p_io_wr) begin
                if (z_adr[7:0] == 8'h00) m_cmd = 0;
                if (z_adr[7:0] == 8'h08) m_en = 1;
                if (z_adr[7:0] == 8'h18) m_en = 0;
                if (z_adr[7:0] == 8'h0C) begin
                    m_reply_prev = m_reply; m_reply = z_wdat; reply_clk = clk_n;
                end
            end

            // The 68000's command.
            if (snd_cmd_wr) begin m_cmd = snd_cmd; m_pend = 1; end

            // YM2610 timer flags: periods within the timer tests.
            for (int t = 0; t < 2; t++)
                if (ym_flags[t] && !p_flags[t]) begin
                    if (last_set[t] >= 0 && test_id == (t ? TEST_TIMER_B : TEST_TIMER_A)) begin
                        check(clk_n - last_set[t] == (t ? PERIOD_B : PERIOD_A), "g3_irq",
                              $sformatf("timer %s flags %0d clocks apart, want %0d", t ? "B" : "A",
                                        clk_n - last_set[t], t ? PERIOD_B : PERIOD_A));
                        n_period[t]++;
                    end
                    last_set[t] = clk_n;
                end
            for (int t = 0; t < 2; t++)
                if (test_id != (t ? TEST_TIMER_B : TEST_TIMER_A)) last_set[t] = -1;

            if (z_reply >= 8'hE0 && z_reply <= 8'hEF && m_reply == z_reply)
                check(0, "g3_pass_pc", $sformatf("the Z80 reported failure %0d", z_reply - 8'hE0));

            p_mem_rd = mem_rd; p_mem_wr = mem_wr; p_io_rd = io_rd; p_io_wr = io_wr;
            p_iack = iack; p_fetch = fetch; p_flags = ym_flags; p_nmi_n = z_nmi_n;
        end
    end : Z80_MONITOR

    //-----------------------------------------------------------------------------------
    // SSG output: in test 8 a square wave 0 / 8191, half a period 8 SSG clocks; silent
    // in the other tests (every level is 0 there)
    //-----------------------------------------------------------------------------------
    int          n_ssg_toggle = 0, n_ssg_odd = 0, ssg_ticks = 0, ssg_last_change = -1;
    logic [15:0] ssg_prev = 0;

    always @(negedge clk) begin : SSG_MONITOR
        if (rst_n && ssg_tick) begin
            ssg_ticks++;
            if (test_id != TEST_SSG && test_id != TEST_SSG + 1)
                check(ssg_out == 16'd0, "g3_ssg", $sformatf("SSG output %0d outside test 8", ssg_out));
            if (test_id == TEST_SSG) begin
                check(ssg_out == 16'd0 || ssg_out == 16'd8191, "g3_ssg",
                      $sformatf("SSG output %0d, want 0 or 8191", ssg_out));
                // Changes 8 SSG clocks apart are the square wave; the level writes
                // that start and stop it give at most two others.
                if (ssg_out != ssg_prev) begin
                    if (ssg_last_change >= 0 && ssg_ticks - ssg_last_change == 8)
                        n_ssg_toggle++;
                    else if (ssg_last_change >= 0)
                        n_ssg_odd++;
                    ssg_last_change = ssg_ticks;
                end
            end
            ssg_prev = ssg_out;
        end
    end : SSG_MONITOR

    //-----------------------------------------------------------------------------------
    // ADPCM-A: V ROM reads $000000-$0000FF in order in test 9 only; output not all 0
    //-----------------------------------------------------------------------------------
    int n_vrom_rd = 0, n_adpcma_nz = 0;

    //-----------------------------------------------------------------------------------
    // V ROM ports (Gate 7): ADPCM-A's reads answered a random 1-198 clocks later and
    // ADPCM-B's 1-382 (their budgets), junk on the data buses otherwise; g3_vrom_port
    // checks one read at a time on each port and no late sample.
    //-----------------------------------------------------------------------------------
    int          vrom_left = 0, vromb_left = 0, n_vrom_late = 0, n_vrom_wait = 0;

    assign vrom_dat  = vrom_ack  ? vrom_q  : vrom_junk;
    assign vromb_dat = vromb_ack ? vromb_q : ~vrom_junk;

    // Each acknowledge is one nonblocking assignment a clock, of a value worked out with
    // blocking ones: Questa 2021.1 was seen to drop a 1 assigned after a default 0 to
    // the same variable in the same process and clock.
    always @(posedge clk) begin : VROM_PORTS
        bit a_next, b_next;
        a_next = 1'b0;
        b_next = 1'b0;
        vrom_junk <= 8'(urand());
        if (rst_n) begin
            if (vrom_late) n_vrom_late++;
            if (vrom_req) begin
                check(vrom_left == 0, "g3_vrom_port", "a V ROM read before the last acknowledge");
                vrom_left = 1 + int'(urand() % 198);
                n_vrom_wait += vrom_left;
            end
            if (vromb_req) begin
                check(vromb_left == 0, "g3_vrom_port", "an ADPCM-B read before the last acknowledge");
                vromb_left = 1 + int'(urand() % 382);
                n_vrom_wait += vromb_left;
            end
            if (vrom_left != 0) begin
                vrom_left--;
                a_next = (vrom_left == 0);
            end
            if (vromb_left != 0) begin
                vromb_left--;
                b_next = (vromb_left == 0);
            end
        end
        vrom_ack  <= a_next;
        vromb_ack <= b_next;
    end : VROM_PORTS

    always @(negedge clk) begin : ADPCMA_MONITOR
        if (rst_n) begin
            if (vrom_req) begin
                check(test_id == TEST_ADPCMA, "g3_adpcma", "a V ROM read outside test 9");
                check(vrom_adr == 24'(n_vrom_rd), "g3_adpcma",
                      $sformatf("V ROM read $%06h, want $%06h", vrom_adr, n_vrom_rd));
                n_vrom_rd++;
            end
            if (a_tick && test_id == TEST_ADPCMA && (a_l != 0 || a_r != 0)) begin
                check(a_l == a_r, "g3_adpcma", "left and right differ with both on");
                n_adpcma_nz++;
            end
        end
    end : ADPCMA_MONITOR

    int n_vromb_rd = 0, n_adpcmb_nz = 0;

    always @(negedge clk) begin : ADPCMB_MONITOR
        if (rst_n) begin
            if (vromb_req) begin
                check(test_id == TEST_ADPCMB, "g3_adpcmb", "an ADPCM-B ROM read outside test 10");
                check(vromb_adr == 24'(n_vromb_rd), "g3_adpcmb",
                      $sformatf("ADPCM-B ROM read $%06h, want $%06h", vromb_adr, n_vromb_rd));
                n_vromb_rd++;
            end
            if (b_tick && test_id == TEST_ADPCMB && (b_l != 0 || b_r != 0)) begin
                check(b_l == b_r, "g3_adpcmb", "left and right differ with both on");
                n_adpcmb_nz++;
            end
        end
    end : ADPCMB_MONITOR

    //-----------------------------------------------------------------------------------
    // FM: in test 11 port B's channel on the left and port A's on the right, silent
    // again before the test ends; silent in every other test
    //-----------------------------------------------------------------------------------
    int          n_fm_l_nz = 0, n_fm_r_nz = 0, n_fm_tick = 0, fm_last_tick = -1;
    logic        fm_quiet = 1'b1;               // The last sample was 0 on both sides

    always @(negedge clk) begin : FM_MONITOR
        if (rst_n && fm_tick) begin
            if (fm_last_tick >= 0)
                check(clk_n - fm_last_tick == 432, "g3_fm",
                      $sformatf("FM samples %0d master clocks apart", clk_n - fm_last_tick));
            fm_last_tick = clk_n;
            n_fm_tick++;
            if (test_id != TEST_FM)
                check(fm_l == 0 && fm_r == 0, "g3_fm",
                      $sformatf("FM output %0d / %0d in test %0d", fm_l, fm_r, test_id));
            else begin
                if (fm_l != 0) n_fm_l_nz++;
                if (fm_r != 0) n_fm_r_nz++;
            end
            fm_quiet = (fm_l == 0) && (fm_r == 0);
        end
    end : FM_MONITOR

    //-----------------------------------------------------------------------------------
    // Mix: the rule of hdl/ng_snd_mix.sv's header, written again here, on ng's own
    // outputs; the SSG window is every SSG tick since the previous FM tick, one in the
    // FM tick's clock included
    //-----------------------------------------------------------------------------------
    int          mix_sum = 0, mix_n = 0, n_mix = 0, n_mix_win_bad = 0, n_mix_bad = 0;
    int          n_mix_nz [LAST_TEST+1];
    bit          mix_first = 1'b1, mix_due = 1'b0;
    int          mix_want_l, mix_want_r;
    // The sources of the last 3 samples, oldest first (the mix's delays)
    int          mix_fl [3] = '{0, 0, 0}, mix_fr [3] = '{0, 0, 0}, mix_s [3] = '{0, 0, 0};
    int          mix_bl = 0, mix_br = 0;

    function automatic int clamp16(input int v);
        return (v > 32767) ? 32767 : ((v < -32768) ? -32768 : v);
    endfunction

    function automatic int mix_rule(input int fm, input int a, input int b, input int s);
        return clamp16(clamp16(fm + (a >>> 1) + (b >>> 1)) + int'((longint'(s) * 4161) >>> 17));
    endfunction

    initial for (int i = 0; i <= LAST_TEST; i++) n_mix_nz[i] = 0;

    always @(negedge clk) begin : MIX_MONITOR
        if (rst_n) begin
            check(snd_tick == mix_due, "g3_mix", $sformatf("o_snd_tick %b, FM tick a clock ago %b",
                                                          snd_tick, mix_due));
            if (snd_tick && mix_due) begin
                n_mix++;
                if (int'(snd_l) != mix_want_l || int'(snd_r) != mix_want_r) begin
                    n_mix_bad++;
                    if (n_mix_bad <= 10) check(0, "g3_mix", $sformatf("mix %0d / %0d, want %0d / %0d",
                                                                      snd_l, snd_r, mix_want_l, mix_want_r));
                end
                if (snd_l != 0 || snd_r != 0) n_mix_nz[test_id]++;
            end
            if (ssg_tick) begin
                mix_sum += int'(ssg_out);
                mix_n++;
            end
            mix_due = fm_tick;
            if (fm_tick) begin
                if (!mix_first && mix_n != 36) begin
                    n_mix_win_bad++;
                    if (n_mix_win_bad <= 5) check(0, "g3_mix", $sformatf("%0d SSG ticks in a window", mix_n));
                end
                mix_want_l = mix_rule(mix_fl[0], int'(a_l), mix_bl, mix_s[0]);
                mix_want_r = mix_rule(mix_fr[0], int'(a_r), mix_br, mix_s[0]);
                mix_fl     = '{mix_fl[1], mix_fl[2], int'(fm_l)};
                mix_fr     = '{mix_fr[1], mix_fr[2], int'(fm_r)};
                mix_s      = '{mix_s[1], mix_s[2], mix_sum};
                mix_bl     = int'(b_l);
                mix_br     = int'(b_r);
                mix_first  = 1'b0;
                mix_sum    = 0;
                mix_n      = 0;
            end
        end
    end : MIX_MONITOR

    //-----------------------------------------------------------------------------------
    // 68000 monitor: one record per /AS assertion
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          a68;
    bit          rd68;
    logic [15:0] d68;
    logic [ 1:0] be68;

    always @(negedge clk) begin : M68K_MONITOR
        if (rst_n && !as_n) begin
            if (len == 0) begin a68 = {adr, 1'b0}; rd68 = rd_wr_n; be68 = 2'b00; end
            len++;
            be68 |= {!uds_n, !lds_n};
            d68 = dat;
        end else if (len > 0) begin
            len = 0;
            if (fc != 3'b111) begin
                if (rd68 && a68 >= 'h320000 && a68 <= 'h33FFFF && be68[1]) begin
                    // A reply written in the last clocks of the read may not be in it yet.
                    check(d68[15:8] == m_reply ||
                          (clk_n - reply_clk < 16 && d68[15:8] == m_reply_prev), "g3_latches",
                          $sformatf("REG_SOUND read %h, want the reply %h", d68[15:8], m_reply));
                    n_snd_rd++;
                end
                if (!rd68 && a68 == BENCH_TEST) begin
                    if (test_id == TEST_FM)
                        check(fm_quiet, "g3_fm", "FM output still nonzero when test 11 ends");
                    check(int'(d68) == test_id + 1, "g3_pass_pc",
                          $sformatf("test %0d after test %0d", d68, test_id));
                    if (test_id > 0) $display("[ng_gate3_tb] check rom_%s (test %0d) passed at clock %0d",
                                              TEST_NAME[test_id], test_id, clk_n);
                    test_id = int'(d68);
                end
                if (!rd68 && a68 == BENCH_FAIL)
                    check(0, "rom_test", $sformatf("the 68000 program failed test %0d (%s), reply %h",
                          d68, (d68 <= LAST_TEST) ? TEST_NAME[d68] : "exception", z_reply));
                if (rd68 && fc == 3'b110 && a68 == PASS_PC) begin
                    check(test_id == LAST_TEST, "g3_pass_pc", "PASS_PC fetched early");
                    passed = 1;
                end
            end
        end
    end : M68K_MONITOR

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks;
        void'($value$plusargs("MROM_MAX_LAT=%d", mrom_max_lat));
        if (mrom_max_lat < 1 || mrom_max_lat > 64) $fatal(1, "[ng_gate3_tb] MROM_MAX_LAT must be 1-64");
        repeat (8) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (40) @(negedge clk);
        check(passed, "g3_pass_pc", $sformatf("PASS_PC not reached in %0d clocks (test %0d %s, reply %h)",
                                              clocks, test_id, TEST_NAME[test_id], z_reply));
        if (passed) $display("[ng_gate3_tb] check g3_pass_pc: PASS_PC fetched after test %0d, %0d clocks",
                             test_id, clocks);
        $display("[ng_gate3_tb] check g3_mrom: %0d M ROM reads", n_mrom);
        // The last read may still be in flight when the run ends: count it only if its
        // acknowledge has come and /WAIT is high again.
        if (mrom_left != 0 || mrom_ack || !z_wait_n) mrom_lat = 0;
        mrom_close();
        begin
            int n_seen;
            n_seen = 0;
            for (int l = 1; l <= mrom_max_lat; l++) n_seen += mrom_lat_seen[l];
            $display("[ng_gate3_tb] check g3_mrom_port: %0d requests, %0d of %0d latencies seen, %0d reads waited %0d Z80 clocks",
                     n_mrom_req, n_seen, mrom_max_lat, n_mrom_waited, n_mrom_wait_clk);
            check(n_seen == mrom_max_lat && n_mrom_req >= 10000 &&
                  (mrom_max_lat <= MROM_FREE || n_mrom_waited >= 1000), "g3_mrom_port",
                  "too few requests, latencies or waited reads");
        end
        $display("[ng_gate3_tb] check g3_zram: %0d RAM reads of written bytes", n_zram);
        $display("[ng_gate3_tb] check g3_banks: selects per window %0d %0d %0d %0d, %0d through a port mirror",
                 n_sel[0], n_sel[1], n_sel[2], n_sel[3], n_sel_mirror);
        for (int w = 0; w < 4; w++)
            check(n_sel[w] >= 5 && bank_seen[w][8'hFF], "g3_banks",
                  $sformatf("window %0d: %0d selects", w, n_sel[w]));
        check(n_sel_mirror >= 8, "g3_banks", "too few port mirror selects");
        $display("[ng_gate3_tb] check g3_latches: %0d REG_SOUND reads", n_snd_rd);
        $display("[ng_gate3_tb] check g3_nmi: %0d NMIs taken at $0066", n_nmi);
        check(n_nmi >= 14, "g3_nmi", "fewer NMIs than commands");
        $display("[ng_gate3_tb] check g3_irq: %0d IRQs taken at $0038; %0d timer A and %0d timer B periods exact",
                 n_irq, n_period[0], n_period[1]);
        check(n_irq >= 6 && n_period[0] >= 2 && n_period[1] >= 2, "g3_irq", "too few timer IRQs");
        $display("[ng_gate3_tb] check g3_ssg: %0d toggles 8 SSG clocks apart", n_ssg_toggle);
        $display("[ng_gate3_tb] check g3_adpcma: %0d V ROM reads in order, %0d nonzero samples",
                 n_vrom_rd, n_adpcma_nz);
        check(n_vrom_rd == 256 && n_adpcma_nz > 100, "g3_adpcma", "V ROM reads or output missing");
        $display("[ng_gate3_tb] check g3_vrom_port: %0d reads, %0d clocks of latency in all, %0d late samples",
                 n_vrom_rd + n_vromb_rd, n_vrom_wait, n_vrom_late);
        check(n_vrom_late == 0, "g3_vrom_port", "late ADPCM samples");
        $display("[ng_gate3_tb] check g3_adpcmb: %0d ROM reads in order, %0d nonzero samples",
                 n_vromb_rd, n_adpcmb_nz);
        check(n_vromb_rd == 256 && n_adpcmb_nz > 100, "g3_adpcmb", "ROM reads or output missing");
        $display("[ng_gate3_tb] check g3_fm: %0d samples, %0d left and %0d right nonzero in test 11",
                 n_fm_tick, n_fm_l_nz, n_fm_r_nz);
        check(n_fm_l_nz >= 300 && n_fm_r_nz >= 300, "g3_fm", "FM output missing on a side");
        check(n_ssg_toggle >= 20 && n_ssg_odd <= 2, "g3_ssg",
              $sformatf("%0d toggles 8 SSG clocks apart, %0d others", n_ssg_toggle, n_ssg_odd));
        $display("[ng_gate3_tb] check g3_mix: %0d samples, %0d differ; nonzero in tests 8-11: %0d %0d %0d %0d",
                 n_mix, n_mix_bad, n_mix_nz[TEST_SSG], n_mix_nz[TEST_ADPCMA], n_mix_nz[TEST_ADPCMB],
                 n_mix_nz[TEST_FM]);
        for (int i = 1; i < TEST_SSG; i++)
            check(n_mix_nz[i] == 0, "g3_mix", $sformatf("%0d nonzero samples in test %0d", n_mix_nz[i], i));
        // Test 8's tone lasts n_ssg_toggle half periods of 8 SSG clocks, 36 to a sample.
        check(n_mix_nz[TEST_SSG] >= n_ssg_toggle * 8 / 36 - 2, "g3_mix",
              $sformatf("%0d nonzero samples in test 8 for a tone of %0d SSG clocks",
                        n_mix_nz[TEST_SSG], n_ssg_toggle * 8));
        for (int i = TEST_ADPCMA; i <= TEST_FM; i++)
            check(n_mix_nz[i] >= 100, "g3_mix", $sformatf("%0d nonzero samples in test %0d", n_mix_nz[i], i));
        check(n_mix > 1000, "g3_mix", "too few mixed samples");
        if (failures != 0) $fatal(1, "[ng_gate3_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_gate3_tb] PASS: g3_mrom, g3_mrom_port, g3_zram, g3_banks, g3_latches, g3_nmi, g3_irq, g3_ssg, g3_adpcma, g3_adpcmb, g3_vrom_port, g3_fm, g3_mix, g3_pass_pc, rom tests 1-12");
        $finish;
    end : RUN

endmodule : ng_gate3_tb
`default_nettype wire
