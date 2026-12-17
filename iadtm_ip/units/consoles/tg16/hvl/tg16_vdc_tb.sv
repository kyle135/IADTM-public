// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// tg16_vdc (with tg16_vdc_render) through its CPU port, against the HuC6270 as documented.
//  1. VRAM writes and reads through MAWR / MARR / VWR / VRR, with each CR[12:11] step.
//  2. VRAM-VRAM DMA, incrementing and decrementing, with the DV flag, IRQ1 and BSY.
//  3. Vertical blank flag and IRQ1; a status read clears them.
//  4. Raster compare: the RR flag rises one TG16 line before the composition of the
//     matching line starts (two before it is shown).
//  5. SATB DMA at vertical blank, with the DS flag: the internal SAT holds the VRAM words.
//  6. Whole frames: random VRAM (BAT, tiles, 64 sprites of every size and flip) under five
//     settings of MWR, HDR, VDW, HSR, VPR, scroll, dot clock and CR; every VGA picture
//     pixel is compared with a reference model written from the documented formats
//     (planar BG tiles, sprite cells, 16 cells a line, priorities, overscan, the window
//     placed by HSR and VPR, cut where it leaves the picture).
//  7. Sprite 0 collision: the CR flag and IRQ1 when sprite 0 overlaps another sprite's
//     opaque pixels, and not when it overlaps nothing, only transparent pixels, or when
//     two other sprites overlap.
// +SEED=<n> changes the random contents.
module tg16_vdc_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    logic       cs = 1'b0, wr = 1'b0;
    logic [1:0] adr = 2'd0;
    logic [7:0] wdat = 8'h00;
    logic [1:0] dot_div = 2'd0;
    wire  [7:0] rdat;
    wire        irq1_n, pix_act, hs, vs, frame;
    wire  [8:0] pix;

    tg16_vdc dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(cs), .i_write(wr), .i_adr(adr), .i_wdata(wdat),
        .o_rdat(rdat), .o_irq1_n(irq1_n), .i_dot_div(dot_div), .o_pixel(pix),
        .o_pixel_active(pix_act), .o_hsync(hs), .o_vsync(vs), .o_frame(frame));

    int pass_count = 0, fail_count = 0;
    task automatic check(input string what, input bit ok, input string detail = "");
        if (ok) pass_count++;
        else begin fail_count++; $display("FAIL: %s %s", what, detail); end
    endtask

    //-----------------------------------------------------------------------------------
    // CPU port: one clock per access, two idle clocks after (the CPU at 7.16 MHz)
    //-----------------------------------------------------------------------------------
    task automatic port_wr(input logic [1:0] a, input logic [7:0] d);
        @(negedge clk); cs = 1'b1; wr = 1'b1; adr = a; wdat = d;
        @(negedge clk); cs = 1'b0; wr = 1'b0;
        @(negedge clk);
    endtask
    task automatic port_rd(input logic [1:0] a, output logic [7:0] d);
        @(negedge clk); cs = 1'b1; wr = 1'b0; adr = a;
        #1 d = rdat;
        @(negedge clk); cs = 1'b0;
        @(negedge clk);
    endtask
    task automatic reg_wr(input logic [4:0] r, input logic [15:0] v);
        port_wr(2'd0, {3'd0, r}); port_wr(2'd2, v[7:0]); port_wr(2'd3, v[15:8]);
    endtask
    task automatic status(output logic [7:0] st);
        port_rd(2'd0, st);
    endtask

    logic [15:0] vram_m [0:32767];               // What the bench has written
    logic [15:0] r_cr = 16'h0000;

    task automatic vram_fill(input logic [14:0] a, input int n, input logic [15:0] d [$]);
        reg_wr(5'h00, {1'b0, a});
        port_wr(2'd0, 8'h02);
        for (int i = 0; i < n; i++) begin
            port_wr(2'd2, d[i][7:0]); port_wr(2'd3, d[i][15:8]);
        end
    endtask

    function automatic logic [15:0] backdoor(input int a);
        return dut.u_vram.mem[a & 32'h7FFF];
    endfunction

    //-----------------------------------------------------------------------------------
    // Reference model of a display line
    //-----------------------------------------------------------------------------------
    typedef struct { int x; int adr; int pal; bit prio; bit hf; } cell_t;

    int  m_mwr, m_w, m_bxr, m_ws, m_disp_h, m_div, m_p0;
    bit  m_bg_en, m_spr_en;
    int  m_line_y [0:262];
    logic [8:0] m_line [0:511];
    int  m_satb;

    task automatic model_line(input int k);
        cell_t cells [$];
        int    map_w, map_h, y;
        bit    stop = 0;
        map_w = (m_mwr & 3) == 0 ? 32 : (m_mwr & 3) == 1 ? 64 : 128;
        map_h = (m_mwr & 4) ? 64 : 32;
        y = m_line_y[k];
        // Sprites: SAT order, 16 cells at most
        if (m_spr_en) for (int s = 0; s < 64 && !stop; s++) begin
            logic [15:0] w0, w1, w2, w3;
            int h, row, no, cgy, cy, ncx;
            w0 = vram_m[(m_satb + 4*s + 0) & 32'h7FFF];
            w1 = vram_m[(m_satb + 4*s + 1) & 32'h7FFF];
            w2 = vram_m[(m_satb + 4*s + 2) & 32'h7FFF];
            w3 = vram_m[(m_satb + 4*s + 3) & 32'h7FFF];
            cgy = w3[13:12];
            h = (cgy == 0) ? 16 : (cgy == 1) ? 32 : 64;
            row = ((k + 64) - int'(w0[9:0])) & 1023;
            if (row >= h) continue;
            ncx = w3[8] ? 2 : 1;
            if (cells.size() + ncx > 16) begin stop = 1; continue; end
            if (w3[15]) row = h - 1 - row;
            cy = row / 16;
            no = int'(w2[10:1]);
            if (w3[8]) no &= ~1;
            if (cgy == 1) no &= ~2;
            if (cgy >= 2) no &= ~6;
            for (int sc = 0; sc < ncx; sc++) begin            // Screen cell, left first
                cell_t c;
                int cx = (ncx == 2 && w3[11]) ? 1 - sc : sc;
                int cno = no | cx | (cy << 1);
                c.x = (int'(w1[9:0]) - 32 + 16 * sc) & 1023;
                c.adr = (cno * 64 + (row % 16)) & 32'h7FFF;
                c.pal = w3[3:0]; c.prio = w3[7]; c.hf = w3[11];
                cells.push_back(c);
            end
        end
        for (int x = 0; x < m_w; x++) begin
            int mx, my, bat, tile, pal, trow, b, bcol, scol, spal;
            logic [15:0] e, p01, p23;
            bit sprio, sfound;
            mx = (m_bxr + x) % (map_w * 8);
            my = y % (map_h * 8);
            bat = (my / 8) * map_w + mx / 8;
            e = vram_m[bat];
            tile = e[11:0]; pal = e[15:12];
            trow = my % 8;
            p01 = vram_m[(tile * 16 + trow) & 32'h7FFF];
            p23 = vram_m[(tile * 16 + 8 + trow) & 32'h7FFF];
            b = 7 - (mx % 8);
            bcol = {p23[8 + b], p23[b], p01[8 + b], p01[b]};
            if (!m_bg_en) bcol = 0;
            sfound = 0; scol = 0; spal = 0; sprio = 0;
            foreach (cells[i]) begin
                int dx = (x - cells[i].x) & 1023;
                if (!sfound && dx < 16) begin
                    int sb = cells[i].hf ? dx : 15 - dx;
                    int col = 0;
                    for (int p = 0; p < 4; p++)
                        col |= int'(vram_m[(cells[i].adr + 16 * p) & 32'h7FFF][sb]) << p;
                    if (col != 0) begin
                        sfound = 1; scol = col; spal = cells[i].pal; sprio = cells[i].prio;
                    end
                end
            end
            if (sfound && (sprio || bcol == 0)) m_line[x] = {1'b1, 4'(spal), 4'(scol)};
            else if (bcol != 0)                 m_line[x] = {1'b0, 4'(pal), 4'(bcol)};
            else                                m_line[x] = 9'h000;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // One frame on the VGA outputs against the model
    //-----------------------------------------------------------------------------------
    task automatic check_frame(input string name);
        int pl, p, bad, wv, p0, add, shown;
        logic prev_act, prev_vs;
        int k_cached;
        wv = (m_div == 0) ? 2 * m_w : (m_div == 1) ? m_w + m_w / 2 : m_w;
        p0 = m_p0;                                    // May be negative: cut on the left
        add = (m_div == 0) ? 3 : (m_div == 1) ? 4 : 6;
        bad = 0; shown = 0; k_cached = -1;
        // From a vertical sync to the next
        @(negedge vs);
        pl = -1; p = 0; prev_act = 0;
        forever begin
            @(posedge clk);
            if (!vs && pl >= 0) break;
            if (pix_act && !prev_act) begin pl++; p = 0; end
            if (pix_act) begin
                int t = pl / 2, k = t - m_ws;
                logic [8:0] exp_p;
                if (k >= 0 && k < m_disp_h && p >= p0 && p < p0 + wv) begin
                    int dot = ((p - p0) * add) / 6;
                    if (k != k_cached) begin model_line(k); k_cached = k; end
                    exp_p = m_line[dot];
                    shown++;
                end else
                    exp_p = 9'h100;
                if (pix !== exp_p) begin
                    if (bad < 8) $display("  %s: picture line %0d col %0d: %03h, expected %03h",
                                          name, pl, p, pix, exp_p);
                    bad++;
                end
                p++;
            end
            prev_act = pix_act;
        end
        check({name, ": 480 picture lines"}, pl == 479, $sformatf("%0d", pl + 1));
        check({name, ": every pixel as the model"}, bad == 0,
              $sformatf("%0d wrong of %0d display pixels", bad, shown));
        $display("  %s: %0d display pixels checked, %0d wrong", name, shown, bad);
    endtask

    //-----------------------------------------------------------------------------------
    // Random VRAM and a configuration
    //-----------------------------------------------------------------------------------
    task automatic load_random_vram(input int satb, input int cfg_disp_h, input int cfg_w);
        logic [15:0] d [$];
        for (int i = 0; i < 32768; i++) d.push_back(16'($urandom));
        // The SAT: mostly 16 x 16, all of them on or near the display
        for (int s = 0; s < 64; s++) begin
            int r = $urandom_range(0, 9);
            logic [15:0] a = 16'($urandom);
            if (r < 6) a[13:12] = 2'd0; else if (r < 8) a[13:12] = 2'd1;
            if (r < 5) a[8] = 1'b0;
            d[satb + 4*s + 0] = 16'(64 + $urandom_range(0, cfg_disp_h + 40) - 30);
            d[satb + 4*s + 1] = 16'($urandom_range(0, cfg_w + 48));
            d[satb + 4*s + 2] = 16'($urandom);
            d[satb + 4*s + 3] = a;
        end
        vram_fill(15'd0, 32768, d);
        for (int i = 0; i < 32768; i++) vram_m[i] = d[i];
    endtask

    // The window as the chip places it: the first display line VSW + VDS + 3 lines after
    // vsync (the VGA picture starts 20 after it), the first dot (HSW + HDS + 2) x 8 dots
    // after hsync (the picture starts 192 master clocks, 96 VGA clocks, after it)
    task automatic run_config(input string name, input int mwr, input int hdr, input int vdw,
                              input int div, input int bxr, input int byr, input bit bg,
                              input bit spr, input int satb, input int hsr, input int vpr);
        int vs, hst_m;
        m_mwr = mwr; m_w = (hdr + 1) * 8; if (m_w > 512) m_w = 512;
        m_bxr = bxr; m_div = div; m_bg_en = bg; m_spr_en = spr; m_satb = satb;
        vs = (vpr & 31) + ((vpr >> 8) & 255) + 3;
        m_disp_h = vdw + 1; if (m_disp_h > 262 - vs) m_disp_h = 262 - vs;
        m_ws = vs - 20;                               // May be negative: cut at the top
        hst_m = ((hsr & 31) + ((hsr >> 8) & 127) + 2) * 8 * ((div == 0) ? 4 : (div == 1) ? 3 : 2);
        m_p0 = hst_m / 2 - 96;
        for (int k = 0; k < 263; k++) m_line_y[k] = (byr + 1 + k) & 1023;
        dot_div = 2'(div);
        reg_wr(5'h05, 16'h0000);
        load_random_vram(satb, m_disp_h, m_w);
        reg_wr(5'h09, 16'(mwr << 4));
        reg_wr(5'h0B, 16'(hdr));
        reg_wr(5'h0D, 16'(vdw));
        reg_wr(5'h0A, 16'(hsr));
        reg_wr(5'h0C, 16'(vpr));
        reg_wr(5'h07, 16'(bxr));
        reg_wr(5'h08, 16'(byr));
        reg_wr(5'h0F, 16'h0000);
        reg_wr(5'h13, 16'(satb));                     // SATB DMA at the next vblank
        reg_wr(5'h05, {8'h00, bg, spr, 6'd0});
        @(posedge frame or negedge frame);            // The DMA runs here
        repeat (400) @(posedge clk);
        for (int i = 0; i < 256; i++)
            if (dut.u_render.u_sat.mem[i / 4][16 * (i % 4) +: 16] !== vram_m[satb + i]) begin
                check({name, ": SAT copied"}, 0, $sformatf("word %0d", i)); break;
            end
        check_frame(name);
    endtask

    //-----------------------------------------------------------------------------------
    // Tests
    //-----------------------------------------------------------------------------------
    initial begin
        logic [7:0] st, lo, hi;
        logic [15:0] d [$];
        int seed, t0, bsy_seen;
        if ($value$plusargs("SEED=%d", seed)) void'($urandom(seed));
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (5) @(posedge clk);

        // 1. VRAM through the port, each step size
        for (int i = 0; i < 4; i++) begin
            automatic int stp = (i == 0) ? 1 : (i == 1) ? 32 : (i == 2) ? 64 : 128;
            automatic int okc = 0;
            reg_wr(5'h05, 16'(i << 11));
            d.delete(); for (int n = 0; n < 8; n++) d.push_back(16'h1000 * i + 16'h0101 * n + 16'h55);
            vram_fill(15'h0100, 8, d);
            for (int n = 0; n < 8; n++) if (backdoor(16'h0100 + stp * n) == d[n]) okc++;
            check($sformatf("VRAM writes step %0d", stp), okc == 8, $sformatf("%0d of 8", okc));
            reg_wr(5'h01, 16'h0100);
            port_wr(2'd0, 8'h02);
            okc = 0;
            for (int n = 0; n < 8; n++) begin
                port_rd(2'd2, lo); port_rd(2'd3, hi);
                if ({hi, lo} == d[n]) okc++;
            end
            check($sformatf("VRAM reads step %0d", stp), okc == 8, $sformatf("%0d of 8", okc));
        end
        reg_wr(5'h05, 16'h0000);

        // 2. VRAM DMA, incrementing, with DV and IRQ1
        d.delete(); for (int n = 0; n < 100; n++) d.push_back(16'($urandom));
        vram_fill(15'h1000, 100, d);
        status(st);
        reg_wr(5'h0F, 16'h0002);                      // DV interrupt on
        reg_wr(5'h10, 16'h1000); reg_wr(5'h11, 16'h2000);
        port_wr(2'd0, 8'h12); port_wr(2'd2, 8'd99);
        bsy_seen = 0;
        @(negedge clk); cs = 1'b1; wr = 1'b1; adr = 2'd3; wdat = 8'h00;
        @(negedge clk); cs = 1'b0; wr = 1'b0;
        for (int n = 0; n < 2000 && irq1_n; n++) begin
            @(negedge clk); if (dut.r_dma) bsy_seen = 1;
            adr = 2'd0; #1 if (rdat[6]) bsy_seen |= 2;
        end
        check("DMA: busy while copying", bsy_seen == 3, $sformatf("%0d", bsy_seen));
        check("DMA: IRQ1 at the end", !irq1_n);
        begin automatic int okc = 0; for (int n = 0; n < 100; n++) if (backdoor(16'h2000 + n) == d[n]) okc++;
              check("DMA: 100 words copied", okc == 100, $sformatf("%0d", okc)); end
        status(st);
        check("DMA: DV flag", st[4] == 1'b1 && st[6] == 1'b0, $sformatf("%02h", st));
        check("DMA: status read clears IRQ1", irq1_n);
        status(st);
        check("DMA: status read clears DV", st[4] == 1'b0, $sformatf("%02h", st));
        // Decrementing both
        reg_wr(5'h0F, 16'h000C);
        reg_wr(5'h10, 16'h1000 + 16'd99); reg_wr(5'h11, 16'h3000 + 16'd99);
        reg_wr(5'h12, 16'd99);
        repeat (1000) @(posedge clk);
        begin automatic int okc = 0; for (int n = 0; n < 100; n++) if (backdoor(16'h3000 + n) == d[n]) okc++;
              check("DMA decrementing: 100 words copied", okc == 100, $sformatf("%0d", okc)); end
        status(st);
        check("DMA without DV interrupt: no flag", st[4] == 1'b0 && irq1_n, $sformatf("%02h", st));
        reg_wr(5'h0F, 16'h0000);

        // 3. Vertical blank
        reg_wr(5'h0D, 16'd239); reg_wr(5'h0B, 16'd31);
        reg_wr(5'h05, 16'h0008);
        status(st);
        @(posedge frame or negedge frame);
        #1 check("VD: IRQ1 at vertical blank", !irq1_n);
        check("VD: at the end of the display", dut.r_vl == 10'd480, $sformatf("line %0d", dut.r_vl));
        status(st);
        check("VD: flag", st[5] == 1'b1, $sformatf("%02h", st));
        check("VD: status read clears IRQ1", irq1_n);
        reg_wr(5'h05, 16'h0000);
        status(st);

        // 4. Raster compare: RCR = 64 + 100 with VDW 223 and VPR $1702 (VSW 2, VDS 23: the
        //    first display line 28 lines after vsync, TG16 line 8 of the picture)
        reg_wr(5'h0D, 16'd223);
        reg_wr(5'h0C, 16'h1702);
        reg_wr(5'h06, 16'd164);
        reg_wr(5'h05, 16'h0004);
        status(st);
        @(negedge irq1_n);
        t0 = dut.r_vl;
        check("RR: one line before line 100 is composed", t0 == 2 * (100 + 8 - 2),
              $sformatf("VGA line %0d, expected %0d", t0, 2 * (100 + 8 - 2)));
        status(st);
        check("RR: flag", st[2] == 1'b1, $sformatf("%02h", st));
        // The raster counter goes on through vertical blank: RCR = 64 + 250 is line 278
        // after vsync, line 15 of the next frame (TG16 line 258), flagged two lines before
        reg_wr(5'h06, 16'd314);
        status(st);
        @(negedge irq1_n);
        t0 = dut.r_vl;
        check("RR: in vertical blank", t0 == 2 * 256, $sformatf("VGA line %0d, expected %0d", t0, 2 * 256));
        reg_wr(5'h05, 16'h0000);
        reg_wr(5'h0C, 16'h0F02);
        status(st);

        // 5. SATB DMA with DS
        d.delete(); for (int n = 0; n < 256; n++) d.push_back(16'($urandom));
        vram_fill(15'h7F00, 256, d);
        reg_wr(5'h0F, 16'h0001);
        reg_wr(5'h13, 16'h7F00);
        status(st);
        @(negedge irq1_n);
        status(st);
        check("DS: flag after the SATB DMA", st[3] == 1'b1, $sformatf("%02h", st));
        begin automatic int okc = 0;
              for (int i = 0; i < 256; i++)
                  if (dut.u_render.u_sat.mem[i / 4][16 * (i % 4) +: 16] == d[i]) okc++;
              check("SATB: 256 words in the SAT", okc == 256, $sformatf("%0d", okc)); end
        reg_wr(5'h0F, 16'h0000);
        status(st);

        // 6. Frames
        //          name               MWR  HDR VDW div BXR  BYR  BG SPR SATB      HSR       VPR
        run_config("256x240 32x32 /4", 3'b000, 31, 239, 0, 13,  5,   1, 1, 16'h7F00, 16'h0202, 16'h0F02);
        run_config("336x224 64x64 /3", 3'b101, 41, 223, 1, 301, 200, 1, 1, 16'h0800, 16'h0303, 16'h1702);
        run_config("512x240 128x64 /2, top and right cut", 3'b110, 63, 255, 2, 517, 77, 1, 1, 16'h6000,
                   16'h0B02, 16'h0C02);
        run_config("256x200 no BG, low and right", 3'b001, 31, 199, 0, 0, 0, 0, 1, 16'h7E00,
                   16'h0602, 16'h2002);
        run_config("256x240 no sprites, left cut", 3'b100, 31, 239, 0, 7, 400, 1, 0, 16'h7F00,
                   16'h0001, 16'h0F02);

        // 7. Sprite 0 collision. Cell $100 (VRAM $4000) is opaque, cell $101 transparent;
        //    16 x 16 sprites on display line 50, the rest of the SAT off the display.
        reg_wr(5'h05, 16'h0000);
        reg_wr(5'h0A, 16'h0202); reg_wr(5'h0C, 16'h0F02);
        reg_wr(5'h0B, 16'd31);   reg_wr(5'h0D, 16'd239);
        d.delete(); for (int n = 0; n < 64; n++) d.push_back(16'hFFFF);
        for (int n = 0; n < 64; n++) d.push_back(16'h0000);
        vram_fill(15'h4000, 128, d);
        for (int c = 0; c < 4; c++) begin
            // Sprite X positions (-1: off the display) and patterns of SAT entries 0-2
            int x0, x1, x2; logic [15:0] p1; bit want; string what;
            case (c)
                0: begin x0 = 100; x1 = 108; x2 = -1;  p1 = 16'h0200; want = 1; what = "sprite 0 on sprite 1"; end
                1: begin x0 = 100; x1 = 200; x2 = -1;  p1 = 16'h0200; want = 0; what = "sprite 0 alone"; end
                2: begin x0 = 100; x1 = 200; x2 = 208; p1 = 16'h0200; want = 0; what = "sprites 1 and 2 overlap"; end
                default: begin x0 = 100; x1 = 108; x2 = -1; p1 = 16'h0202; want = 0; what = "sprite 0 on transparent pixels"; end
            endcase
            d.delete();
            for (int s = 0; s < 64; s++) begin
                automatic int x = (s == 0) ? x0 : (s == 1) ? x1 : (s == 2) ? x2 : -1;
                d.push_back((x < 0) ? 16'd0 : 16'(64 + 50));         // Y: off, or line 50
                d.push_back(16'(32 + ((x < 0) ? 0 : x)));
                d.push_back((s == 1) ? p1 : 16'h0200);                // Pattern $100 (or $101)
                d.push_back(16'h0000);
            end
            vram_fill(15'h7F00, 256, d);
            reg_wr(5'h05, 16'h0041);                  // Sprites on, collision interrupt on
            reg_wr(5'h13, 16'h7F00);
            @(posedge frame or negedge frame);        // The SATB DMA
            status(st);
            @(posedge frame or negedge frame);        // A whole frame with the new SAT
            #1;
            check({"CR: IRQ1, ", what}, irq1_n == !want, $sformatf("IRQ1 %b", irq1_n));
            status(st);
            check({"CR: flag, ", what}, st[0] == want, $sformatf("%02h", st));
        end
        reg_wr(5'h05, 16'h0000);
        status(st);

        $display("tg16_vdc_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_vdc_tb failed");
        $finish;
    end

    initial begin #2s; $fatal(1, "tg16_vdc_tb: timeout"); end
endmodule
`default_nettype wire
