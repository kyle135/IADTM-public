//---------------------------------------------------------------------------------------
// File Name: ps1_ram.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 Main RAM
//      2 MB of main system RAM, addressed as 524,288 x 32-bit words and
//      mapped at KUSEG 0x00000000 (mirrored at KSEG0/KSEG1). Acts as a
//      synchronous bus slave on the CPU system bus (see ps1.sv for the
//      shared bus signal conventions). Byte-enables allow the R3000A's
//      LB/LH/LW and SB/SH/SW instructions to perform sub-word accesses.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_ram
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire  [20:0] i_adr,          // Byte address within RAM, word-aligned (2 MB)
    input  wire  [31:0] i_wdat,         // Write data
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables for sub-word writes
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data (registered, 1-cycle latency)
    output logic        o_ack           // Access-complete strobe
);

    localparam int WORDS = 524288;

    // One byte-wide memory per lane: the form both Quartus and Vivado map to
    // block RAM with per-byte write enables.
    logic [7:0]  r_mem0 [0:WORDS-1];
    logic [7:0]  r_mem1 [0:WORDS-1];
    logic [7:0]  r_mem2 [0:WORDS-1];
    logic [7:0]  r_mem3 [0:WORDS-1];
    wire         w_access   = i_sel && (i_we || i_re);
    wire [18:0]  w_word_adr = i_adr[20:2];
    // Reset only qualifies the access: nothing is written or read while it is
    // asserted.
    wire         w_write    = i_rst_n && w_access && i_we;
    wire         w_read     = i_rst_n && w_access && i_re;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) o_ack <= 1'b0;
        else          o_ack <= w_access;
    end

    // Neither the memories nor the read register are reset, so they map to
    // block RAM.
    always_ff @(posedge i_clk) begin
        if (w_write && i_byte_en[0]) r_mem0[w_word_adr] <= i_wdat[7:0];
        if (w_write && i_byte_en[1]) r_mem1[w_word_adr] <= i_wdat[15:8];
        if (w_write && i_byte_en[2]) r_mem2[w_word_adr] <= i_wdat[23:16];
        if (w_write && i_byte_en[3]) r_mem3[w_word_adr] <= i_wdat[31:24];

        if (w_read) begin
            o_rdat <= {r_mem3[w_word_adr], r_mem2[w_word_adr],
                       r_mem1[w_word_adr], r_mem0[w_word_adr]};
        end
    end

endmodule : ps1_ram
`default_nettype wire
