//---------------------------------------------------------------------------------------
// File Name: ps1_vram.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 GPU VRAM
//      1024 x ROWS 16-bit pixels (ROWS = 512: the PS1's 1 MB), addressed {y, x}; a
//      smaller ROWS keeps the low y bits, so rows wrap at ROWS (a board build that
//      cannot hold 1 MB on chip, such as the ZedBoard GPU demo). Port A is the GPU's:
//      a write, or a synchronous read (read data the cycle after i_re, held otherwise;
//      ps1_gpu never asks for both in one cycle, and a write wins). Port B is the
//      scan-out's read, on its own clock. Its own module so a board can put it in
//      external memory; on chip, 1 MB is 256 RAMB36 (the unit's default
//      synthesis leaves it out). Contents start at 0 and reset does not clear them.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_vram
#(
    parameter int ROWS = 512            // 512, 256, 128, ...: VRAM rows held
)
(
    input  wire         i_clk,          // System clock (port A)
    input  wire         i_we,           // Write enable
    input  wire  [18:0] i_waddr,        // Write address {y, x}
    input  wire  [15:0] i_wdat,         // Write data
    input  wire         i_re,           // Read enable
    input  wire  [18:0] i_raddr,        // Read address {y, x}
    output logic [15:0] o_rdat,         // Read data, the cycle after i_re
    input  wire         i_vclk,         // Scan-out clock (port B)
    input  wire  [18:0] i_vaddr,        // Scan-out read address {y, x}, every cycle
    output logic [15:0] o_vdat          // Scan-out read data, the cycle after i_vaddr
);

    localparam int YBITS = $clog2(ROWS);
    localparam int DEPTH = 1024 * ROWS;

    // No block RAM cascades: Vivado 2024.2 once drove address bit 15 of a cascaded RAMB36
    // pair from different signals, which its own DRC (REQP-1962) then refused. The
    // tiles are the same; the halves are picked by a LUT multiplexer instead.
    (* cascade_height = 1 *) logic [15:0] r_mem [0:DEPTH-1];

    initial begin
        for (int i = 0; i < DEPTH; i++) r_mem[i] = 16'd0;
    end

    wire  [YBITS+9:0] w_aaddr = i_we ? {i_waddr[10 +: YBITS], i_waddr[9:0]}
                                     : {i_raddr[10 +: YBITS], i_raddr[9:0]};
    wire  [YBITS+9:0] w_baddr = {i_vaddr[10 +: YBITS], i_vaddr[9:0]};

    always_ff @(posedge i_clk) begin
        if (i_we)      r_mem[w_aaddr] <= i_wdat;
        else if (i_re) o_rdat <= r_mem[w_aaddr];
    end

    always_ff @(posedge i_vclk) begin
        o_vdat <= r_mem[w_baddr];
    end

endmodule : ps1_vram
`default_nettype wire
