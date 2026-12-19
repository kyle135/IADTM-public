// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The MMC2's CHR latches in the renderer (nes_vga_bg_test). Random scenes full of tiles $FD
// and $FE, background and sprites, in both tables, both sprite sizes, flipped, scrolled and
// with more than eight sprites on a line, are drawn and every pixel is compared with a model
// written from the nesdev pages: it walks each scanline's fetches in the 2C02's order
// (eight sprite slots, then 34 background tiles), takes each tile's bank from the latches
// before its fetch and sets them after it. The latches carry over from frame to frame.
//
// Two builds: the VGA-scan raster with CHR read in the same clock, and with NES_SYNC_CHR,
// NES_FRAME_BUFFER and NES_RUNTIME_CART the ZedBoard's, where the bench also plays the
// 2C02: it starts each scanline late by a random time, so the raster waits in the middle
// of a sprite fetch. Both raster lines of each scanline are checked.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
`include "nes_mmc2.svh"
`include "nes_mmc5.svh"

module nes_mapper9_chr_tb;
    localparam int FRAMES = 12;

    logic        clk = 1'b0;
    logic        rst_n;
    logic [7:0]  ctrl, mask, scroll_x, scroll_y;
    logic [4:0]  bank [0:3];                        // FD0, FE0, FD1, FE1
    wire  [7:0]  r, g, b;
    wire  [`NES_MMC2_W-1:0] mmc2 = {1'b1, bank[3], bank[2], bank[1], bank[0]};

    always #5 clk = ~clk;

`ifdef NES_FRAME_BUFFER
    logic        line_go, frame_go;
    logic [14:0] ppu_v;
    wire         fb_we;
    wire  [7:0]  fb_x, fb_y;
    wire  [5:0]  fb_idx;
`endif

    nes_vga_bg_test #(.CHR_STORAGE_BANKS(16), .FOUR_SCREEN(1'b0), .MMC5(1'b1), .MMC2(1'b1)) dut (
        .i_pix_clk(clk), .i_rst_n(rst_n), .i_ppu_ctrl(ctrl), .i_ppu_mask(mask),
        .i_cart_chr_bank0(5'd0), .i_cart_chr_bank1(5'd0), .i_cart_mirror_mode(2'b10),
        .i_cart_mapper1_active(1'b1), .i_cart_chr_4k_mode(1'b1),
        .i_cart_mapper3_chr_bank(5'd0), .i_cart_mapper3_active(1'b0),
        .i_cart_mapper4_active(1'b0), .i_cart_mapper4_chr_2k_mode(1'b0),
        .i_cart_mapper4_chr_bank0_2k(8'd0), .i_cart_mapper4_chr_bank1_2k(8'd0),
        .i_cart_mapper4_chr_bank2_1k(8'd0), .i_cart_mapper4_chr_bank3_1k(8'd0),
        .i_cart_mapper4_chr_bank4_1k(8'd0), .i_cart_mapper4_chr_bank5_1k(8'd0),
        .i_cart_mmc5('0), .i_cart_mmc2(mmc2),
        .i_exram_wr(1'b0), .i_exram_adr(10'd0), .i_exram_wdat(8'd0), .o_exram_rdat(),
        .i_oam_adr(8'd0), .i_oam_dat(8'd0), .i_oam_wr(1'b0),
        .i_ppu_scroll_x(scroll_x), .i_ppu_scroll_y(scroll_y),
        .i_ppu_adr_hi(8'h20), .i_ppu_adr_lo(8'h00), .i_ppu_dat_out(8'd0), .i_ppu_dat_wr(1'b0),
        .i_ppu_dat_rd(1'b0), .o_ppu_dat_in(), .o_ppu_dat_underlay(), .o_ppu_vblank(),
        .o_hsync(), .o_vsync(), .o_r(r), .o_g(g), .o_b(b), .o_sprite0_hit(), .o_sprite_overflow()
`ifdef NES_FRAME_BUFFER
        , .i_line_go(line_go), .i_frame_go(frame_go), .i_ppu_dot(9'd0), .i_ppu_scanline(9'd0),
        .i_ppu_v(ppu_v), .o_fb_we(fb_we), .o_fb_x(fb_x), .o_fb_y(fb_y), .o_fb_idx(fb_idx)
`endif
`ifdef NES_RUNTIME_CART
        , .i_rt_clk_rst_n(1'b1), .i_rt_mapper(8'd9), .i_rt_mirror_v(1'b0), .i_rt_chr_ram(1'b0),
        .i_rt_chr_mask(17'h1FFFF), .i_rt_chr_we(1'b0), .i_rt_chr_adr(17'd0), .i_rt_chr_dat(8'd0)
`endif
    );

    //-----------------------------------------------------------------------------------
    // The scene and the model
    //-----------------------------------------------------------------------------------
    logic [7:0] chr [0:131071];
    logic [7:0] nt  [0:2047];
    logic [7:0] oam [0:255];
    logic [7:0] pal [0:31];
    logic [5:0] want [0:239][0:255];
    logic       lat [0:1];                          // 0 = $FD, 1 = $FE
    int         switches, bg_switches, spr_switches;

    function automatic logic [7:0] switch_tile(input int percent);
        if ($urandom_range(0, 99) < percent)
            return ($urandom_range(0, 1) != 0) ? 8'hFD : 8'hFE;
        return 8'($urandom_range(0, 255));
    endfunction

    // One tile row from the bank the latch gives; then the read of its high byte, which is
    // what can set the latch: PPU $0FD8, $0FE8, $1FD8-$1FDF, $1FE8-$1FEF.
    function automatic logic [15:0] fetch(input logic [12:0] adr, input logic sprite);
        logic [16:0] a = {bank[{adr[12], lat[adr[12]]}], adr[11:0]};
        logic [12:0] hi = adr | 13'h0008;
        logic        was = lat[adr[12]];
        fetch = {chr[a | 17'h8], chr[a]};
        if ((hi == 13'h0FD8) || ((hi >= 13'h1FD8) && (hi <= 13'h1FDF))) lat[hi[12]] = 1'b0;
        if ((hi == 13'h0FE8) || ((hi >= 13'h1FE8) && (hi <= 13'h1FEF))) lat[hi[12]] = 1'b1;
        if (lat[adr[12]] != was) begin
            if (sprite) spr_switches++; else bg_switches++;
        end
    endfunction

    task automatic draw_model();
        for (int y = 0; y < 240; y++) begin
            logic [15:0] sp [0:7];
            logic [7:0]  sa [0:7];
            logic [7:0]  sx [0:7];
            logic [15:0] t  [0:33];
            logic [1:0]  ta [0:33];
            int n = 0;
            int h = ctrl[5] ? 16 : 8;
            int vy;
            // The sprites, evaluated on scanline y-1, whose number OAM's Y is
            for (int i = 0; (i < 64) && (n < 8); i++)
                if ((y >= int'(oam[i*4]) + 1) && (y < int'(oam[i*4]) + 1 + h)) begin
                    int row = y - 1 - int'(oam[i*4]);
                    logic [7:0] tile = oam[i*4+1];
                    if (oam[i*4+2][7]) row = h - 1 - row;
                    sa[n] = oam[i*4+2]; sx[n] = oam[i*4+3];
                    sp[n] = fetch(ctrl[5] ? {tile[0], tile[7:1], 1'(row / 8), 1'b0, 3'(row)}
                                          : {ctrl[3], tile, 1'b0, 3'(row)}, 1'b1);
                    n++;
                end
            // Unused slots: Y, tile, attribute and X are all $FF, so a vertical flip
            for (int i = n; i < 8; i++) begin
                int row = ctrl[5] ? (15 - ((y - 1 - 255) & 15)) : (7 - ((y - 1 - 255) & 7));
                void'(fetch(ctrl[5] ? {1'b1, 7'h7F, 1'(row / 8), 1'b0, 3'(row)}
                                    : {ctrl[3], 8'hFF, 1'b0, 3'(row)}, 1'b1));
            end
            // 34 background tiles
            vy = int'(scroll_y) + y + (ctrl[1] ? 240 : 0);
            for (int i = 0; i < 34; i++) begin
                int cx = int'(scroll_x[7:3]) + i + (ctrl[0] ? 32 : 0);
                int ry = (vy % 240) / 8;
                int page = (cx / 32) & 1;           // vertical mirroring
                logic [7:0] at = nt[page * 1024 + 960 + (ry / 4) * 8 + (cx % 32) / 4];
                t[i]  = fetch({ctrl[4], nt[page * 1024 + ry * 32 + (cx % 32)], 1'b0, 3'(vy)}, 1'b0);
                ta[i] = 2'(at >> ((((ry / 2) & 1) * 4) + ((((cx % 32) / 2) & 1) * 2)));
            end
            for (int x = 0; x < 256; x++) begin
                int   fx  = x + int'(scroll_x[2:0]);
                int   bt  = 7 - (fx % 8);
                logic [1:0] bp = {t[fx/8][8+bt], t[fx/8][bt]};
                logic [5:0] out = (bp != 0) ? pal[{1'b0, ta[fx/8], bp}][5:0] : pal[0][5:0];
                for (int i = 0; i < n; i++) begin
                    int c = x - int'(sx[i]);
                    if ((c >= 0) && (c < 8)) begin
                        int sb = sa[i][6] ? c : 7 - c;
                        logic [1:0] pp = {sp[i][8+sb], sp[i][sb]};
                        if (pp != 0) begin
                            if (!sa[i][5] || (bp == 0)) out = pal[{1'b1, sa[i][1:0], pp}][5:0];
                            break;
                        end
                    end
                end
                want[y][x] = out;
            end
        end
    endtask

    task automatic new_scene(input int f);
        int density = (f % 3 == 0) ? 2 : (f % 3 == 1) ? 12 : 40;
        ctrl = 8'($urandom_range(0, 255)) & 8'h3B;
        // Make sure of every mix of tables and sizes over the run
        ctrl[4:3] = 2'(f); ctrl[5] = 1'(f / 4);
        scroll_x = 8'($urandom_range(0, 255));
        scroll_y = 8'($urandom_range(0, 239));
        foreach (bank[i]) bank[i] = 5'($urandom_range(0, 31));
        foreach (nt[i]) nt[i] = ((i % 1024) < 960) ? switch_tile(density) : 8'($urandom_range(0, 255));
        for (int i = 0; i < 64; i++) begin
            oam[i*4]   = 8'($urandom_range(0, 238));
            if (f % 2) oam[i*4] = 8'(100 + $urandom_range(0, 60));   // crowded lines
            oam[i*4+1] = switch_tile(40);
            oam[i*4+2] = 8'($urandom_range(0, 255)) & 8'hE3;
            oam[i*4+3] = 8'($urandom_range(0, 255));
        end
        foreach (nt[i])  dut.r_nametable[i] = nt[i];
        foreach (oam[i]) dut.r_oam[i] = oam[i];
    endtask

    //-----------------------------------------------------------------------------------
    // Checking: both raster lines of every scanline
    //-----------------------------------------------------------------------------------
    int  frame = -1;                                // -1: rendering off, not checked
    int  pixels = 0;
    int  errors = 0;

    task automatic check_rgb(input logic [7:0] x, input logic [7:0] y, input logic second);
        logic [23:0] exp = dut.f_nes_rgb(want[y][x]);
        pixels++;
        if ({r, g, b} !== exp) begin
            if (errors < 10)
                $display("MISMATCH frame %0d line %0d%s x %0d: rgb %06h, want %06h (ctrl %02h)",
                         frame, y, second ? " (repeat)" : "", x, {r, g, b}, exp, ctrl);
            errors++;
        end
    endtask

    always @(negedge clk) if (rst_n && (frame >= 0)) begin
`ifdef NES_SYNC_CHR
        if (dut.r_d_view) check_rgb(dut.r_d_fb_x, dut.r_d_fb_y, dut.r_v[0]);
        if (fb_we) begin
            pixels++;
            if (fb_idx !== want[fb_y][fb_x]) begin
                if (errors < 10)
                    $display("MISMATCH frame %0d line %0d x %0d: frame buffer %02h, want %02h", frame,
                             fb_y, fb_x, fb_idx, want[fb_y][fb_x]);
                errors++;
            end
        end
`else
        if (dut.w_in_nes_view) check_rgb(dut.w_nes_x, dut.w_nes_y, dut.r_v[0]);
`endif
    end

`ifdef NES_FRAME_BUFFER
    // The 2C02's side: a go for every scanline once the raster is past the last one's
    // sprites' first slots, and v for the scanline.
    function automatic logic [14:0] v_of(input int y);
        int vy = int'(scroll_y) + y + (ctrl[1] ? 240 : 0);
        return {3'(vy), 1'((vy / 240) & 1), ctrl[0], 5'((vy % 240) / 8), scroll_x[7:3]};
    endfunction
    initial begin
        line_go = 1'b0; frame_go = 1'b0; ppu_v = '0;
        forever begin
            @(negedge clk);
            if (rst_n && dut.w_hold) begin
                automatic int y = dut.w_frame_line ? 0 : int'(dut.r_v[9:1]) + 1;
                repeat ($urandom_range(0, 5)) @(negedge clk);
                ppu_v = v_of(y);
                line_go  = !dut.w_frame_line;
                frame_go = dut.w_frame_line;
                @(negedge clk);
                line_go = 1'b0; frame_go = 1'b0;
                ppu_v = 15'($urandom_range(0, 32767));  // v moves on: the raster must not care
            end
        end
    end
`endif

    initial begin
        rst_n = 1'b0; mask = 8'h00; ctrl = 8'h00; scroll_x = 0; scroll_y = 0;
        foreach (bank[i]) bank[i] = 5'd0;
        lat[0] = 1'b1; lat[1] = 1'b1;
        bg_switches = 0; spr_switches = 0;
        #1;
        foreach (chr[i]) begin
            chr[i] = 8'($urandom_range(0, 255));
`ifdef NES_SYNC_CHR
            if (i[3]) dut.r_chr_hi[{i[16:4], i[2:0]}] = chr[i];
            else      dut.r_chr_lo[{i[16:4], i[2:0]}] = chr[i];
`else
            dut.r_chr[i] = chr[i];
`endif
        end
        foreach (pal[i]) begin
            pal[i] = (i == 0) ? 8'h21 : 8'(i + 1);  // distinct colours but for a few blacks
            dut.r_pal[i] = pal[i];
        end
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        for (int f = 0; f < FRAMES; f++) begin
            // In vertical blanking, before the raster line that fetches scanline 0's sprites
            wait (dut.r_v == 10'd485);
            @(negedge clk);
            new_scene(f);
            mask = 8'h1E;
            draw_model();
            frame = f;
            wait (dut.r_v == 10'd100);
        end
        wait (dut.r_v == 10'd481);
        @(negedge clk);
        $display("INFO: %0d frames, %0d pixels, latch changes: %0d by background, %0d by sprites",
                 FRAMES, pixels, bg_switches, spr_switches);
        if (pixels < FRAMES * 2 * 240 * 512)
            $fatal(1, "FAIL: only %0d pixels checked", pixels);
        if ((bg_switches < 1000) || (spr_switches < 300))
            $fatal(1, "FAIL: the scenes barely switch the latches");
        if (errors != 0)
            $fatal(1, "FAIL: %0d of %0d pixels differ from the model", errors, pixels);
        $display("PASS: nes_mapper9 MMC2 CHR latches, every pixel as the model draws it");
        $finish;
    end
endmodule
`default_nettype wire
