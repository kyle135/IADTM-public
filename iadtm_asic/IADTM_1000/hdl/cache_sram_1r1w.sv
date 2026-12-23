//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        cache_sram_1r1w.sv
//  Module:      cache_sram_1r1w
//  Description:
//      One cache memory of icache_4kb or dcache_4kb (CACHE_SRAM_MACRO builds) in SKY130 SRAM
//      macros: one write port with a mask bit per byte, one synchronous read port.
//
//      The macros are OpenRAM's prebuilt 1rw1r ones from the PDK's sky130_sram_macros library.
//      Port 0 (read/write) only writes here and port 1 only reads:
//        DEPTH up to 256     one sky130_sram_1kbyte_1rw1r_32x256_8
//        DEPTH up to 512     one sky130_sram_2kbyte_1rw1r_32x512_8
//        DEPTH up to 1024    two sky130_sram_2kbyte_1rw1r_32x512_8, split on the top address bit
//      WIDTH is at most 32; unused data bits are written 0 and left open.
//
//      Timing: a macro takes its inputs on i_clk's rising edge and does the access after the
//      falling edge. So o_rdata is valid only late in the cycle after i_re, leaving half a
//      period less the macro's delay for the logic behind it, and the clock's high time counts.
//
//      The user must not read an address in the cycle that writes it (the macro does not
//      define what the read returns), and must use o_rdata only in the cycle after i_re.
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none

module cache_sram_1r1w #(
    parameter  int WIDTH = 32,                  // Data bits, 1 to 32
    parameter  int DEPTH = 256,                 // Words, a power of two from 2 to 1024
    localparam int AW    = $clog2(DEPTH)
) (
    input  wire              i_clk,
    // Write port
    input  wire              i_we,
    input  wire  [3:0]       i_wmask,           // One bit per byte of i_wdata
    input  wire  [AW-1:0]    i_waddr,
    input  wire  [WIDTH-1:0] i_wdata,
    // Read port: o_rdata answers in the next cycle
    input  wire              i_re,
    input  wire  [AW-1:0]    i_raddr,
    output logic [WIDTH-1:0] o_rdata
);

    wire [31:0] w_din = 32'(i_wdata);

    generate if (WIDTH > 32 || DEPTH > 1024) begin : g_unsupported

        $error("cache_sram_1r1w: no macro for WIDTH %0d, DEPTH %0d", WIDTH, DEPTH);

    end else if (DEPTH <= 256) begin : g_256

        wire [31:0] w_dout;
        assign o_rdata = w_dout[WIDTH-1:0];

        sky130_sram_1kbyte_1rw1r_32x256_8 u_sram (
            .clk0   ( i_clk        ),
            .csb0   ( !i_we        ),
            .web0   ( 1'b0         ),
            .wmask0 ( i_wmask      ),
            .addr0  ( 8'(i_waddr)  ),
            .din0   ( w_din        ),
            .dout0  (              ),
            .clk1   ( i_clk        ),
            .csb1   ( !i_re        ),
            .addr1  ( 8'(i_raddr)  ),
            .dout1  ( w_dout       )
        );

    end else begin : g_512

        localparam int BANKS = (DEPTH > 512) ? 2 : 1;

        wire [9:0]  w_waddr = 10'(i_waddr);
        wire [9:0]  w_raddr = 10'(i_raddr);
        wire [31:0] w_dout [0:1];
        logic       r_bank;                     // Bank read one cycle ago

        always_ff @(posedge i_clk) if (i_re) r_bank <= w_raddr[9];
        assign o_rdata = w_dout[r_bank][WIDTH-1:0];

        genvar b;
        for (b = 0; b < BANKS; b++) begin : g_bank
            sky130_sram_2kbyte_1rw1r_32x512_8 u_sram (
                .clk0   ( i_clk                              ),
                .csb0   ( !(i_we && (w_waddr[9] == 1'(b)))   ),
                .web0   ( 1'b0                               ),
                .wmask0 ( i_wmask                            ),
                .addr0  ( w_waddr[8:0]                       ),
                .din0   ( w_din                              ),
                .dout0  (                                    ),
                .clk1   ( i_clk                              ),
                .csb1   ( !(i_re && (w_raddr[9] == 1'(b)))   ),
                .addr1  ( w_raddr[8:0]                       ),
                .dout1  ( w_dout[b]                          )
            );
        end
        if (BANKS == 1) begin : g_one
            assign w_dout[1] = '0;
        end

    end endgenerate

endmodule : cache_sram_1r1w
`default_nettype wire
