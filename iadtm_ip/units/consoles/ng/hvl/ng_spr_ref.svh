// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Sprite reference for the Neo Geo benches (Gate 6), included inside a bench module.
//  Written from MAME's parse_sprites and draw_sprites (src/mame/snk/neogeo_spr.cpp),
//  drawing all 96 slots of a line as the hardware does. The LO table is built the way
//  ngdevkit's zoom-rom.py builds it, and pixels are decoded with the byte layout of
//  MAME's neosprite_regular_device::draw_pixel from a C ROM image of hashed bytes,
//  which crom_row also packs the way ng_sprite's C ROM port takes it.
//
//  The bench defines, before the include, how the reference reads the machine:
//    `NG_SPR_SLOW(a)  slow VRAM word a      `NG_SPR_FAST(a)  fast VRAM word a ($8000 + a)
//    `NG_SPR_AA       auto-animation counter `NG_SPR_AA_OFF   REG_LSPCMODE D3
//  and, optionally, `NG_SPR_CROM(b) for a real C ROM image (see crom_byte),
//  and calls build_lo() once. ref_line(s) leaves scanline s in ref_buf (0: no sprite,
//  else {palette, color}), the slots drawn in ref_drawn and the list length in ref_cnt. It
//  is ref_parse(s), the line's sprite list, then ref_draw(s), which a bench can also call
//  apart, as MAME does.
//---------------------------------------------------------------------------------------
    function automatic logic [31:0] mix(input logic [31:0] v);
        logic [31:0] h;
        h = v * 32'h9E3779B1;
        h = h ^ (h >> 15);
        h = h * 32'h85EBCA77;
        h = h ^ (h >> 13);
        return h;
    endfunction

    // C ROM image: byte b of the image (C1 even, C2 odd). A bench with a real image
    // defines `NG_SPR_CROM(b) to give its byte b. Otherwise the image is hashed: each
    // group of four bytes (one half row) shares a mask, so about half the pixels are 0.
`ifdef NG_SPR_CROM
    function automatic logic [7:0] crom_byte(input logic [31:0] b);
        return `NG_SPR_CROM(b);
    endfunction
