// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// s32x_zed_core with models of the PS DDR behind both ports: the cartridge's S_AXI_HP0
// (../snes/hvl/axi3_ddr_model.sv, random handshakes and a 6-24 clock read latency) and the
// SDRAM's S_AXI_HP1 (ss_axi_ddr_model.sv at the latency measured on the board, with jitter).
// The SDRAM starts with random contents, as the DDR does.
//
//   +ROM=<rom.bin> +DESC=<desc.bin>   the files md_cart_image.py makes, preloaded as xsdb
//                    would write them
//   +SD=<card.img>   instead: an SD card image (sw/zedboard_sd_image.py, tag 32X) that the
//                    loader must copy into the DDR (+ROM may still name the ROM, to check
//                    the copy)
//   +frames=N        VGA frames to run after the console starts, or after the last reset
//                    (default 20)
//   +ppm=<file>      the last frame's picture (320 x 448)
//   +btnc=N          press BTNC in VGA frame N, with bursts on both ports: power-on again
//   +button=N        then, in frame N after that, SW5 and BTNR: the reset button
//   +sw=HH +btn=H   the switches and {BTNU, BTND, BTNL, BTNR} from the start (hex). +sw=40
//                    is the scanlines, which the dot check below then reports as faults
//   +nodesc          expect no descriptor: LD5 on and the console held in reset
//   +comm            log the first 400 writes to the communication words (68000 or SH-2)
//   +SAVE=<save.bin> with +SD: the card's save file (at 0x1070_0000). It must be in
//                    md_cart's RAM after the load; then the RAM is changed and marked
//                    written, and the card must get it in the save's blocks; then changed
//                    again and BTNC pressed at once: saved before the card is read again,
//                    which brings it back into the RAM
//
// Checks: the console starts and its 68000 does not halt; both SH-2s run the demo from the
// SDRAM and the 32X is on (ADEN); VGA horizontal sync every 1,710 clocks and vertical every
// 896,040; each VGA dot is the console's, less the lowest bit of each colour, on both of its
// lines; at least 32 colours; the sound's left channel spans at least 1,024; no AXI
// protocol fault on either port; the LEDs; o_mon.
//---------------------------------------------------------------------------------------
module s32x_zed_core_tb;

    localparam int    MEM_BYTES = (4 << 20) + 4096;
    localparam int    W = 320, H = 448;

    logic clk = 0, clk_codec = 0, clk_100 = 0;
    always #9.312 clk = !clk;
    always @(posedge clk) clk_codec <= !clk_codec;
    always #5 clk_100 = !clk_100;

    logic        rst_n = 0, ps_rst_n = 0;
    logic [1:0]  mon_sel = 0;
    logic [3:0]  btn = '0;
    logic [7:0]  sw  = '0;
    wire  [7:0]  led;
    wire  [63:0] mon;
    wire  [3:0]  vr, vg, vb;
    wire         vhs, vvs, run, no_rom, frame, halted;
    wire signed [15:0] snd_l, snd_r;

    wire  [31:0] araddr, awaddr, beat_adr;
    wire  [3:0]  arlen, awlen;
    wire         arvalid, arready, rready, rvalid, rlast;
    wire         awvalid, awready, wvalid, wready, wlast, bvalid, bready, beat_we;
    wire  [63:0] rdata, wdata, beat_dat;
    wire  [1:0]  rresp, bresp;
    wire  [31:0] m_araddr, m_awaddr;
    wire  [3:0]  m_arlen;
    wire         m_arvalid, m_arready, m_rready, m_rvalid, m_rlast;
    wire         m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
    wire  [63:0] m_rdata, m_wdata;
    wire  [7:0]  m_wstrb;
    wire  [1:0]  m_rresp, m_bresp;
    int          ddr_errors, ddr_reads, ddr_writes, sd_reads, sd_bad, sd_writes, wr_faults, wr_bursts;

    tri1 usb1_dp, usb1_dn, usb2_dp, usb2_dn, scl, sda;
    wire sd_cs, sd_sclk, sd_mosi, sd_miso, sd_loaded, scl_oen, sda_oen, bclk, lrclk, sdata;

    s32x_zed_core #( .TIMEOUT ( 4096 ), .SAVE_QUIET ( 16 ) ) u_core (
        .i_clk ( clk ), .i_clk_codec ( clk_codec ), .i_clk_100 ( clk_100 ),
        .i_locked ( 1'b1 ), .i_rst_n ( rst_n ), .i_ps_rst_n ( ps_rst_n ),
        .i_btn ( btn ), .i_sw ( sw ), .o_led ( led ),
        .o_vga_r ( vr ), .o_vga_g ( vg ), .o_vga_b ( vb ), .o_vga_hs ( vhs ), .o_vga_vs ( vvs ),
        .o_ac_bclk ( bclk ), .o_ac_lrclk ( lrclk ), .o_ac_sdata ( sdata ),
        .o_ac_scl_oen ( scl_oen ), .i_ac_scl ( scl ), .o_ac_sda_oen ( sda_oen ), .i_ac_sda ( sda ),
        .io_usb1_dp ( usb1_dp ), .io_usb1_dn ( usb1_dn ), .io_usb2_dp ( usb2_dp ), .io_usb2_dn ( usb2_dn ),
        .o_sd_cs ( sd_cs ), .o_sd_sclk ( sd_sclk ), .o_sd_mosi ( sd_mosi ), .i_sd_miso ( sd_miso ),
        .o_araddr ( araddr ), .o_arvalid ( arvalid ), .i_arready ( arready ), .o_arlen ( arlen ),
        .i_rdata ( rdata ), .i_rresp ( rresp ), .i_rlast ( rlast ), .i_rvalid ( rvalid ),
        .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awlen ( awlen ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wlast ( wlast ), .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ),
        .o_ram_araddr ( m_araddr ), .o_ram_arvalid ( m_arvalid ), .i_ram_arready ( m_arready ),
        .o_ram_arlen ( m_arlen ), .i_ram_rdata ( m_rdata ), .i_ram_rresp ( m_rresp ),
        .i_ram_rlast ( m_rlast ), .i_ram_rvalid ( m_rvalid ), .o_ram_rready ( m_rready ),
        .o_ram_awaddr ( m_awaddr ), .o_ram_awvalid ( m_awvalid ), .i_ram_awready ( m_awready ),
        .o_ram_wdata ( m_wdata ), .o_ram_wstrb ( m_wstrb ), .o_ram_wvalid ( m_wvalid ),
        .i_ram_wready ( m_wready ), .i_ram_bresp ( m_bresp ), .i_ram_bvalid ( m_bvalid ),
        .o_ram_bready ( m_bready ),
        .i_mon_sel ( mon_sel ), .o_mon ( mon ),
        .o_run ( run ), .o_no_rom ( no_rom ), .o_sd_loaded ( sd_loaded ), .o_frame ( frame ),
        .o_snd_l ( snd_l ), .o_snd_r ( snd_r ), .o_halted ( halted ));

    axi3_ddr_model #( .MEM_BYTES ( MEM_BYTES ) ) ddr (
        .i_clk ( clk ), .i_dead ( 1'b0 ),
        .i_araddr ( araddr ), .i_arlen ( arlen ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rresp ( rresp ), .o_rlast ( rlast ), .o_rvalid ( rvalid ),
        .i_rready ( rready ),
        .i_awaddr ( 32'd0 ), .i_awvalid ( 1'b0 ), .o_awready ( ), .i_wdata ( 64'd0 ),
        .i_wlast ( 1'b1 ), .i_wvalid ( 1'b0 ), .o_wready ( ), .o_bresp ( ), .o_bvalid ( ),
        .i_bready ( 1'b1 ),
        .o_errors ( ddr_errors ), .o_reads ( ddr_reads ), .o_writes ( ddr_writes ));

    // The reset of this model is the PS's, not the console's: a burst goes on through BTNC
    ss_axi_ddr_model #( .BASE ( 32'h1080_0000 ), .BYTES ( 1 << 18 ), .RLAT ( 14 ), .RGAP ( 1 ),
                        .WLAT ( 8 ), .JITTER ( 6 ) ) sdram (
        .i_clk ( clk ), .i_rst_n ( ps_rst_n ),
        .i_araddr ( m_araddr ), .i_arid ( 6'd0 ), .i_arlen ( m_arlen ), .i_arsize ( 2'b11 ),
        .i_arburst ( 2'b01 ), .i_arvalid ( m_arvalid ), .o_arready ( m_arready ),
        .o_rdata ( m_rdata ), .o_rid ( ), .o_rresp ( m_rresp ), .o_rlast ( m_rlast ),
        .o_rvalid ( m_rvalid ), .i_rready ( m_rready ),
        .i_awaddr ( m_awaddr ), .i_awid ( 6'd0 ), .i_awlen ( 4'd0 ), .i_awsize ( 2'b11 ),
        .i_awburst ( 2'b01 ), .i_awvalid ( m_awvalid ), .o_awready ( m_awready ),
        .i_wdata ( m_wdata ), .i_wid ( 6'd0 ), .i_wstrb ( m_wstrb ), .i_wlast ( 1'b1 ),
        .i_wvalid ( m_wvalid ), .o_wready ( m_wready ),
        .o_bid ( ), .o_bresp ( m_bresp ), .o_bvalid ( m_bvalid ), .i_bready ( m_bready ));

    zedboard_sd_card_model card (
        .i_cs ( sd_cs ), .i_sclk ( sd_sclk ), .i_mosi ( sd_mosi ), .o_miso ( sd_miso ),
        .o_reads ( sd_reads ), .o_bad_adr ( sd_bad ), .o_writes ( sd_writes ));

    zedboard_axi_write_model wr (
        .i_clk ( clk ), .i_awaddr ( awaddr ), .i_awlen ( awlen ), .i_awvalid ( awvalid ),
        .o_awready ( awready ), .i_wdata ( wdata ), .i_wlast ( wlast ), .i_wvalid ( wvalid ),
        .o_wready ( wready ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ),
        .o_beat_we ( beat_we ), .o_beat_adr ( beat_adr ), .o_beat_dat ( beat_dat ),
        .o_faults ( wr_faults ), .o_bursts ( wr_bursts ));

    // The written beats into the read model's memory
    always @(posedge clk) if (beat_we)
        for (int i = 0; i < 8; i++) ddr.mem[int'(beat_adr - 32'h1000_0000) + i] = beat_dat[8*i +: 8];

    function automatic int load(string path, int at);
        int fd, n; logic [7:0] b;
        fd = $fopen(path, "rb");
        if (fd == 0) $fatal(1, "FAIL: cannot open %s", path);
        n = 0;
        while ($fread(b, fd) == 1) begin ddr.mem[at + n] = b; n++; end
        $fclose(fd);
        return n;
    endfunction

    //-----------------------------------------------------------------------------------
    // The console's picture, and VGA against it
    //-----------------------------------------------------------------------------------
    longint      cyc = 0, last_hs = -1, last_vs = -1;
    int          vframe = 0;            // VGA frames since the start or the last reset
    bit          pressed = 0;           // The reset button: the Mega Drive's raster starts again
    wire         checks = run && vframe >= 2 && !pressed;
    int          hs_bad = 0, vs_bad = 0, dot_bad = 0, dots = 0;
    logic [11:0] want [0:255][0:W-1];   // The console's lines, 4 bits a colour
    int          want_n [0:255];        // and their dots
    int          iy = 0, ix = 0;
    bit          ihs_q = 1, ivs_q = 1, hs_q = 1, vs_q = 1;
    int          y = -1, x = 0, sub = 0, div = 4;
    logic [11:0] pic [0:H-1][0:W-1];
    bit          seen [logic [11:0]];
    int          every = 0;             // +every=N: write every Nth frame's picture
    string       ppmdir = ".";          // +ppmdir=<dir>: where
    initial begin
        void'($value$plusargs("every=%d", every));
        void'($value$plusargs("ppmdir=%s", ppmdir));
    end

    int eep_wr = 0, eep_rd = 0;         // md's accesses to a serial EEPROM (md_cart)
    always @(posedge clk) begin : EEP
        if (u_core.u_md_cart.c_eep_hit && u_core.u_md_cart.i_wr) eep_wr++;
        if (u_core.u_md_cart.c_eep_hit && u_core.u_md_cart.i_rd && u_core.u_md_cart.o_dat_ready) eep_rd++;
    end : EEP
    bit comm_log = 0;
    int comm_n = 0;
    initial comm_log = $test$plusargs("comm");
    always @(posedge clk) if (comm_log && comm_n < 400) begin : COMM
        if (u_core.u_s32x.u_sys.c_m_sys && u_core.u_s32x.u_sys.i_m_adr[5:4] == 2'b10) begin
            $display("comm: frame %0d 68000 word %0d be %02b data %04h", vframe,
                     u_core.u_s32x.u_sys.i_m_adr[3:1], u_core.u_s32x.u_sys.i_m_be, u_core.u_s32x.u_sys.i_m_dat);
            comm_n++;
        end
        if (u_core.u_s32x.u_sys.c_s_sys && u_core.u_s32x.u_sys.i_s_adr[5:4] == 2'b10) begin
            $display("comm: frame %0d SH-2 %0d word %0d be %02b data %04h", vframe, u_core.u_s32x.u_sys.i_s_cpu,
                     u_core.u_s32x.u_sys.i_s_adr[3:1], u_core.u_s32x.u_sys.i_s_be, u_core.u_s32x.u_sys.i_s_dat);
            comm_n++;
        end
    end : COMM

    always @(posedge clk) begin : CONSOLE
        ihs_q <= u_core.w_hsync_n;
        ivs_q <= u_core.w_vsync_n;
        if (u_core.w_pix_ce && u_core.w_de && iy < 256 && ix < W) begin
            want[iy][ix] = {u_core.w_r[4:1], u_core.w_g[4:1], u_core.w_b[4:1]};
            ix++;
            want_n[iy] = ix;
        end
        if (ihs_q && !u_core.w_hsync_n) begin
            if (ix > 0) iy++;
            ix = 0;
        end
        if (ivs_q && !u_core.w_vsync_n) iy = 0;
    end

    always @(posedge clk) begin : VGA
        cyc++;
        hs_q <= vhs;
        vs_q <= vvs;
        if (hs_q && !vhs) begin
            if (last_hs >= 0 && checks && (cyc - last_hs) != 1710) begin
                hs_bad++; $display("hsync period %0d at frame %0d", cyc - last_hs, vframe);
            end
            last_hs = cyc;
            if (y >= 0) y++;
            x = 0; sub = 0;
        end
        if (vs_q && !vvs) begin
            if (last_vs >= 0 && checks && (cyc - last_vs) != 896040) begin
                vs_bad++; $display("vsync period %0d at frame %0d", cyc - last_vs, vframe);
            end
            last_vs = cyc;
            // +every=N +ppmdir=<dir>: the VGA picture of every Nth frame, for long game runs
            if (run && every > 0 && vframe > 2 && vframe % every == 0) begin : DUMP
                int fd; string fn;
                fn = $sformatf("%s/v%05d.ppm", ppmdir, vframe);
                fd = $fopen(fn, "wb");
                $fwrite(fd, "P6\n%0d %0d\n255\n", W, H);
                for (int yy = 0; yy < H; yy++) for (int xx = 0; xx < W; xx++)
                    $fwrite(fd, "%c%c%c", 17 * pic[yy][xx][11:8], 17 * pic[yy][xx][7:4], 17 * pic[yy][xx][3:0]);
                $fclose(fd);
                $display("frame %0d: %s; SH-2 PCs %08h %08h; %0d dots differ from the console's", vframe, fn,
                         u_core.w_pc[0], u_core.w_pc[1], dot_bad);
                $fflush();
            end
            if (run) vframe++;
            y = -1;
        end
        // Picture lines: the first with de after vsync is line 0
        if (u_core.u_scanlines.o_de && checks) begin
            if (y < 0) y = 0;
            if (x == 0 && sub == 0) div = (want_n[y >> 1] > 256) ? 4 : 5;
            if (sub == 0 && y < H && x < W) begin
                pic[y][x] = {vr, vg, vb};
                dots++;
                if ({vr, vg, vb} != want[y >> 1][x]) begin
                    if (dot_bad < 5) $display("frame %0d line %0d dot %0d: VGA %03h, console %03h",
                                              vframe, y, x, {vr, vg, vb}, want[y >> 1][x]);
                    dot_bad++;
                end
                x++;
            end
            sub = (sub == div - 1) ? 0 : sub + 1;
        end
    end

    // Sound range, and the SH-2s' progress in the SDRAM (06xx_xxxx)
    int          snd_min = 0, snd_max = 0;
    longint      ran [2] = '{0, 0};
    always @(posedge clk) if (run && vframe >= 2) begin
        if (snd_l < snd_min) snd_min = snd_l;
        if (snd_l > snd_max) snd_max = snd_l;
        for (int c = 0; c < 2; c++)
            if (u_core.u_s32x.o_sh2_retire[c] && u_core.w_pc[c][31:24] == 8'h06) ran[c]++;
    end

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    task automatic wait_run(string what);
        int n = 0;
        while (!run) begin
            @(posedge clk);
            if (++n == 4000000) $fatal(1, "FAIL: the console never started %s (LEDs %08b)", what, led);
        end
        $display("running at clock %0d %s (%0d SD blocks read, %0d bursts written)", cyc, what, sd_reads, wr_bursts);
    endtask

    task automatic restart_counts();
        vframe = 0; snd_min = 0; snd_max = 0; ran = '{0, 0};
    endtask

    // The save: md_cart's RAM against the card's save blocks
    logic [15:0] save_want [int];
    int          save_words;
    task automatic save_card_check(string what, int n_saves);
        int bad = 0;
        longint b0 = longint'(u_core.u_save.r_blk0);
        for (int w = 0; w < save_words; w++) begin
            longint a = b0 * 512 + 2 * w;
            if (card.img[a] != save_want[w][15:8] || card.img[a + 1] != save_want[w][7:0]) bad++;
        end
        $display("save, %s: %0d of %0d words wrong on the card (blocks from %0d), %0d saves, %0d blocks written, error %0b",
                 what, bad, save_words, b0, u_core.w_save_count, sd_writes, u_core.w_save_err);
        if (bad != 0 || u_core.w_save_err || u_core.w_save_count != 8'(n_saves) ||
            sd_writes != n_saves * int'(u_core.w_save_nblk))
            $fatal(1, "FAIL: the save on the card, %s", what);
    endtask
    task automatic save_ram_check(string what);
        int bad = 0;
        for (int w = 0; w < save_words; w++) if (u_core.u_md_cart.u_ram.mem[w] != save_want[w]) bad++;
        $display("save, %s: %0d of %0d words wrong in md_cart's RAM", what, bad, save_words);
        if (bad != 0) $fatal(1, "FAIL: the save in the RAM, %s", what);
    endtask
    task automatic save_change();
        for (int w = 0; w < save_words; w++) begin
            save_want[w] = 16'($urandom);
            u_core.u_md_cart.u_ram.mem[w] = save_want[w];
        end
        force u_core.w_bat_dirty = 1'b1;          // As md_cart's after a write from md
        repeat (4) @(posedge clk);
        release u_core.w_bat_dirty;
    endtask
    task automatic save_test(string path);
        int fd, n; logic [7:0] b; logic [7:0] bytes [$];
        fd = $fopen(path, "rb");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        while ($fread(b, fd) == 1) bytes.push_back(b);
        $fclose(fd);
        n = bytes.size();
        save_words = (n + 1) / 2;
        for (int w = 0; w < save_words; w++) save_want[w] = {bytes[2 * w], (2 * w + 1 < n) ? bytes[2 * w + 1] : 8'h00};
        $display("save: %0d bytes, region of %0d blocks", n, u_core.w_save_nblk);
        if (u_core.w_save_nblk != 8'((n + 511) / 512)) $fatal(1, "FAIL: the save region");
        save_ram_check("after the load");
        if (sd_writes != 0) $fatal(1, "FAIL: the card written at load");
        save_change();
        for (int i = 0; i < 20000000 && u_core.w_save_count == 0; i++) @(posedge clk);
        save_card_check("once quiet", 1);
        save_change();
        repeat (100) @(posedge clk);
        rst_n = 0;                                // BTNC at once: saved before the card is read
        repeat (1000) @(posedge clk);
        rst_n = 1;
        if (u_core.w_ld_rst_n) $fatal(1, "FAIL: the loader did not wait for the save");
        wait (u_core.w_save_count == 8'd2);
        for (int w = 0; w < save_words; w++) u_core.u_md_cart.u_ram.mem[w] = 16'h0000;
        wait_run("after BTNC with a save");
        save_card_check("BTNC", 2);
        save_ram_check("read back after BTNC");
        restart_counts();
    endtask

    initial begin
        string rom_path, desc_path, ppm, save_path;
        int frames, fd, colours, btnc_at, button_at;
        bit use_sd;
        logic [63:0] m0, m1, m2, m3;
        frames = 20; btnc_at = -1; button_at = -1;
        void'($value$plusargs("frames=%d", frames));
        void'($value$plusargs("btnc=%d", btnc_at));
        void'($value$plusargs("button=%d", button_at));
        void'($value$plusargs("sw=%h", sw));
        void'($value$plusargs("btn=%h", btn));
        use_sd = $test$plusargs("SD=");
        for (int i = 0; i < (1 << 18); i++) sdram.mem[i] = 8'($urandom);
        if (!use_sd) begin
            if (!$value$plusargs("ROM=%s", rom_path)) $fatal(1, "usage: +ROM=<rom.bin> [+DESC=<desc.bin>] or +SD=<img>");
            $display("ROM: %0d bytes", load(rom_path, 0));
            if ($value$plusargs("DESC=%s", desc_path)) void'(load(desc_path, 4 << 20));
        end

        repeat (20) @(posedge clk);
        rst_n = 1;
        repeat (200) @(posedge clk);
        if (arvalid || m_arvalid || m_awvalid || awvalid) $fatal(1, "FAIL: a request before the PS released the PL");
        ps_rst_n = 1;

        if ($test$plusargs("nodesc")) begin
            // The SD loader looks for a card first (with BUG-100's 520 flush bytes about
            // 750,000 clocks), then the descriptor is read: wait for no_rom
            for (int i = 0; i < 5000000 && !no_rom; i++) @(posedge clk);
            repeat (1000) @(posedge clk);
            if (!no_rom || run || !led[5]) $fatal(1, "FAIL: no descriptor, but no_rom %0b run %0b LEDs %08b", no_rom, run, led);
            $display("PASS: no descriptor: the console held in reset, LEDs %08b", led);
            $finish;
        end

        wait_run("at power-on");
        if (use_sd && (!sd_loaded || wr_faults != 0)) $fatal(1, "FAIL: SD load: loaded %0b, %0d write faults", sd_loaded, wr_faults);
        if (use_sd && $value$plusargs("ROM=%s", rom_path)) begin : COPY_CHECK
            int fd2, k, bad; logic [7:0] b2;
            fd2 = $fopen(rom_path, "rb"); k = 0; bad = 0;
            while ($fread(b2, fd2) == 1) begin if (ddr.mem[k] != b2) bad++; k++; end
            $fclose(fd2);
            if (bad != 0) $fatal(1, "FAIL: %0d of %0d ROM bytes wrong in the DDR", bad, k);
            $display("SD: the ROM's %0d bytes are in the DDR", k);
        end
        if (use_sd && $value$plusargs("SAVE=%s", save_path)) save_test(save_path);

        if (btnc_at >= 0) begin
            wait (vframe == btnc_at);
            // In the middle of a burst on the SDRAM's port
            do @(posedge clk); while (!(m_rvalid && m_rready && !m_rlast));
            rst_n = 0;
            repeat (1000) @(posedge clk);
            if (run) $fatal(1, "FAIL: the console runs with BTNC held");
            rst_n = 1;
            wait_run("after BTNC");
            restart_counts();
        end
        if (button_at >= 0) begin
            wait (vframe == button_at);
            if (!u_core.w_aden || ran[0] < 1000 || ran[1] < 1000)
                $fatal(1, "FAIL: before the button: ADEN %0b, the SH-2s ran %0d and %0d", u_core.w_aden, ran[0], ran[1]);
            pressed = 1; sw[5] = 1; btn[0] = 1;
            repeat (700000) @(posedge clk);
            if (u_core.u_s32x.r_md_rst_n || !run) $fatal(1, "FAIL: the button did not hold the Mega Drive in reset");
            btn[0] = 0;
            repeat (600000) @(posedge clk);
            if (!u_core.u_s32x.r_md_rst_n || !u_core.w_aden) $fatal(1, "FAIL: the button did not let go, or ADEN was lost");
            sw[5] = 0; pressed = 0;
            $display("reset button pressed and let go at clock %0d", cyc);
            restart_counts();
        end

        wait (vframe == frames);
        mon_sel = 0; repeat (10) @(posedge clk); m0 = mon;
        mon_sel = 1; repeat (10) @(posedge clk); m1 = mon;
        mon_sel = 2; repeat (10) @(posedge clk); m2 = mon;
        mon_sel = 3; repeat (10) @(posedge clk); m3 = mon;
        $display("FIFO: %0d words pushed, %0d refused, %0d popped, %0d empty reads; OR pushed %04h, OR read %04h, last %04h %04h",
                 m2[63:48], m2[47:32], m2[31:16], m2[15:0], m3[63:48], m3[47:32], m3[31:16], m3[15:0]);
        if (m2 != u_core.w_dbg[127:64] || m3 != u_core.w_dbg[63:0]) $fatal(1, "FAIL: monitor pages 2 and 3");
        for (int yy = 0; yy < H; yy++) for (int xx = 0; xx < W; xx++) seen[pic[yy][xx]] = 1;
        colours = seen.num();
        if ($value$plusargs("ppm=%s", ppm)) begin
            fd = $fopen(ppm, "wb");
            $fwrite(fd, "P6\n%0d %0d\n255\n", W, H);
            for (int yy = 0; yy < H; yy++) for (int xx = 0; xx < W; xx++)
                $fwrite(fd, "%c%c%c", 17 * pic[yy][xx][11:8], 17 * pic[yy][xx][7:4], 17 * pic[yy][xx][3:0]);
            $fclose(fd);
        end
        $display("VGA: %0d dots compared, %0d wrong; %0d hsync and %0d vsync periods wrong; %0d colours",
                 dots, dot_bad, hs_bad, vs_bad, colours);
        if (u_core.u_md_cart.c_eep_on)
            $display("EEPROM: %0d writes and %0d read clocks from md, dirty %0b", eep_wr, eep_rd, u_core.u_md_cart.o_bat_dirty);
        $display("SH-2s: %0d and %0d instructions from the SDRAM; sound: left %0d..%0d", ran[0], ran[1], snd_min, snd_max);
        $display("DDR: %0d line reads, %0d faults; SDRAM: %0d reads, %0d writes, %0d faults; LEDs %08b; mon %016h %016h",
                 ddr_reads, ddr_errors, sdram.n_reads, sdram.n_writes, sdram.n_bad + sdram.n_proto, led, m0, m1);
        if (halted) $fatal(1, "FAIL: the 68000 halted");
        if (!u_core.w_aden) $fatal(1, "FAIL: the 32X is off");
        if (ran[0] < 1000 || ran[1] < 1000) $fatal(1, "FAIL: an SH-2 does not run the demo");
        if (hs_bad != 0 || vs_bad != 0) $fatal(1, "FAIL: sync periods");
        if (dots == 0 || dot_bad != 0) $fatal(1, "FAIL: the VGA picture is not the console's");
        if (colours < 32) $fatal(1, "FAIL: %0d colours", colours);
        if (snd_max - snd_min < 1024) $fatal(1, "FAIL: no music");
        if (ddr_errors != 0 || sdram.n_bad + sdram.n_proto != 0) $fatal(1, "FAIL: AXI faults");
        if (sw[6:5] == 2'b00 && (!led[1] || led[5] || led[4])) $fatal(1, "FAIL: LEDs %08b", led);
        if (m0[63:56] != 8'h06 && m0[63:56] != 8'h00 && m0[63:56] != 8'h20 && m0[63:56] != 8'h02) $fatal(1, "FAIL: mon's PCs");
        // {aden, halted, errors, no_rom, codec, run}
        if (m1[31:16] == 0 || m1[8:2] != 7'b1000000 || !m1[0] || m1[9] != use_sd) $fatal(1, "FAIL: mon's status");
        $display("PASS");
        $finish;
    end

endmodule
`default_nettype wire
