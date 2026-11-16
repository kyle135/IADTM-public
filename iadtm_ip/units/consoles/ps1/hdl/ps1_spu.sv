//---------------------------------------------------------------------------------------
// File Name: ps1_spu.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 SPU (Sound Processing Unit)
//      24-voice ADPCM synthesizer with its own dedicated 512 KB sound RAM
//      (private to this module, not shared with ps1_ram). Registers live at
//      0x1F801C00-0x1F801FFF and are 16 bits wide; the CPU system bus is
//      32 bits, so the top level steers halfword accesses via i_we/i_re
//      qualified by address rather than a 32-bit byte-enable.
//
//      Reference: https://github.com/stenzek/duckstation/tree/master/src/core
//      (voice/ADSR/reverb register layouts, see DuckStation's spu.cpp/.h)
//
//      Stub (BUG-047): until Gate 6 gives this block its registers, every
//      access is acknowledged a cycle later, writes are dropped, reads return 0,
//      and every output holds its inactive level.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_spu
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire  [ 9:0] i_adr,          // Byte offset from 0x1F801C00, halfword-aligned
    input  wire  [15:0] i_wdat,         // Write data
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [15:0] o_rdat,         // Read data
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // DMA4 (SPU) transfer FIFO         // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_dma_wr,       // DMA write strobe into the SPU transfer FIFO
    input  wire  [15:0] i_dma_wdat,     // DMA write data into the SPU transfer FIFO
    output logic        o_dma_req,      // Transfer FIFO ready for next DMA halfword
    //----------------------------------//-----------------------------------------------
    // CD digital audio (from ps1_cdrom)// Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire  [15:0] i_cdda_l,       // Left channel CD-DA sample (signed)
    input  wire  [15:0] i_cdda_r,       // Right channel CD-DA sample (signed)
    input  wire         i_cdda_valid,   // CD-DA sample-rate strobe (44.1 kHz)
    //----------------------------------//-----------------------------------------------
    // Audio output                     // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire  [15:0] o_aud_l,        // Left channel PCM sample (signed)
    output wire  [15:0] o_aud_r,        // Right channel PCM sample (signed)
    output wire          o_aud_valid,   // Sample-rate strobe (~44.1 kHz)
    //----------------------------------//-----------------------------------------------
    // Interrupt                        // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire          o_irq          // SPU interrupt request (IRQ9, active high)
);

    // Inputs the stub ignores
    wire w_unused = &{1'b0, i_adr, i_wdat, i_dma_wr, i_dma_wdat, i_cdda_l, i_cdda_r, i_cdda_valid};

    // Same registered acknowledgement as ps1_ram: high from the second cycle of an access
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) o_ack <= 1'b0;
        else          o_ack <= i_sel && (i_we || i_re);
    end

    assign o_rdat      = 16'd0;
    assign o_dma_req   = 1'b0;
    assign o_aud_l     = 16'd0;
    assign o_aud_r     = 16'd0;
    assign o_aud_valid = 1'b0;
    assign o_irq       = 1'b0;

endmodule : ps1_spu
`default_nettype wire
