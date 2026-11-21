//---------------------------------------------------------------------------------------
// File Name: ps1_spu.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 SPU (Sound Processing Unit)
//      24-voice ADPCM synthesizer with its own dedicated 512 KB sound RAM
//      (private to this module, not shared with ps1_ram). Registers live at
//      0x1F801C00-0x1F801FFF and are 16 bits wide. The CPU bus reaches this block
//      as a word address and byte enables: lanes 0-1 are the halfword at +0, lanes
//      2-3 the one at +2, so a halfword access touches one register and a word
//      access two (as the PS1 splits a 32-bit access into two 16-bit ones).
//
//      Reference: https://github.com/stenzek/duckstation/tree/master/src/core
//      (voice/ADSR/reverb register layouts, see DuckStation's spu.cpp/.h)
//
//      Until Gate 6 the registers are a plain file: each of the 512 halfwords
//      reads back what was last written (0 from power-up; reset does not clear
//      them), except SPUSTAT (0x1F801DAE), which is read only and reads SPUCNT's
//      bits 5-0 (the current mode; psx-spx says they follow SPUCNT "a bit
//      delayed", here at once) and 0 above. A byte write changes its own byte.
//      Sound, the sound RAM, transfers and the interrupt are not modeled, and
//      every other output holds its inactive level. An access commits on its
//      first cycle and is acknowledged on its second, as ps1_ram's are.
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
    input  wire  [ 9:2] i_adr,          // Word offset from 0x1F801C00
    input  wire  [31:0] i_wdat,         // Write data (+2 halfword in lanes 2-3)
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data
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

    // SPUCNT is the halfword at +2 of word 0x6A (0x1F801DAA), SPUSTAT at +2 of 0x6B
    localparam logic [7:0] SPUCNT_WORD  = 8'h6A;
    localparam logic [7:0] SPUSTAT_WORD = 8'h6B;

    // One byte-wide memory per lane, as in ps1_ram, so the file maps to block RAM
    logic [ 7:0] r_mem0 [0:255];
    logic [ 7:0] r_mem1 [0:255];
    logic [ 7:0] r_mem2 [0:255];
    logic [ 7:0] r_mem3 [0:255];
    logic [ 5:0] r_mode;                // SPUCNT bits 5-0, for SPUSTAT

    wire         w_access = i_sel && (i_we || i_re);
    wire         w_commit = w_access && !o_ack;
    wire         w_write  = w_commit && i_we;
    wire         w_status = (i_adr == SPUSTAT_WORD);

    // Inputs the placeholder ignores
    wire w_unused = &{1'b0, i_dma_wr, i_dma_wdat, i_cdda_l, i_cdda_r, i_cdda_valid};

    initial begin
        for (int i = 0; i < 256; i++) begin
            r_mem0[i] = 8'd0;
            r_mem1[i] = 8'd0;
            r_mem2[i] = 8'd0;
            r_mem3[i] = 8'd0;
        end
    end

    // Acknowledge from the second cycle of an access; SPUSTAT's mode follows SPUCNT
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_ack  <= 1'b0;
            r_mode <= 6'd0;
        end else begin
            o_ack <= w_access;
            if (w_write && i_adr == SPUCNT_WORD && i_byte_en[2]) begin
                r_mode <= i_wdat[21:16];
            end
        end
    end

    // The file: SPUSTAT's halfword is read only and reads the mode
    always_ff @(posedge i_clk) begin
        if (w_write && i_byte_en[0]) r_mem0[i_adr] <= i_wdat[ 7: 0];
        if (w_write && i_byte_en[1]) r_mem1[i_adr] <= i_wdat[15: 8];
        if (w_write && i_byte_en[2] && !w_status) r_mem2[i_adr] <= i_wdat[23:16];
        if (w_write && i_byte_en[3] && !w_status) r_mem3[i_adr] <= i_wdat[31:24];
        if (w_commit && i_re) begin
            o_rdat <= {w_status ? {10'd0, r_mode} : {r_mem3[i_adr], r_mem2[i_adr]},
                       r_mem1[i_adr], r_mem0[i_adr]};
        end
    end

    assign o_dma_req   = 1'b0;
    assign o_aud_l     = 16'd0;
    assign o_aud_r     = 16'd0;
    assign o_aud_valid = 1'b0;
    assign o_irq       = 1'b0;

endmodule : ps1_spu
`default_nettype wire
