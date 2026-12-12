//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_cdblock.sv
//  Module:      ss_cdblock
//  Description:
//      CD block (decision D2): the host interface the SH-2s see on A-bus CS2 (HIRQ,
//      HIRQ mask, CR1-CR4, the data transfer port), driven by our own firmware on
//      mips32_1, with sector movement from the disc image and CD audio in RTL. The disc
//      is a raw image on the SD card with a TOC header (as on the TurboDuo); the board
//      reads sectors for it. The 512 KB sector buffer is outside the module on one memory
//      port (the board puts it in DDR).
//
//      Gate 0: the port list. Host registers read 0 and there is no disc; mips32_1 and
//      the firmware arrive at Gate 10 (Gate 3 adds the "no disc" status the BIOS needs).
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_cdblock
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_cd_on,              // SMPC CDON
    //------------------------------------------//---------------------------------------
    // Host port (A-bus CS2)                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Cycle request
    input  wire  [19:0]   i_ofs,                // Offset in CS2
    input  wire           i_we,                 // Write
    input  wire  [3:0]    i_be,                 // Byte enables
    input  wire  [31:0]   i_wdat,               // Write data
    output logic          o_ready,              // Cycle done
    output logic [31:0]   o_rdat,               // Read data
    output logic          o_irq,                // A-bus interrupt (HIRQ & mask)
    //------------------------------------------//---------------------------------------
    // Disc image (sector reads, board side)    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_sec_req,            // Read one 2352-byte sector
    output logic [31:0]   o_sec_lba,            // Sector in the image
    input  wire           i_sec_ack,            // Request taken
    input  wire           i_sec_valid,          // One byte of the sector
    input  wire  [7:0]    i_sec_dat,            // Sector byte
    input  wire           i_sec_done,           // Sector complete
    input  wire           i_disc_present,       // An image with a valid header
    //------------------------------------------//---------------------------------------
    // Sector buffer port                       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,            // Cycle request
    output logic [18:0]   o_mem_adr,            // Byte address
    output logic          o_mem_we,             // Write
    output logic [1:0]    o_mem_be,             // Byte enables (16-bit)
    output logic [15:0]   o_mem_wdat,           // Write data
    input  wire           i_mem_ready,          // Cycle done
    input  wire  [15:0]   i_mem_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // CD audio out (to the SCSP's EXTS)        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cdda_ce,            // One 44.1 kHz stereo sample
    output logic [15:0]   o_cdda_l,             // Left
    output logic [15:0]   o_cdda_r              // Right
);
    assign o_ready    = i_req;
    assign o_rdat     = '0;
    assign o_irq      = 1'b0;
    assign o_sec_req  = 1'b0;
    assign o_sec_lba  = '0;
    assign o_mem_req  = 1'b0;
    assign o_mem_adr  = '0;
    assign o_mem_we   = 1'b0;
    assign o_mem_be   = '0;
    assign o_mem_wdat = '0;
    assign o_cdda_ce  = 1'b0;
    assign o_cdda_l   = '0;
    assign o_cdda_r   = '0;

    wire unused = &{1'b0, i_clk, i_rst_n, i_cd_on, i_ofs, i_we, i_be, i_wdat,
                    i_sec_ack, i_sec_valid, i_sec_dat, i_sec_done, i_disc_present,
                    i_mem_ready, i_mem_rdat};
endmodule
`default_nettype wire
