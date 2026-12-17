//---------------------------------------------------------------------------------------
// File Name: ps1_spu_ram.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 SPU sound RAM
//      WORDS 16-bit halfwords (262,144: the PS1's 512 KB), addressed by halfword; a
//      smaller WORDS keeps the low address bits, so addresses wrap. One port: a write,
//      or a synchronous read (data the cycle after i_re, held otherwise). Its own module
//      so a board can put it in external memory. Contents start at 0; reset does not
//      clear them.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_spu_ram
#(
    parameter int WORDS = 262144        // halfwords held (a power of two)
)
(
    input  wire         i_clk,
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    input  wire  [17:0] i_addr,         // Halfword address
    input  wire  [15:0] i_wdat,         // Write data
    output logic [15:0] o_rdat          // Read data, the cycle after i_re
);

    localparam int AW = $clog2(WORDS);

    logic [15:0] r_mem [0:WORDS-1];

    initial begin
        for (int i = 0; i < WORDS; i++) r_mem[i] = 16'd0;
    end

    wire  [AW-1:0] w_addr = i_addr[AW-1:0];

    always_ff @(posedge i_clk) begin
        if (i_we)      r_mem[w_addr] <= i_wdat;
        else if (i_re) o_rdat <= r_mem[w_addr];
    end

endmodule : ps1_spu_ram
`default_nettype wire
