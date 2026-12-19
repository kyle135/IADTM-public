// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_mmc2.svh
//  Description:
//      The MMC2 (mapper 9) state that nes_mapper9 passes to the renderer, packed on one
//      bus as nes_mmc5.svh does for the MMC5: the four 4 KB CHR bank registers and an
//      active flag. The renderer holds the two latches, which its own pattern fetches
//      set, and picks a bank per table. All zero for every other mapper.
//---------------------------------------------------------------------------------------
`ifndef NES_MMC2_SVH
`define NES_MMC2_SVH
`define NES_MMC2_W       21
`define NES_MMC2_FD0     4:0       // Table $0000 while latch 0 is $FD ($B000)
`define NES_MMC2_FE0     9:5       // Table $0000 while latch 0 is $FE ($C000)
`define NES_MMC2_FD1     14:10     // Table $1000 while latch 1 is $FD ($D000)
`define NES_MMC2_FE1     19:15     // Table $1000 while latch 1 is $FE ($E000)
`define NES_MMC2_ACTIVE  20
`endif