`else
    logic [31:0] crom_seed = 32'h1234_5678;
    function automatic logic [7:0] crom_byte(input logic [31:0] b);
        logic [31:0] h, m;
        h = mix(b ^ crom_seed);
        m = mix((b >> 2) ^ ~crom_seed);
        return h[7:0] & m[15:8];
    endfunction
`endif

    // MAME draw_pixel: romaddr = code << 8 | row << 4 | x.
    function automatic logic [3:0] ref_pix(input logic [19:0] code, input logic [3:0] row,
                                            input logic [3:0] x);
        logic [31:0] ra, src;
        logic [2:0]  bit_n;
        logic [7:0]  b0, b1, b2, b3;
        ra    = {4'd0, code, row, x};
        src   = ((ra & ~32'hFF) >> 1) | (((ra & 32'h8) ^ 32'h8) << 3) | ((ra & 32'hF0) >> 2);
        bit_n = x[2:0];
        b0 = crom_byte(src + 0);
        b1 = crom_byte(src + 1);
        b2 = crom_byte(src + 2);
        b3 = crom_byte(src + 3);
        return {b3[bit_n], b1[bit_n], b2[bit_n], b0[bit_n]};
    endfunction

    // The C ROM port's row: [31:0] bytes $40 + 4 row .. +3, [63:32] bytes 4 row .. +3.
    function automatic logic [63:0] crom_row(input logic [23:0] a);
        logic [31:0] base;
        logic [63:0] r;
        base = {1'b0, a[23:4], 7'd0} + {26'd0, a[3:0], 2'd0};
        for (int i = 0; i < 4; i++) begin
            r[8*i +: 8]      = crom_byte(base + 32'h40 + i);
            r[32 + 8*i +: 8] = crom_byte(base + i);
        end
        return r;
    endfunction

    //-----------------------------------------------------------------------------------
    // Reference (MAME, all 96 slots)
    //-----------------------------------------------------------------------------------
    logic [7:0]  lo_tab [0:65535];
    localparam logic [15:0] ZOOM_X [0:15] = '{
        16'h0080, 16'h0880, 16'h0888, 16'h2888, 16'h288A, 16'h2A8A, 16'h2AAA, 16'hAAAA,
        16'hAAEA, 16'hBAEA, 16'hBAEB, 16'hBBEB, 16'hBBEF, 16'hFBEF, 16'hFBFF, 16'hFFFF };

    // ngdevkit zoom-rom.py: level n holds the first n + 1 offsets of a fixed order,
    // listed in increasing order and padded with 255.
    task automatic build_lo();
        int ilist [8] = '{8, 12, 10, 14, 9, 13, 11, 15};
        int jlist [4] = '{0, 16, -8, 8};
        int klist [8] = '{0, -128, 64, -64, 32, -96, 96, -32};
        bit chosen [256];
        int level = 0, n;
        for (int v = 0; v < 256; v++) chosen[v] = 0;
        foreach (ilist[a]) foreach (jlist[b]) foreach (klist[c]) begin
            chosen[128 + ilist[a] + jlist[b] + klist[c]] = 1;
            n = 0;
            for (int v = 0; v < 256; v++) lo_tab[level*256 + v] = 8'hFF;
            for (int v = 0; v < 256; v++) if (chosen[v]) begin lo_tab[level*256 + n] = 8'(v); n++; end
            level++;
        end
    endtask

    function automatic bit ref_on(input int s, input int y, input int rows);
        return (rows == 0) || (rows >= 32) || (((s - y) & 'h1FF) < rows * 16);
    endfunction

    int ref_list [96];
    int ref_cnt;
    logic [11:0] ref_buf [320];
    int ref_drawn;                              // Slots drawn on the line

    task automatic ref_line(input int s);
        ref_parse(s);
        ref_draw(s);
    endtask

    // parse_sprites
    task automatic ref_parse(input int s);
        int y, rows, yc;
        y = 0; rows = 0; ref_cnt = 0;
        for (int n = 0; n < 381 && ref_cnt < 96; n++) begin
            yc = `NG_SPR_FAST(11'h200 + n);
            if (!yc[6]) begin y = 'h200 - (yc >> 7); rows = yc & 'h3F; end
            if (rows != 0 && ref_on(s, y, rows)) begin ref_list[ref_cnt] = n; ref_cnt++; end
        end
    endtask

    // draw_sprites, every slot
    task automatic ref_draw(input int s);
        int y, rows, x, zx, zy, e, yc, zc, sl, zl, inv, b, sy, tile, off, k, p, src;
        logic [15:0] attr;
        logic [19:0] code;
        logic [3:0]  col;
        for (int i = 0; i < 320; i++) ref_buf[i] = 12'd0;
        y = 0; x = 0; rows = 0; zy = 0; zx = 0; ref_drawn = 0;
        for (int i = 0; i < 96; i++) begin
            e  = (i < ref_cnt) ? ref_list[i] : 0;
            yc = `NG_SPR_FAST(11'h200 + e);
            zc = `NG_SPR_FAST(e);
            if (yc[6]) begin
                x  = (x + zx + 1) & 'h1FF;
                zx = (zc >> 8) & 'hF;
            end
            else begin
                y    = 'h200 - (yc >> 7);
                x    = `NG_SPR_FAST(11'h400 + e) >> 7;
                zy   = zc & 'hFF;
                zx   = (zc >> 8) & 'hF;
                rows = yc & 'h3F;
            end
            if (x >= 'h140 && x <= 'h1F0) continue;
            if (!ref_on(s, y, rows)) continue;
            ref_drawn++;
            sl  = (s - y) & 'h1FF;
            zl  = sl & 'hFF;
            inv = (sl >> 8) & 1;
            if (inv) zl = zl ^ 'hFF;
            if (rows > 'h20) begin
                zl = zl % ((zy + 1) << 1);
                if (zl > zy) begin
                    zl  = ((zy + 1) << 1) - 1 - zl;
                    inv = !inv;
                end
            end
            b    = lo_tab[(zy << 8) | zl];
            sy   = b & 'hF;
            tile = b >> 4;
            if (inv) begin sy = sy ^ 'hF; tile = tile ^ 'h1F; end
            off  = (e << 6) | (tile << 1);
            attr = `NG_SPR_SLOW(off + 1);
            code = {attr[7:4], `NG_SPR_SLOW(off)};
            if (!`NG_SPR_AA_OFF) begin
                if (attr[3])      code[2:0] = `NG_SPR_AA;
                else if (attr[2]) code[1:0] = 2'(`NG_SPR_AA);
            end
            if (attr[1]) sy = sy ^ 'hF;
            k = 0;
            for (int j = 0; j < 16; j++) begin
                if (ZOOM_X[zx][15 - j]) begin
                    src = attr[0] ? 15 - j : j;
                    col = ref_pix(code, 4'(sy), 4'(src));
                    p   = (x + k) & 'h1FF;
                    if (col != 0 && p < 320) ref_buf[p] = {attr[15:8], col};
                    k++;
                end
            end
        end
    endtask

