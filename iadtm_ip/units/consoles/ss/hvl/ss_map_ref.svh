// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Reference decode of the SH-2 external space, written from the map table in
//  doc/SS_GATES.md as plain ranges (base, end, mirror size), independent of ss_map's
//  page compares and bit slicing. ref_ofs is (address - base) modulo the mirror size.
//---------------------------------------------------------------------------------------
`ifndef SS_MAP_REF_SVH
`define SS_MAP_REF_SVH

typedef struct { int unsigned lo, hi, size; logic [4:0] rgn; } ss_ref_win_t;

function automatic ss_ref_win_t ref_win(input int unsigned a);
    ss_ref_win_t w;
    w = '{0, 0, 1, SS_RGN_NONE};
    if      (a <= 32'h00F_FFFF)                       w = '{32'h000_0000, 32'h00F_FFFF, 32'h8_0000,  SS_RGN_BIOS};
    else if (a >= 32'h010_0000 && a <= 32'h017_FFFF)  w = '{32'h010_0000, 32'h017_FFFF, 32'h80,      SS_RGN_SMPC};
    else if (a >= 32'h018_0000 && a <= 32'h01F_FFFF)  w = '{32'h018_0000, 32'h01F_FFFF, 32'h1_0000,  SS_RGN_BACKUP};
    else if (a >= 32'h020_0000 && a <= 32'h03F_FFFF)  w = '{32'h020_0000, 32'h03F_FFFF, 32'h10_0000, SS_RGN_WRAML};
    else if (a >= 32'h100_0000 && a <= 32'h17F_FFFF)  w = '{32'h100_0000, 32'h17F_FFFF, 1,           SS_RGN_MINIT};
    else if (a >= 32'h180_0000 && a <= 32'h1FF_FFFF)  w = '{32'h180_0000, 32'h1FF_FFFF, 1,           SS_RGN_SINIT};
    else if (a >= 32'h200_0000 && a <= 32'h3FF_FFFF)  w = '{32'h200_0000, 32'h3FF_FFFF, 32'h200_0000, SS_RGN_CS0};
    else if (a >= 32'h400_0000 && a <= 32'h4FF_FFFF)  w = '{32'h400_0000, 32'h4FF_FFFF, 32'h100_0000, SS_RGN_CS1};
    else if (a >= 32'h500_0000 && a <= 32'h57F_FFFF)  w = '{32'h500_0000, 32'h57F_FFFF, 1,           SS_RGN_DUMMY};
    else if (a >= 32'h580_0000 && a <= 32'h58F_FFFF)  w = '{32'h580_0000, 32'h58F_FFFF, 32'h10_0000, SS_RGN_CS2};
    else if (a >= 32'h5A0_0000 && a <= 32'h5AF_FFFF)  w = '{32'h5A0_0000, 32'h5AF_FFFF, 32'h8_0000,  SS_RGN_SNDRAM};
    else if (a >= 32'h5B0_0000 && a <= 32'h5BF_FFFF)  w = '{32'h5B0_0000, 32'h5BF_FFFF, 32'h1000,    SS_RGN_SCSP};
    else if (a >= 32'h5C0_0000 && a <= 32'h5C7_FFFF)  w = '{32'h5C0_0000, 32'h5C7_FFFF, 32'h8_0000,  SS_RGN_VDP1_VRAM};
    else if (a >= 32'h5C8_0000 && a <= 32'h5CF_FFFF)  w = '{32'h5C8_0000, 32'h5CF_FFFF, 32'h4_0000,  SS_RGN_VDP1_FB};
    else if (a >= 32'h5D0_0000 && a <= 32'h5D7_FFFF)  w = '{32'h5D0_0000, 32'h5D7_FFFF, 32'h20,      SS_RGN_VDP1_REG};
    else if (a >= 32'h5E0_0000 && a <= 32'h5EF_FFFF)  w = '{32'h5E0_0000, 32'h5EF_FFFF, 32'h8_0000,  SS_RGN_VDP2_VRAM};
    else if (a >= 32'h5F0_0000 && a <= 32'h5F7_FFFF)  w = '{32'h5F0_0000, 32'h5F7_FFFF, 32'h1000,    SS_RGN_VDP2_CRAM};
    else if (a >= 32'h5F8_0000 && a <= 32'h5FB_FFFF)  w = '{32'h5F8_0000, 32'h5FB_FFFF, 32'h200,     SS_RGN_VDP2_REG};
    else if (a >= 32'h5FE_0000 && a <= 32'h5FE_FFFF)  w = '{32'h5FE_0000, 32'h5FE_FFFF, 32'h100,     SS_RGN_SCU};
    else if (a >= 32'h600_0000 && a <= 32'h7FF_FFFF)  w = '{32'h600_0000, 32'h7FF_FFFF, 32'h10_0000, SS_RGN_WRAMH};
    return w;
endfunction

function automatic logic [4:0] ref_rgn(input int unsigned a);
    ss_ref_win_t w = ref_win(a);
    return w.rgn;
endfunction

function automatic logic [24:0] ref_ofs(input int unsigned a);
    ss_ref_win_t w = ref_win(a);
    return 25'((a - w.lo) % w.size);
endfunction

`endif
