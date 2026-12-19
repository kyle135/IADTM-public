// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  s32x_map_ref.svh -- reference decode of the 32X's 68000-side map, for the s32x benches.
//  Written from the table in Sega's 32X Hardware Manual (3.1) with plain address
//  comparisons, independent of s32x_md_map's bit slicing. Included inside each bench
//  module, so it has no include guard.
//---------------------------------------------------------------------------------------

    localparam int K_MD = 0, K_CART = 1, K_VEC = 2, K_LOW = 3, K_HID = 4, K_FIX = 5,
                   K_BANK = 6, K_WOFF = 7, K_FB = 8, K_OVER = 9, K_GAP = 10, K_MARS = 11,
                   K_SYS = 12, K_VDPR = 13, K_PAL = 14, K_ROFF = 15;
    localparam int NKIND = 16;
    localparam string KNAME [NKIND] = '{
        "md's own", "cartridge, ADEN = 0", "vector ROM", "cartridge at $000100, RV = 1",
        "nothing at $000100, RV = 0", "fixed window", "banked window",
        "nothing in the windows, RV = 1", "frame buffer", "overwrite image",
        "nothing at $800000", "MARS", "system registers", "VDP registers", "palette",
        "no VDP or palette, ADEN = 0"};

    typedef struct {
        int kind;
        int off;                                // Byte offset in the cartridge, buffer, ...
    } s32x_t;

    function automatic s32x_t ref_s32x(input int adr, input bit aden, input bit rv, input int bank);
        int a;
        a = adr & 'hFFFFFE;
        ref_s32x.kind = K_MD;
        ref_s32x.off  = a;
        if (a < 'h400000) begin
            if (!aden)                  ref_s32x.kind = K_CART;
            else if (a < 'h100)         ref_s32x.kind = K_VEC;
            else                        ref_s32x.kind = rv ? K_LOW : K_HID;
        end
        else if (a >= 'h800000 && a < 'hA00000 && aden) begin
            if (a < 'h840000)           ref_s32x.kind = K_GAP;
            else if (a < 'h860000)      ref_s32x = '{K_FB, a - 'h840000};
            else if (a < 'h880000)      ref_s32x = '{K_OVER, a - 'h860000};
            else if (rv)                ref_s32x.kind = K_WOFF;
            else if (a < 'h900000)      ref_s32x = '{K_FIX, a - 'h880000};
            else                        ref_s32x = '{K_BANK, a - 'h900000 + bank * 'h100000};
        end
        else if (a >= 'hA130EC && a < 'hA130F0)
                                        ref_s32x = '{K_MARS, a - 'hA130EC};
        else if (a >= 'hA15100 && a < 'hA15180)
                                        ref_s32x = '{K_SYS, a - 'hA15100};
        else if (a >= 'hA15180 && a < 'hA15400) begin
            if (!aden)                  ref_s32x.kind = K_ROFF;
            else if (a < 'hA15200)      ref_s32x = '{K_VDPR, a - 'hA15180};
            else                        ref_s32x = '{K_PAL, a - 'hA15200};
        end
    endfunction

    function automatic bit is_rom(input int kind);
        return kind == K_CART || kind == K_LOW || kind == K_FIX || kind == K_BANK;
    endfunction
    function automatic bit is_dev(input int kind);
        return kind == K_FB || kind == K_OVER || kind == K_SYS || kind == K_VDPR || kind == K_PAL;
    endfunction

    // The vector ROM's word at byte offset off, with the H-interrupt's vector as given.
    // The routines from $C0 up, as vasm assembles them (the listing is in s32x_md_map.sv).
    localparam logic [15:0] REF_ROUTINES [32] = '{
        16'h08F9, 16'h0000, 16'h00A1, 16'h5107, 16'h1280, 16'h08B9, 16'h0000, 16'h00A1,
        16'h5107, 16'h4E75, 16'h48E7, 16'h8040, 16'h08F9, 16'h0000, 16'h00A1, 16'h5107,
        16'h227C, 16'h00A1, 16'h30F1, 16'h7007, 16'h12D8, 16'h5289, 16'h51C8, 16'hFFFA,
        16'h08B9, 16'h0000, 16'h00A1, 16'h5107, 16'h4CDF, 16'h0201, 16'h4E75, 16'h4E71};

    function automatic logic [15:0] ref_vector(input int off, input logic [31:0] hint);
        logic [31:0] v;
        int          n;
        n = off / 4;
        if (n >= 48) return REF_ROUTINES[(off - 'hC0) / 2];
        v = (n == 0) ? 32'd0 : (n == 28) ? hint : 32'('h880200 + (n - 1) * 6);
        return (off % 4 >= 2) ? v[15:0] : v[31:16];
    endfunction
