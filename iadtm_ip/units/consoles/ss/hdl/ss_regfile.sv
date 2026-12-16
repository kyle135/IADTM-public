//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_regfile.sv
//  Module:      ss_regfile
//  Description:
//      A device's register area as memory (Saturn Gate 3 step 3, doc/SS_GATE3.md):
//      WORDS longwords with byte enables (bit 3 = D31-D24, the big-endian first byte),
//      kept as written, so a program reads back what it wrote. The owner overrides the
//      read data of the registers that have behaviour (status, counters, versions).
//
//      The cycle: a request is taken on its first clock (a write is done then, a read
//      is registered) and ready comes on the next; the request then drops (ss_cbus ends
//      a device cycle on its ready). No reset, so the memory can be block RAM; it
//      starts at 0.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_regfile
#(  parameter int WORDS = 64,                   // longwords, a power of 2
    localparam int AW   = $clog2(WORDS)
)
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_req,                // Cycle request
    input  wire  [AW-1:0] i_idx,                // Longword index
    input  wire           i_we,                 // Write
    input  wire  [3:0]    i_be,                 // Byte enables
    input  wire  [31:0]   i_wdat,               // Write data
    output logic          o_ready,              // Cycle done (the clock after the request)
    output logic [31:0]   o_rdat                // Read data, valid with o_ready
);
    logic [31:0] r_mem [WORDS];
    logic        r_ack;

    initial begin
        r_ack = 1'b0;
        for (int n = 0; n < WORDS; n++) r_mem[n] = '0;
    end

    // always, not always_ff: the initial block above also sets these (an FPGA's
    // power-up value), which always_ff forbids
    always @(posedge i_clk) begin
        r_ack <= i_req && !r_ack;
        if (i_req && !r_ack) begin
            if (i_we) begin
                for (int k = 0; k < 4; k++)
                    if (i_be[k]) r_mem[i_idx][8*k +: 8] <= i_wdat[8*k +: 8];
            end
            o_rdat <= r_mem[i_idx];
        end
    end

    assign o_ready = r_ack;
endmodule
`default_nettype wire
