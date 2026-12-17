// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Reference decode of the SH-2 external space, written from Sega's SCU User's Manual
//  (ST-97-R5), figures 1.3 and 1.5, as plain ranges, independent of ss_map's code. The
//  manual's sound and VDP1 regions are split as ss_map splits them (see its header).
//  No mirrors: ref_ofs is the address minus the window's base.
//---------------------------------------------------------------------------------------
`ifndef SS_MAP_REF_SVH
`define SS_MAP_REF_SVH

typedef struct { int unsigned lo, hi, size; logic [4:0] rgn; } ss_ref_win_t;

function automatic ss_ref_win_t ref_win(input int unsigned a);
    // {base, last byte, rgn}; size is the window's length (no mirror)
    int unsigned t [20][3] = '{
        '{32'h000_0000, 32'h007_FFFF, SS_RGN_BIOS},
        '{32'h010_0000, 32'h010_007F, SS_RGN_SMPC},
        '{32'h018_0000, 32'h018_FFFF, SS_RGN_BACKUP},
        '{32'h020_0000, 32'h02F_FFFF, SS_RGN_WRAML},
        '{32'h100_0000, 32'h100_0003, SS_RGN_MINIT},
        '{32'h180_0000, 32'h180_0003, SS_RGN_SINIT},
        '{32'h200_0000, 32'h3FF_FFFF, SS_RGN_CS0},
        '{32'h400_0000, 32'h4FF_FFFF, SS_RGN_CS1},
        '{32'h500_0000, 32'h57F_FFFF, SS_RGN_DUMMY},
        '{32'h580_0000, 32'h58F_FFFF, SS_RGN_CS2},
        '{32'h5A0_0000, 32'h5A7_FFFF, SS_RGN_SNDRAM},
        '{32'h5B0_0000, 32'h5B0_0EE3, SS_RGN_SCSP},
        '{32'h5C0_0000, 32'h5C7_FFFF, SS_RGN_VDP1_VRAM},
        '{32'h5C8_0000, 32'h5CB_FFFF, SS_RGN_VDP1_FB},
        '{32'h5D0_0000, 32'h5D0_0017, SS_RGN_VDP1_REG},
        '{32'h5E0_0000, 32'h5E7_FFFF, SS_RGN_VDP2_VRAM},
        '{32'h5F0_0000, 32'h5F0_0FFF, SS_RGN_VDP2_CRAM},
        '{32'h5F8_0000, 32'h5F8_011F, SS_RGN_VDP2_REG},
        '{32'h5FE_0000, 32'h5FE_00CF, SS_RGN_SCU},
        '{32'h600_0000, 32'h60F_FFFF, SS_RGN_WRAMH}};
    ss_ref_win_t w;
    w = '{0, 0, 1, SS_RGN_NONE};
    foreach (t[i])
        if (a >= t[i][0] && a <= t[i][1]) begin
            // MINIT, SINIT and the dummy area carry no offset
            if (t[i][2] == SS_RGN_MINIT || t[i][2] == SS_RGN_SINIT || t[i][2] == SS_RGN_DUMMY)
                w = '{t[i][0], t[i][1], 1, 5'(t[i][2])};
            else
                w = '{t[i][0], t[i][1], t[i][1] - t[i][0] + 1, 5'(t[i][2])};
        end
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
