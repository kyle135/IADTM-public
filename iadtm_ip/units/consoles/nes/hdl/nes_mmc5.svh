// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_mmc5.svh
//  Description:
//      Field layout of the MMC5 (mapper 5) state bus that nes_mapper5 drives and the
//      renderer (nes_vga_bg_test) reads: everything the PPU side needs to form CHR and
//      nametable addresses. It is all zero for other mappers.
//
//        [0]        mapper 5 active
//        [2:1]      CHR mode ($5101): 0 8 KB, 1 4 KB, 2 2 KB, 3 1 KB pages
//        [3]        the background set ($5128-$512B) was written last (PPUDATA in 8x16)
//        [11:4]     nametable map ($5105), two bits per quadrant: 0/1 CIRAM page,
//                   2 ExRAM, 3 fill
//        [19:12]    fill tile ($5106)
//        [21:20]    fill attribute ($5107)
//        [23:22]    ExRAM mode ($5104)
//        [25:24]    upper CHR bits ($5130, live: extended attributes)
//        [145:26]   twelve 10-bit CHR banks, bank k at [26 + 10k +: 10]: k 0-7 the
//                   sprite set $5120-$5127, k 8-11 the background set $5128-$512B; in
//                   units of the current page size, $5130 included as written
//---------------------------------------------------------------------------------------
`ifndef NES_MMC5_SVH
`define NES_MMC5_SVH
`define NES_MMC5_W          146
`define NES_MMC5_ACTIVE     0
`define NES_MMC5_CHR_MODE   2:1
`define NES_MMC5_LAST_B     3
`define NES_MMC5_NT_MAP     11:4
`define NES_MMC5_FILL_TILE  19:12
`define NES_MMC5_FILL_ATTR  21:20
`define NES_MMC5_EXRAM_MODE 23:22
`define NES_MMC5_CHR_HI     25:24
`define NES_MMC5_BANK_LSB   26
`endif
