//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sky130_sram_models.sv
//  Description:
//      Simulation models of the two OpenRAM macros cache_sram_1r1w uses, with the macros'
//      own names and signal ports. Not synthesizable; the synthesis build sees the stubs in
//      syn/blackbox_stubs.sv instead.
//
//      As in OpenRAM's models, inputs are taken on the rising edge and the access follows the
//      falling edge. They are stricter where the hardware promises nothing:
//        - a read port's output is wrong (inverted, and changed every cycle) from the rising
//          edge until the falling edge of a cycle that reads, and stays wrong without a read;
//        - memory starts with random contents;
//        - reading an address in the cycle that writes it stops the simulation.
//      SRAM_MODEL_EARLY does the access on the rising edge instead, for icache_4kb_tb and
//      dcache_4kb_tb, which look at the caches' outputs before or on the falling edge. The
//      other two checks, and wrong data after a cycle without a read, stay.
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none

module sky130_sram_model #(
    parameter int AW = 8
) (
    input  wire           clk0, csb0, web0,
    input  wire  [3:0]    wmask0,
    input  wire  [AW-1:0] addr0,
    input  wire  [31:0]   din0,
    output logic [31:0]   dout0,
    input  wire           clk1, csb1,
    input  wire  [AW-1:0] addr1,
    output logic [31:0]   dout1
);
    logic [31:0]   mem [0:(1<<AW)-1];
    logic          r_csb0 = 1'b1, r_web0 = 1'b1, r_csb1 = 1'b1;
    logic [3:0]    r_wmask0;
    logic [AW-1:0] r_addr0, r_addr1;
    logic [31:0]   r_din0;

    initial for (int i = 0; i < (1 << AW); i++) mem[i] = $urandom;

    always @(posedge clk0) begin
        r_csb0   <= csb0;
        r_web0   <= web0;
        r_wmask0 <= wmask0;
        r_addr0  <= addr0;
        r_din0   <= din0;
        dout0    <= ~dout0 ^ 32'h1;
`ifdef SRAM_MODEL_EARLY
        if (!csb0 && web0)  dout0 <= mem[addr0];
        if (!csb0 && !web0) for (int b = 0; b < 4; b++) if (wmask0[b]) mem[addr0][8*b +: 8] <= din0[8*b +: 8];
`endif
    end

    always @(posedge clk1) begin
        r_csb1  <= csb1;
        r_addr1 <= addr1;
        dout1   <= ~dout1 ^ 32'h1;
`ifdef SRAM_MODEL_EARLY
        if (!csb1) dout1 <= mem[addr1];
`endif
        if (!csb0 && !web0 && !csb1 && addr0 == addr1)
            $fatal(1, "FAIL: %m reads and writes address %0h in one cycle", addr0);
    end

`ifndef SRAM_MODEL_EARLY
    always @(negedge clk0) if (!r_csb0) begin
        if (r_web0) dout0 <= mem[r_addr0];
        else for (int b = 0; b < 4; b++) if (r_wmask0[b]) mem[r_addr0][8*b +: 8] <= r_din0[8*b +: 8];
    end

    always @(negedge clk1) if (!r_csb1) dout1 <= mem[r_addr1];
`endif
endmodule : sky130_sram_model

module sky130_sram_1kbyte_1rw1r_32x256_8 (
    input  wire        clk0, csb0, web0,
    input  wire [3:0]  wmask0,
    input  wire [7:0]  addr0,
    input  wire [31:0] din0,
    output wire [31:0] dout0,
    input  wire        clk1, csb1,
    input  wire [7:0]  addr1,
    output wire [31:0] dout1
);
    sky130_sram_model #(.AW(8)) u_model (.*);
endmodule : sky130_sram_1kbyte_1rw1r_32x256_8

module sky130_sram_2kbyte_1rw1r_32x512_8 (
    input  wire        clk0, csb0, web0,
    input  wire [3:0]  wmask0,
    input  wire [8:0]  addr0,
    input  wire [31:0] din0,
    output wire [31:0] dout0,
    input  wire        clk1, csb1,
    input  wire [8:0]  addr1,
    output wire [31:0] dout1
);
    sky130_sram_model #(.AW(9)) u_model (.*);
endmodule : sky130_sram_2kbyte_1rw1r_32x512_8
`default_nettype wire
