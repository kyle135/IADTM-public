//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_arb.sv
//  Module:      ss_arb
//  Description:
//      Round-robin grant of one request-and-ready port to N masters (Gate 7 step 2: the
//      SCSP's sound RAM and registers, each shared by the B-bus, the 68000 and the
//      SCSP's DMA). A free port goes at once (o_gnt is combinational) to the requester
//      after the one served last; the grant then stays until the port's ready ends the
//      cycle, so the port sees one master's cycle unchanged while it waits. A master
//      whose request goes away while it holds the grant (the 68000 put in reset) frees
//      the port on the next clock. The port's request is |(o_gnt & i_req).
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_arb
#(  parameter int N = 3                         // masters
)
(   input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire  [N-1:0]  i_req,                // each master's request
    input  wire           i_ready,              // the port's cycle ends
    output logic [N-1:0]  o_gnt                 // who has the port (one-hot or none)
);
    logic [N-1:0] r_own;                        // the master holding the port
    logic [N-1:0] r_last;                       // the master served last

    always_comb begin
        o_gnt = r_own;
        if (r_own == '0) begin
            // the first requester after r_last, going round
            o_gnt = '0;
            for (int s = N; s >= 1; s--) begin       // s = 1 is checked last: it wins
                for (int j = 0; j < N; j++)
                    if (r_last[j] && i_req[(j + s) % N]) o_gnt = N'(1) << ((j + s) % N);
            end
            if (r_last == '0) begin                  // nobody served yet: lowest index
                for (int i = N - 1; i >= 0; i--)
                    if (i_req[i]) o_gnt = N'(1) << i;
            end
        end
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_own  <= '0;
            r_last <= '0;
        end else if (|(o_gnt & i_req) && i_ready) begin
            r_own  <= '0;
            r_last <= o_gnt;
        end else if (|(o_gnt & i_req)) r_own <= o_gnt;
        else                           r_own <= '0;  // the request went away
    end
endmodule
`default_nettype wire
