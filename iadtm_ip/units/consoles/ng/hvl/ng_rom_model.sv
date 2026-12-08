//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_rom_model.sv
//  Module:      ng_rom_model
//  Description:
//      Behavioral ROM of DW-bit words with a registered read of the current address
//      (block-RAM timing), for the ng benches. The image is a $readmemh file of words,
//      named by the plusarg PLUSARG if given, else by INIT_FILE. With PATTERN = 1, the
//      words the image does not set hold pattern(index). For 16-bit words that is the
//      low 16 bits of the index with index bits 19-16 XORed into bits 15-12, so every
//      word of a 2 MiB ROM differs from the words a decode or mirroring error could put
//      in its place. For bytes (DW = 8, the M ROM) it is index bits 7-0 XOR 15-8 XOR
//      18-16, which gives each bank of every NEO-ZMC window a different last byte.
//
//  Date:        2026-11-08
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_rom_model
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer AW        = 16,           // Word address width
    parameter integer DW        = 16,           // Word width: 16, or 8 for the M ROM
    parameter         INIT_FILE = "",           // $readmemh image ("" = none)
    parameter         PLUSARG   = "",           // Plusarg naming an image, e.g. "SROM"
    parameter bit     PATTERN   = 1'b0          // 1: fill with pattern() when no image
)  (//------------------------------------------//---------------------------------------
    // ROM port                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Clock
    input  wire  [AW-1:0] i_adr,                // Word address
    output logic [DW-1:0] o_dat                 // Data, one clock after the address
);

    logic [DW-1:0] r_mem [0:(1<<AW)-1];         // ROM image

    function automatic logic [DW-1:0] pattern(input logic [31:0] w);
        if (DW == 8) pattern = DW'(w[7:0] ^ w[15:8] ^ {5'd0, w[18:16]});
        else         pattern = DW'(w[15:0] ^ {w[19:16], 12'h000});
    endfunction

    initial begin : LOAD
        string path;
        path = INIT_FILE;
        if (PLUSARG != "") void'($value$plusargs({PLUSARG, "=%s"}, path));
        for (int i = 0; i < (1 << AW); i++) r_mem[i] = PATTERN ? pattern(i) : '0;
        if (path != "") begin
            $display("[ng_rom_model] loading %s", path);
            $readmemh(path, r_mem);
        end
    end : LOAD

    always_ff @(posedge i_clk) begin : READ
        o_dat <= r_mem[i_adr];
    end : READ

endmodule : ng_rom_model
`default_nettype wire
