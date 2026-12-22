// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// md_zed_core with a model of the PS DDR behind S_AXI_HP0 (../snes/hvl/axi3_ddr_model.sv,
// random handshakes and a 6-24 clock read latency), the cartridge files preloaded into it
// as xsdb would write them.
//
//   +ROM=<rom.bin> +DESC=<desc.bin>   the files md_cart_image.py makes (DESC optional),
//                    preloaded as xsdb would write them
//   +SD=<card.img>   instead: an SD card image (sw/zedboard_sd_image.py, tag MD) that the
//                    loader must copy into the DDR (+ROM may still name the ROM, to check
//                    the copy)
//   +frames=N        VGA frames to run after md starts (default 6)
//   +ppm=<file>      the last frame's picture (320 x 448, one pixel per 4 clocks)
//   +right=N         hold BTNR from VGA frame N on
//   +nodesc          expect no descriptor: LD5 on and md held in reset
//   +swat=N +sw=H +btn=H  from VGA frame N on, set the switches to H and the buttons
//                    to H (hex; SW1/2/0/7 are B/C/A/Start, BTNU/BTND Up/Down)
//   +psglog          print every PSG write with pad 1's buttons (the demo's tone follows
//                    A/B/C/Start)
//
// Checks: md starts and its 68000 does not halt; VGA horizontal sync every 1,710 clocks
// and vertical every 896,040; the picture has at least four colours; row 200 moves one
// pixel a frame, to the left (to the right from +right's frame on); the sound's left
// channel spans at least 1,024 (the PSG tone); no AXI protocol fault.
//---------------------------------------------------------------------------------------
module md_zed_core_tb;

    localparam int    MEM_BYTES = (4 << 20) + 4096;
    localparam int    W = 320, H = 448;

    logic clk = 0, clk_codec = 0, clk_100 = 0;
    always #9.312 clk = !clk;
    always @(posedge clk) clk_codec <= !clk_codec;
    always #5 clk_100 = !clk_100;

    logic        rst_n = 0;
    logic [3:0]  btn = '0;
    logic [7:0]  sw  = '0;
    wire  [7:0]  led;
    wire  [3:0]  vr, vg, vb;
    wire         vhs, vvs, run, no_rom, frame, halted;
    wire signed [15:0] snd_l, snd_r;

    wire  [31:0] araddr;
    wire  [3:0]  arlen;
    wire         arvalid, arready, rready, rvalid, rlast;
    wire  [63:0] rdata;
    wire  [1:0]  rresp;
    int          ddr_errors, ddr_reads, ddr_writes;

    tri1 usb1_dp, usb1_dn, usb2_dp, usb2_dn;
    wire sd_cs, sd_sclk, sd_mosi, sd_miso, sd_loaded;
    int  sd_reads, sd_bad;
    wire [31:0] awaddr; wire [3:0] awlen; wire [63:0] wdata;
    wire awvalid, awready, wvalid, wready, wlast, bvalid, bready, beat_we;
    wire [1:0] bresp; wire [31:0] beat_adr; wire [63:0] beat_dat;
    int  wr_faults, wr_bursts;
    tri1 scl, sda;
    wire scl_oen, sda_oen, bclk, lrclk, sdata;

    md_zed_core #( .TIMEOUT ( 4096 ) ) u_core (
        .i_clk ( clk ), .i_clk_codec ( clk_codec ), .i_clk_100 ( clk_100 ),
        .i_locked ( 1'b1 ), .i_rst_n ( rst_n ), .i_ps_rst_n ( 1'b1 ),
        .i_btn ( btn ), .i_sw ( sw ), .o_led ( led ),
        .o_vga_r ( vr ), .o_vga_g ( vg ), .o_vga_b ( vb ), .o_vga_hs ( vhs ), .o_vga_vs ( vvs ),
        .o_ac_bclk ( bclk ), .o_ac_lrclk ( lrclk ), .o_ac_sdata ( sdata ),
        .o_ac_scl_oen ( scl_oen ), .i_ac_scl ( scl ), .o_ac_sda_oen ( sda_oen ), .i_ac_sda ( sda ),
        .io_usb1_dp ( usb1_dp ), .io_usb1_dn ( usb1_dn ), .io_usb2_dp ( usb2_dp ), .io_usb2_dn ( usb2_dn ),
        .o_araddr ( araddr ), .o_arvalid ( arvalid ), .i_arready ( arready ), .o_arlen ( arlen ),
        .i_rdata ( rdata ), .i_rresp ( rresp ), .i_rlast ( rlast ), .i_rvalid ( rvalid ),
        .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awlen ( awlen ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wlast ( wlast ), .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ),
        .o_sd_cs ( sd_cs ), .o_sd_sclk ( sd_sclk ), .o_sd_mosi ( sd_mosi ), .i_sd_miso ( sd_miso ),
        .o_sd_loaded ( sd_loaded ),
        .o_run ( run ), .o_no_rom ( no_rom ), .o_frame ( frame ),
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

    zedboard_sd_card_model card (
        .i_cs ( sd_cs ), .i_sclk ( sd_sclk ), .i_mosi ( sd_mosi ), .o_miso ( sd_miso ),
        .o_reads ( sd_reads ), .o_bad_adr ( sd_bad ));

    zedboard_axi_write_model wr (
        .i_clk ( clk ), .i_awaddr ( awaddr ), .i_awlen ( awlen ), .i_awvalid ( awvalid ),
        .o_awready ( awready ), .i_wdata ( wdata ), .i_wlast ( wlast ), .i_wvalid ( wvalid ),
        .o_wready ( wready ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ),
        .o_beat_we ( beat_we ), .o_beat_adr ( beat_adr ), .o_beat_dat ( beat_dat ),
        .o_faults ( wr_faults ), .o_bursts ( wr_bursts ));

    // The written beats into the read model's memory
    always @(posedge clk) if (beat_we)
        for (int i = 0; i < 8; i++) ddr.mem[int'(beat_adr - 32'h1000_0000) + i] = beat_dat[8*i +: 8];

    //-----------------------------------------------------------------------------------
    // Load the DDR
    //-----------------------------------------------------------------------------------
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
    // VGA timing and capture
    //-----------------------------------------------------------------------------------
    logic        hs_q = 1, vs_q = 1;
    longint      cyc = 0, last_hs = -1, last_vs = -1;
    int          hs_bad = 0, vs_bad = 0, hs_seen = 0, vs_seen = 0;
    int          vframe = 0, y = -1, x = 0, sub = 0;
    logic [11:0] pic [0:H-1][0:W-1];
    logic [11:0] row_prev [0:W-1], row_cur [0:W-1], row_2nd [0:W-1];   // VGA rows 200 and 201
    int          right_at = -1;
    bit          right_on = 0;
    int          shift_bad = 0, shift_ok = 0;

    // The shift s that best maps the previous frame's row 200 onto this one's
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

    always @(posedge clk) begin
        cyc++;
        hs_q <= vhs;
        vs_q <= vvs;
        if (hs_q && !vhs) begin
            if (last_hs >= 0 && vframe >= 1 && (cyc - last_hs) != 1710) begin hs_bad++; $display("hsync period %0d at frame %0d", cyc - last_hs, vframe); end
            last_hs <= cyc; hs_seen++;
            if (y >= 0) y++;
            x = 0; sub = 0;
        end
        if (vs_q && !vvs) begin
            if (last_vs >= 0 && run && vframe > 1 && (cyc - last_vs) != 896040) begin
                vs_bad++; $display("vsync period %0d", cyc - last_vs);
            end
            last_vs <= cyc; vs_seen++;
            if (run) vframe++;
            y = -1;
        end
        // Picture lines: the first with de after vsync is line 0
        if (u_core.u_scanlines.o_de) begin
            if (y < 0) y = 0;
            if (sub == 0 && y < H && x < W) begin
                pic[y][x] = {vr, vg, vb};
                if (y == 200) row_cur[x] = {vr, vg, vb};
                if (y == 201) row_2nd[x] = {vr, vg, vb};
                x++;
            end
            sub = (sub == 3) ? 0 : sub + 1;
        end
    end

    // Row 200's movement, frame to frame (from the third frame on)
    // With SW6 up one copy of the console's line 100 (VGA rows 200, 201) is darkened,
    // which copy changing every frame (ALTERNATE): the brighter of the two, a colour at
    // a time, is the line as the console drew it.
    function automatic logic [11:0] brighter(logic [11:0] a, logic [11:0] b);
        for (int c = 0; c < 12; c += 4) brighter[c +: 4] = (a[c +: 4] > b[c +: 4]) ? a[c +: 4] : b[c +: 4];
    endfunction

    always @(posedge clk) if (vs_q && !vvs && run && vframe >= 3) begin
        int s;
        if (sw[6]) for (int i = 0; i < W; i++) row_cur[i] = brighter(row_cur[i], row_2nd[i]);
        s = (vframe >= 4) ? best_shift() : 0;
        // Two frames for the button to reach the program and the program the scroll
        if (right_at >= 0 && vframe > right_at + 2) right_on = 1;
        if (vframe >= 4 && !(right_at >= 0 && vframe >= right_at + 1 && vframe <= right_at + 2)) begin
            if (s == (right_on ? 1 : -1)) shift_ok++;
            else begin shift_bad++; $display("frame %0d: row 200 moved %0d", vframe, s); end
        end
        row_prev = row_cur;
    end
    always @(posedge clk) if (right_at >= 0 && vframe >= right_at) btn[0] <= 1'b1;
    int sw_at = -1, sw_val = 0, btn_val = 0;
    always @(posedge clk) if (sw_at >= 0 && vframe >= sw_at) begin sw <= sw_val[7:0]; btn <= btn_val[3:0]; end
    always @(posedge clk) if ($test$plusargs("psglog") && u_core.u_md.o_psg_wr)
        $display("frame %0d pad1 %03h psg %02h", vframe, u_core.u_md.i_pad1, u_core.u_md.o_psg_dat);

    // Sound range
    int snd_min = 0, snd_max = 0;
    always @(posedge clk) if (run && vframe >= 2) begin
        if (snd_l < snd_min) snd_min = snd_l;
        if (snd_l > snd_max) snd_max = snd_l;
    end

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin
        string rom_path, desc_path, ppm;
        int frames, n, fd, colours;
        bit nodesc, use_sd;
        bit seen [logic [11:0]];
        frames = 6;
        void'($value$plusargs("frames=%d", frames));
        void'($value$plusargs("right=%d", right_at));
        void'($value$plusargs("swat=%d", sw_at));
        void'($value$plusargs("sw=%h", sw_val));
        void'($value$plusargs("btn=%h", btn_val));
        nodesc = $test$plusargs("nodesc");
        use_sd = $test$plusargs("SD=");
        if (!use_sd) begin
            if (!$value$plusargs("ROM=%s", rom_path)) $fatal(1, "usage: +ROM=<rom.bin> [+DESC=<desc.bin>] or +SD=<img>");
            n = load(rom_path, 0);
            $display("ROM: %0d bytes", n);
            if ($value$plusargs("DESC=%s", desc_path)) void'(load(desc_path, 4 << 20));
        end

        repeat (20) @(posedge clk);
        rst_n = 1;

        if (nodesc) begin
            repeat (1000000) @(posedge clk);
            if (!no_rom || run || !led[5]) $fatal(1, "FAIL: no descriptor, but no_rom %0b run %0b LEDs %08b", no_rom, run, led);
            $display("PASS: no descriptor: md held in reset, LEDs %08b", led);
            $finish;
        end

        fork
            begin wait (run); end
            begin repeat (4000000) @(posedge clk); $fatal(1, "FAIL: md never started (LEDs %08b)", led); end
        join_any
        disable fork;
        $display("md running at clock %0d (%0d SD blocks read, %0d bursts written)", cyc, sd_reads, wr_bursts);
        if (use_sd && (!sd_loaded || wr_faults != 0)) $fatal(1, "FAIL: SD load: loaded %0b, %0d write faults", sd_loaded, wr_faults);
        if (use_sd && $value$plusargs("ROM=%s", rom_path)) begin : COPY_CHECK
            int fd2, k, bad; logic [7:0] b2;
            fd2 = $fopen(rom_path, "rb"); k = 0; bad = 0;
            while ($fread(b2, fd2) == 1) begin if (ddr.mem[k] != b2) bad++; k++; end
            $fclose(fd2);
            if (bad != 0) $fatal(1, "FAIL: %0d of %0d ROM bytes wrong in the DDR", bad, k);
            $display("SD: the ROM's %0d bytes are in the DDR", k);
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
        $display("VGA: hsync 1710, vsync 896040 clocks; %0d colours; row 200 moved as expected in %0d frames, not in %0d",
                 colours, shift_ok, shift_bad);
        $display("Sound: left %0d..%0d; DDR: %0d line reads, %0d faults; LEDs %08b", snd_min, snd_max, ddr_reads, ddr_errors, led);
        if (colours < 4) $fatal(1, "FAIL: %0d colours", colours);
        if (shift_bad != 0 || shift_ok == 0) $fatal(1, "FAIL: the bars did not move as expected");
        if (snd_max - snd_min < 1024) $fatal(1, "FAIL: no tone");
        if (ddr_errors != 0) $fatal(1, "FAIL: AXI faults");
        if (sw[6:5] == 2'b00 && (!led[1] || led[5] || led[4])) $fatal(1, "FAIL: LEDs %08b", led);
        $display("PASS");
        $finish;
    end

endmodule
`default_nettype wire
