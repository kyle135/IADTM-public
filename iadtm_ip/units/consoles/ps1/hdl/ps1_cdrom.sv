//---------------------------------------------------------------------------------------
// File Name: ps1_cdrom.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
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
//
//      The CPU bus reaches this block as one word (0x1F801800) and byte enables;
//      each enabled lane is an access to the register at that offset, all with the
//      index as it was before the access (a word access acts on all four).
//      Until Gate 8 executes commands, the registers that need none behave as on
//      the PS1 (psx-spx "CD-ROM Controller I/O Ports"):
//        0x1F801800       index (bits 0-1, R/W) and status (R): bit 3 parameter
//                         FIFO empty, bit 4 parameter FIFO not full; the rest 0
//                         (no XA-ADPCM, no response, no data, not busy)
//        0x1F801802.0     parameter FIFO (W): counts up to 16 bytes, the bytes
//                         themselves are dropped until there are commands to read
//                         them
//        0x1F801802.1     interrupt enable (W, bits 0-4)
//        0x1F801803.0/.2  interrupt enable (R), bits 5-7 read 1
//        0x1F801803.1     interrupt flags (W): a 1 in bits 0-4 acknowledges, bit 6
//                         empties the parameter FIFO
//        0x1F801803.1/.3  interrupt flags (R), bits 5-7 read 1; no command sets
//                         one yet
//      The response and data FIFOs read 0 (psx-spx: the response FIFO is padded
//      with 00h); the command register, the request register and the audio volume
//      registers take writes and do nothing yet. An access commits on its first
//      cycle and is acknowledged on its second. The SD card, DMA, CD audio and the
//      interrupt (flags AND enables, so never yet) are otherwise inactive.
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
    input  wire  [31:0] i_wdat,         // Write data (register n in lane n)
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables (lane n = 0x1F801800 + n)
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data (register n in lane n)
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

    logic [ 1:0] r_index;               // register bank for offsets 1-3
    logic [ 4:0] r_params;              // bytes in the parameter FIFO (0-16)
    logic [ 4:0] r_int_enable;
    logic [ 4:0] r_int_flags;           // only acknowledged until commands set them

    wire         w_access = i_sel && (i_we || i_re);
    wire         w_commit = w_access && !o_ack;
    wire         w_write  = w_commit && i_we;
    wire  [ 7:0] w_status = {3'b000, r_params != 5'd16, r_params == 5'd0, 1'b0, r_index};
    wire  [ 7:0] w_int_reg = {3'b111, r_index[0] ? r_int_flags : r_int_enable};

    // Inputs the placeholder ignores (lane 1 carries commands and volumes)
    wire w_unused = &{1'b0, i_wdat[31], i_wdat[29], i_wdat[23:21], i_wdat[15:2], i_byte_en[1],
                      i_dma_rd, i_sd_miso, i_sd_cd_n};

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_ack        <= 1'b0;
            o_rdat       <= 32'd0;
            r_index      <= 2'd0;
            r_params     <= 5'd0;
            r_int_enable <= 5'd0;
            r_int_flags  <= 5'd0;
        end else begin
            o_ack <= w_access;
            if (w_commit && i_re) begin
                o_rdat <= {w_int_reg, 8'h00, 8'h00, w_status};
            end
            if (w_write) begin
                if (i_byte_en[0]) begin
                    r_index <= i_wdat[1:0];
                end
                if (i_byte_en[2] && r_index == 2'd0 && r_params != 5'd16) begin
                    r_params <= r_params + 5'd1;
                end
                if (i_byte_en[2] && r_index == 2'd1) begin
                    r_int_enable <= i_wdat[20:16];
                end
                if (i_byte_en[3] && r_index == 2'd1) begin
                    r_int_flags <= r_int_flags & ~i_wdat[28:24];
                    if (i_wdat[30]) begin
                        r_params <= 5'd0;
                    end
                end
            end
        end
    end

    // Idle SD card: deselected, SPI clock low (mode 0), MOSI high
    assign o_dma_rdat   = 32'd0;
    assign o_dma_req    = 1'b0;
    assign o_cdda_l     = 16'd0;
    assign o_cdda_r     = 16'd0;
    assign o_cdda_valid = 1'b0;
    assign o_sd_sclk    = 1'b0;
    assign o_sd_mosi    = 1'b1;
    assign o_sd_cs_n    = 1'b1;
    assign o_irq        = |(r_int_flags & r_int_enable);

endmodule : ps1_cdrom
`default_nettype wire
