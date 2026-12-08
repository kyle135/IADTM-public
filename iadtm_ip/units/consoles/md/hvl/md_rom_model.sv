//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_rom_model.sv
//  Module:      md_rom_model
//  Description:
//      Behavioral cartridge ROM of 16-bit words with a registered read of the current
//      address (block-RAM timing), for the md benches. The image is a $readmemh file of
//      words, named by the plusarg PLUSARG if given, else by INIT_FILE. Every word the
//      image does not set holds pattern(index): index bits 15-0 with bits 20-16 XORed
//      into bits 15-11, so every word of the 4 MiB space differs from the words a decode
//      error could put in its place.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md_rom_model
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer AW        = 21,           // Word address width (21: 4 MiB)
    parameter         INIT_FILE = "",           // $readmemh image ("" = none)
    parameter         PLUSARG   = ""            // Plusarg naming an image, e.g. "ROM"
)  (//------------------------------------------//---------------------------------------
    // ROM port                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Clock
    input  wire  [AW-1:0] i_adr,                // Word address
    output logic [15:0]   o_dat                 // Data, one clock after the address
);

    logic [15:0] r_mem [0:(1<<AW)-1];           // ROM image

    function automatic logic [15:0] pattern(input logic [31:0] w);
        pattern = w[15:0] ^ {w[20:16], 11'h000};
    endfunction

    initial begin : LOAD
        string path;
        path = INIT_FILE;
        if (PLUSARG != "") void'($value$plusargs({PLUSARG, "=%s"}, path));
        for (int i = 0; i < (1 << AW); i++) r_mem[i] = pattern(i);
        if (path != "") begin
            $display("[md_rom_model] loading %s", path);
            $readmemh(path, r_mem);
        end
    end : LOAD

    always_ff @(posedge i_clk) begin : READ
        o_dat <= r_mem[i_adr];
    end : READ

endmodule : md_rom_model
`default_nettype wire
