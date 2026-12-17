//---------------------------------------------------------------------------------------
// File Name: ps1_bios.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 BIOS ROM
//      512 KB mask ROM, addressed as 131,072 x 32-bit words. Mapped at
//      KSEG1 0xBFC00000 (and its KUSEG/KSEG0 mirrors, 0x1FC00000/0x9FC00000).
//      Read-only bus slave on the CPU system bus; contents are expected to
//      be preloaded into FPGA block RAM at synthesis/programming time.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_bios
#(
    parameter BIOS_FILE = ""
)
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave, read-only)// Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire  [18:0] i_adr,          // Byte address within ROM, word-aligned (512 KB)
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data (registered, 1-cycle latency)
    output logic        o_ack           // Access-complete strobe
);

    localparam int WORDS = 131072;

    logic [31:0] r_rom [0:WORDS-1];
    wire         w_access = i_sel && i_re;
    wire [16:0]  w_word_adr = i_adr[18:2];

    initial begin
        o_rdat = 32'd0;
        o_ack  = 1'b0;
        if (BIOS_FILE != "") begin
            $readmemh(BIOS_FILE, r_rom);
        end
    end

    always_ff @(posedge i_clk) begin
        o_ack <= w_access;
        if (w_access) begin
            o_rdat <= r_rom[w_word_adr];
        end
    end

endmodule : ps1_bios
`default_nettype wire
