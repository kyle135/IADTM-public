//---------------------------------------------------------------------------------------
// File Name: ps1_cdrom.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 CD-ROM Controller (SD-card-backed)
//      There is no physical Sony CD-ROM mechanism here. Instead, a disc
//      image (raw BIN/ISO sectors) is read from an SD card over SPI and fed
//      through the same register/DMA/IRQ/CD-audio interfaces the real
//      CD-ROM controller exposes at 0x1F801800-0x1F801803, so the rest of
//      the system (CPU driver code, DMA3, SPU CD-audio mixing) is unaware
//      of the substitution. This is the same approach used by most
//      FPGA/retro-console reimplementations that swap the disc drive for an
//      SD card or flash image.
//
//      CPU side : 4 byte-wide, INDEX-multiplexed registers (status/command/
//                 parameter FIFO/response FIFO/data FIFO/interrupt enable-
//                 flag, depending on the current index - see the "PS1
//                 CD-ROM I/O Ports" section of the reference below).
//      Disc side: SPI master to a physical SD card, reading raw sectors out
//                 of a disc-image file on the card (FAT32 file offset or
//                 raw partition offset resolved by the same block that
//                 drives o_sd_*; sector caching/parsing lives inside this
//                 module once implemented).
//
//      Reference: https://github.com/stenzek/duckstation/tree/master/src/core
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_cdrom
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire  [ 1:0] i_adr,          // Byte offset from 0x1F801800 (register 0-3)
    input  wire  [ 7:0] i_wdat,         // Write data
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [ 7:0] o_rdat,         // Read data
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // DMA3 (CDROM) sector readout      // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_dma_rd,       // DMA read strobe, consumes next word from sector buffer
    output logic [31:0] o_dma_rdat,     // Sector data word for DMA readout
    output logic        o_dma_req,      // Sector buffer has data ready for DMA
    //----------------------------------//-----------------------------------------------
    // CD digital audio (to SPU mixer)  // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire  [15:0] o_cdda_l,       // Left channel CD-DA sample (signed)
    output wire  [15:0] o_cdda_r,       // Right channel CD-DA sample (signed)
    output wire         o_cdda_valid,   // Sample-rate strobe (44.1 kHz)
    //----------------------------------//-----------------------------------------------
    // SD card (SPI mode)               // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_sd_sclk,      // SPI clock
    output wire         o_sd_mosi,      // SPI data out to card
    input  wire         i_sd_miso,      // SPI data in from card
    output wire         o_sd_cs_n,      // SPI chip select (active low)
    input  wire         i_sd_cd_n,      // Card-detect switch (active low, card present)
    //----------------------------------//-----------------------------------------------
    // Interrupt                        // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_irq           // CD-ROM interrupt request (IRQ2, active high)
);

endmodule : ps1_cdrom
`default_nettype wire
