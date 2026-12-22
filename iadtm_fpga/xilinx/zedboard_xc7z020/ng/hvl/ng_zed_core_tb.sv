// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// ng_zed_core with a model of the PS DDR behind S_AXI_HP0 (ng_axi_ddr_model: WRAP and
// INCR bursts, several in flight, 16-32 fast clocks to the first beat unless +lat_min /
// +lat_max), loaded with the files ng_cart_image.py makes, as xsdb would write them.
//
//   +DIR=<dir>      c.bin p.bin v.bin s.bin m.bin bios.bin desc.bin (desc.bin optional),
//                   preloaded as xsdb would write them
//   +SD=<card.img>  instead: an SD card image (tag NG) the loader must copy into the DDR
//   +frames=N       VGA frames to run after ng starts (default 7)
//   +ppm=<file>     the last frame's picture (320 x 448, one pixel per 7 fast clocks)
//   +right=N        hold BTNR from VGA frame N on
//   +sw=HH +btn=H  the switches and {BTNU, BTND, BTNL, BTNR} from the start (hex): +sw=40 is
//                   the scanlines, and +btn=8 then darkens them
//   +nodesc         expect no descriptor: LD5 on and ng held in reset
//   +btnc           with +SD: press BTNC two frames after ng starts; ng must stop, the card
//                   be read again and ng run again (then the stress checks only)
//   +banks          the cartridge is sw/ng_zed_banks.s's (make banks_check): the last frame
//                   must show each map row in its S ROM bank's colour; no motion or tone
//   +old_s          with +banks: lay the image out as tools before 2026-12-19 did (the first
//                   128 KB of the S ROM at +0x0600_0000, the flag clear): one bank everywhere
//   +any_motion     only require the bars to move (for a game ROM: no shift checks)
//   +stress         only count late rows (and check timing, AXI and the 68000): for the
//                   core's Gate 6 program over random tiles, which misses nearly every row
//
// Checks: ng starts and its 68000 does not halt; no sprite line and no fix row late (the
// DDR latency budget); VGA horizontal sync every 3,072 fast clocks and vertical every
// 1,622,016; at least four colours; row 200 moves one pixel a frame, to the left (to the
// right from +right's frame on); the sound spans at least 1,024; no AXI fault.
//---------------------------------------------------------------------------------------
module ng_zed_core_tb;

    localparam int W = 320, H = 448;
    localparam longint BASE = 64'h1000_0000;

    logic fclk = 0, clk = 0, clk_100 = 0;
    always #5.1724 fclk = !fclk;
    // The master clock: a quarter of the fast clock, its edges 1 ns before a fast edge
    // (so the simulator never orders two clocks' edges at the same time)
    int   fdiv = 0;
    always @(posedge fclk) begin fdiv <= (fdiv + 1) % 2; if (fdiv == 1) clk <= #9.3448 !clk; end
    always #5 clk_100 = !clk_100;

    logic        rst_n = 0, frst_n = 0;
    logic [3:0]  btn = '0;
    logic [7:0]  sw  = '0;
    wire  [7:0]  led;
    wire  [3:0]  vr, vg, vb;
    wire         vhs, vvs, vde, run, no_rom, frame, halted, spr_late, fix_late;
    wire signed [15:0] snd_l, snd_r;

    wire  [31:0] araddr;
    wire  [3:0]  arlen;
    wire  [1:0]  arburst;
    wire         arvalid, arready, rready, rvalid, rlast;
    wire  [63:0] rdata;
    wire  [1:0]  rresp;
    int          ddr_errors, ddr_bursts;

    tri1 usb1_dp, usb1_dn, usb2_dp, usb2_dn;
    wire sd_cs, sd_sclk, sd_mosi, sd_miso, sd_loaded;
    int  sd_reads, sd_bad;
    wire [31:0] awaddr; wire [3:0] awlen; wire [63:0] wdata;
    wire awvalid, awready, wvalid, wready, wlast, bvalid, bready, beat_we;
    wire [1:0] bresp; wire [31:0] beat_adr; wire [63:0] beat_dat;
    int  wr_faults, wr_bursts;
    tri1 scl, sda;
    wire scl_oen, sda_oen, bclk, lrclk, sdata;

    ng_zed_core u_core (
        .i_clk ( clk ), .i_fclk ( fclk ), .i_clk_100 ( clk_100 ), .i_locked ( 1'b1 ),
        .i_rst_n ( rst_n ), .i_frst_n ( frst_n ),
        .i_btn ( btn ), .i_sw ( sw ), .o_led ( led ),
        .o_vga_r ( vr ), .o_vga_g ( vg ), .o_vga_b ( vb ), .o_vga_hs ( vhs ), .o_vga_vs ( vvs ),
        .o_ac_bclk ( bclk ), .o_ac_lrclk ( lrclk ), .o_ac_sdata ( sdata ),
        .o_ac_scl_oen ( scl_oen ), .i_ac_scl ( scl ), .o_ac_sda_oen ( sda_oen ), .i_ac_sda ( sda ),
        .io_usb1_dp ( usb1_dp ), .io_usb1_dn ( usb1_dn ), .io_usb2_dp ( usb2_dp ), .io_usb2_dn ( usb2_dn ),
        .o_araddr ( araddr ), .o_arlen ( arlen ), .o_arburst ( arburst ), .o_arvalid ( arvalid ),
        .i_arready ( arready ), .i_rdata ( rdata ), .i_rresp ( rresp ), .i_rlast ( rlast ),
        .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awlen ( awlen ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wlast ( wlast ), .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ),
        .o_sd_cs ( sd_cs ), .o_sd_sclk ( sd_sclk ), .o_sd_mosi ( sd_mosi ), .i_sd_miso ( sd_miso ),
        .o_sd_loaded ( sd_loaded ),
        .o_run ( run ), .o_no_rom ( no_rom ), .o_frame ( frame ), .o_vga_de ( vde ),
        .o_spr_late ( spr_late ), .o_fix_late ( fix_late ),
        .o_snd_l ( snd_l ), .o_snd_r ( snd_r ), .o_halted ( halted ));

    ng_axi_ddr_model ddr (
        .i_clk ( fclk ), .i_araddr ( araddr ), .i_arlen ( arlen ), .i_arburst ( arburst ),
        .i_arvalid ( arvalid ), .o_arready ( arready ), .o_rdata ( rdata ), .o_rresp ( rresp ),
        .o_rlast ( rlast ), .o_rvalid ( rvalid ), .i_rready ( rready ),
        .o_errors ( ddr_errors ), .o_bursts ( ddr_bursts ));

    zedboard_sd_card_model card (
        .i_cs ( sd_cs ), .i_sclk ( sd_sclk ), .i_mosi ( sd_mosi ), .o_miso ( sd_miso ),
        .o_reads ( sd_reads ), .o_bad_adr ( sd_bad ));

    zedboard_axi_write_model wr (
        .i_clk ( fclk ), .i_awaddr ( awaddr ), .i_awlen ( awlen ), .i_awvalid ( awvalid ),
        .o_awready ( awready ), .i_wdata ( wdata ), .i_wlast ( wlast ), .i_wvalid ( wvalid ),
        .o_wready ( wready ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ),
        .o_beat_we ( beat_we ), .o_beat_adr ( beat_adr ), .o_beat_dat ( beat_dat ),
        .o_faults ( wr_faults ), .o_bursts ( wr_bursts ));

    always @(posedge fclk) if (beat_we)
        for (int i = 0; i < 8; i++) ddr.poke(longint'(beat_adr) + i, beat_dat[8*i +: 8]);

    function automatic int load(string path, longint at, bit optional = 0);
        int fd, n; logic [7:0] b;
        fd = $fopen(path, "rb");
        if (fd == 0) begin
            if (!optional) $fatal(1, "FAIL: cannot open %s", path);
            return 0;
        end
        n = 0;
        while ($fread(b, fd) == 1) begin ddr.poke(at + n, b); n++; end
        $fclose(fd);
        return n;
    endfunction

    //-----------------------------------------------------------------------------------
    // VGA timing and capture (fast clock)
    //-----------------------------------------------------------------------------------
    logic        hs_q = 1, vs_q = 1, de_q = 0;
    longint      cyc = 0, last_hs = -1, last_vs = -1;
    int          hs_bad = 0, vs_bad = 0;
    int          vframe = 0, y = -1, x = 0, sub = 0;
    logic [11:0] pic [0:H-1][0:W-1];
    logic [11:0] row_prev [0:W-1], row_cur [0:W-1], row_2nd [0:W-1];   // VGA rows 200 and 201
    int          right_at = -1;
    bit          right_on = 0, any_motion = 0;
    int          shift_bad = 0, shift_ok = 0, moved = 0;

    function automatic int best_shift();
        int best, best_err, err;
        best = 99; best_err = W;
        for (int s = -3; s <= 3; s++) begin
            err = 0;
            for (int i = 8; i < W - 8; i++) if (row_cur[i] != row_prev[i - s]) err++;
            if (err < best_err) begin best_err = err; best = s; end
        end
        return (best_err < 8) ? best : 99;
    endfunction

    always @(posedge fclk) begin
        cyc++;
        hs_q <= vhs; vs_q <= vvs; de_q <= vde;
        if (hs_q && !vhs) begin
            if (last_hs >= 0 && vframe >= 1 && (cyc - last_hs) != 3072) begin
                hs_bad++; $display("hsync period %0d at frame %0d", cyc - last_hs, vframe);
            end
            last_hs <= cyc;
            if (y >= 0) y++;
            x = 0; sub = 0;
        end
        if (vs_q && !vvs) begin
            if (last_vs >= 0 && run && vframe > 1 && (cyc - last_vs) != 1622016) begin
                vs_bad++; $display("vsync period %0d", cyc - last_vs);
            end
            last_vs <= cyc;
            if (run) vframe++;
            y = -1;
        end
        if (vde) begin
            if (y < 0) y = 0;
            if (sub == 0 && y < H && x < W) begin
                pic[y][x] = {vr, vg, vb};
                if (y == 200) row_cur[x] = {vr, vg, vb};
                if (y == 201) row_2nd[x] = {vr, vg, vb};
                x++;
            end
            sub = (sub == 6) ? 0 : sub + 1;
        end
    end

    // With SW6 up one copy of ng's line 100 (VGA rows 200, 201) is darkened, which copy
    // changing every frame (ALTERNATE): the brighter of the two, a colour at a time, is
    // the line as ng drew it.
    function automatic logic [11:0] brighter(logic [11:0] a, logic [11:0] b);
        for (int c = 0; c < 12; c += 4) brighter[c +: 4] = (a[c +: 4] > b[c +: 4]) ? a[c +: 4] : b[c +: 4];
    endfunction

    always @(posedge fclk) if (vs_q && !vvs && run && vframe >= 3) begin
        int s;
        if (sw[6]) for (int i = 0; i < W; i++) row_cur[i] = brighter(row_cur[i], row_2nd[i]);
        s = (vframe >= 4) ? best_shift() : 0;
        if (vframe >= 4 && s != 0) moved++;
        if (right_at >= 0 && vframe > right_at + 2) right_on = 1;
        if (!any_motion && vframe >= 4 && !(right_at >= 0 && vframe >= right_at && vframe <= right_at + 2)) begin
            if (s == (right_on ? 1 : -1)) shift_ok++;
            else begin shift_bad++; $display("frame %0d: row 200 moved %0d", vframe, s); end
        end
        row_prev = row_cur;
    end
    always @(posedge clk) if (right_at >= 0 && vframe >= right_at) btn[0] <= 1'b1;

    int snd_min = 0, snd_max = 0, n_spr_late = 0, n_fix_late = 0, n_crom = 0, n_fix = 0;
    always @(posedge clk) begin
        if (u_core.w_crom_req) n_crom++;
        if (u_core.w_fix_req) n_fix++;
    end
    always @(posedge clk) if (run) begin
        if (snd_l < snd_min) snd_min = snd_l;
        if (snd_l > snd_max) snd_max = snd_l;
        if (spr_late) n_spr_late++;
        if (fix_late) n_fix_late++;
    end

    // sw/ng_zed_banks.s's picture: the S ROM bank of each map row, from the list it writes
    // (see there), and each bank's colour on the 4-bit outputs
    function automatic int row_bank(input int r);
        case (r) inside
            [2:4]:   return 3;                  // Entry 0 sets 0, entry 1 nothing
            [5:6]:   return 2;                  // Entry 2 sets 1
            [7:8]:   return 1;                  // Entry 3 sets 2
            [9:15]:  return 0;                  // Entry 4 sets 3, entries 5-9 nothing
            [16:18]: return 2;                  // Entry 10 sets 1; 11's first word is $0201
            default: return 1;                  // Entry 12 sets 2; the rest nothing
        endcase
    endfunction
    function automatic logic [11:0] bank_colour(input int b);
        case (b)
            0:       return 12'hF00;
            1:       return 12'h0F0;
            2:       return 12'h00F;
            default: return 12'hFF0;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin
        string dir, ppm;
        int frames, fd, colours;
        bit nodesc, use_sd, banks, old_s;
        bit seen [logic [11:0]];
        frames = 7;
        void'($value$plusargs("frames=%d", frames));
        void'($value$plusargs("right=%d", right_at));
        void'($value$plusargs("sw=%h", sw));
        void'($value$plusargs("btn=%h", btn));
        any_motion = $test$plusargs("any_motion");
        nodesc = $test$plusargs("nodesc");
        use_sd = $test$plusargs("SD=");
        if (!use_sd && !$value$plusargs("DIR=%s", dir)) $fatal(1, "usage: +DIR=<cartridge files> or +SD=<img>");
        if (!use_sd) $display("C %0d, P %0d, V %0d, S %0d, M %0d, BIOS %0d bytes",
            load({dir, "/c.bin"}, BASE), load({dir, "/p.bin"}, BASE + 64'h0400_0000),
            load({dir, "/v.bin"}, BASE + 64'h0500_0000), load({dir, "/s.bin"}, BASE + 64'h0630_0000),
            load({dir, "/m.bin"}, BASE + 64'h0602_0000), load({dir, "/bios.bin"}, BASE + 64'h0610_0000));
        if (!nodesc && !use_sd) void'(load({dir, "/desc.bin"}, BASE + 64'h0620_0000));
        banks = $test$plusargs("banks");
        old_s = $test$plusargs("old_s");
        if (old_s) begin
            for (int i = 0; i < 1 << 17; i++) ddr.poke(BASE + 64'h0600_0000 + i, ddr.mem[BASE + 64'h0630_0000 + i]);
            for (int i = 0; i < 1 << 19; i++) ddr.poke(BASE + 64'h0630_0000 + i, 8'h00);
            ddr.poke(BASE + 64'h0620_0000 + 26, 8'h0F);         // 4,096 tiles
            ddr.poke(BASE + 64'h0620_0000 + 30, 8'h00);         // Flag 8
        end

        repeat (40) @(posedge fclk);
        frst_n = 1;
        repeat (10) @(posedge clk);
        rst_n = 1;

        if (nodesc) begin
            repeat (1000000) @(posedge clk);
            if (!no_rom || run || !led[5]) $fatal(1, "FAIL: no descriptor, but no_rom %0b run %0b LEDs %08b", no_rom, run, led);
            $display("PASS: no descriptor: ng held in reset, LEDs %08b", led);
            $finish;
        end

        fork
            begin wait (run); end
            begin repeat (40000000) @(posedge clk); $fatal(1, "FAIL: ng never started (LEDs %08b)", led); end
        join_any
        disable fork;
        $display("ng running at fast clock %0d (system ROM copied; %0d SD blocks read, %0d bursts written)",
                 cyc, sd_reads, wr_bursts);
        if (use_sd && (!sd_loaded || wr_faults != 0)) $fatal(1, "FAIL: SD load: loaded %0b, %0d write faults", sd_loaded, wr_faults);

        if ($test$plusargs("btnc")) begin : BTNC
            int first;
            first = sd_reads;
            wait (vframe == 2);
            repeat (3) @(posedge fclk);                         // Mid-frame, ROM traffic on
            rst_n = 0;
            repeat (100) @(posedge clk);
            if (run) $fatal(1, "FAIL: ng still running in reset");
            rst_n = 1;
            fork
                begin wait (run); end
                begin repeat (40000000) @(posedge clk); $fatal(1, "FAIL: ng did not start again"); end
            join_any
            disable fork;
            if (sd_reads < 2 * first - 2) $fatal(1, "FAIL: the card was not read again (%0d, then %0d blocks)", first, sd_reads);
            $display("BTNC: the card read again (%0d blocks in all), ng running again", sd_reads);
            // ng's video restarts with it: the doubler's line count resynchronises during the
            // first frame, so the checks start from the second
            vframe = 0;
            wait (vframe == 2);
            hs_bad = 0; vs_bad = 0;
            frames = 5;
        end
        wait (vframe == frames);
        if (halted) $fatal(1, "FAIL: the 68000 halted");
        if (hs_bad || vs_bad) $fatal(1, "FAIL: %0d hsync and %0d vsync periods wrong", hs_bad, vs_bad);
        colours = 0;
        for (int yy = 0; yy < H; yy++) for (int xx = 0; xx < W; xx++)
            if (!seen.exists(pic[yy][xx])) begin seen[pic[yy][xx]] = 1; colours++; end
        if ($value$plusargs("ppm=%s", ppm)) begin
            fd = $fopen(ppm, "wb");
            $fwrite(fd, "P6\n%0d %0d\n255\n", W, H);
            for (int yy = 0; yy < H; yy++) for (int xx = 0; xx < W; xx++)
                $fwrite(fd, "%c%c%c", 17 * pic[yy][xx][11:8], 17 * pic[yy][xx][7:4], 17 * pic[yy][xx][3:0]);
            $fclose(fd);
        end
        $display("VGA: hsync 3072, vsync 1622016 fast clocks; %0d colours; row 200 as expected in %0d frames, not in %0d",
                 colours, shift_ok, shift_bad);
        $display("Requests: %0d C ROM rows, %0d S ROM rows", n_crom, n_fix);
        $display("Late: %0d sprite lines, %0d fix rows; sound left %0d..%0d; DDR: %0d bursts, %0d faults; LEDs %08b",
                 n_spr_late, n_fix_late, snd_min, snd_max, ddr_bursts, ddr_errors, led);
        if (n_spr_late || n_fix_late) $fatal(1, "FAIL: ROM data late");
        if (banks) begin : BANKS
            int bad;
            bad = 0;
            for (int yy = 0; yy < H; yy++) for (int xx = 0; xx < W; xx++)
                if (pic[yy][xx] != bank_colour(old_s ? 0 : row_bank(yy / 16 + 2))) begin
                    if (bad < 8) $display("pixel (%0d, %0d), map row %0d: %03h, want %03h", xx, yy, yy / 16 + 2,
                                          pic[yy][xx], bank_colour(old_s ? 0 : row_bank(yy / 16 + 2)));
                    bad++;
                end
            if (bad != 0) $fatal(1, "FAIL: %0d pixels not in their row's S ROM bank", bad);
            if (ddr_errors != 0) $fatal(1, "FAIL: AXI faults");
            if (old_s) $display("PASS (banks, old S ROM layout)"); else $display("PASS (banks)");
        end
        else if ($test$plusargs("stress") || $test$plusargs("btnc")) begin
            if (ddr_errors != 0) $fatal(1, "FAIL: AXI faults");
            $display("PASS (stress)");
        end
        else begin
        if (colours < 4) $fatal(1, "FAIL: %0d colours", colours);
        if (any_motion ? (moved == 0) : (shift_bad != 0 || shift_ok == 0)) $fatal(1, "FAIL: the picture did not move as expected");
        if (!any_motion && snd_max - snd_min < 1024) $fatal(1, "FAIL: no tone");
        if (ddr_errors != 0) $fatal(1, "FAIL: AXI faults");
        if (sw[6:5] == 2'b00 && (!led[1] || led[5] || led[4])) $fatal(1, "FAIL: LEDs %08b", led);
        $display("PASS");
        end
        $finish;
    end

endmodule
`default_nettype wire
