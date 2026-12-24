//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_async_fifo.sv
//  Module:      qk7_async_fifo
//  Description:
//      Dual-clock FIFO of 2^A words for the memory port (qk7_hp_port), made for latency:
//      the Gray pointer is a register that steps on the same edge as the data goes in,
//      and the word at the head is on o_rdat as soon as o_valid is high (distributed RAM,
//      read at once). A word is seen two to three read clocks after the write edge. The
//      library's fifo_asynchronous takes two clocks more (a pointer register behind the
//      counter, a registered read), which the consoles would pay on every memory access.
//      With EARLY = 1 the read side's first synchroniser flop takes the pointer on the
//      falling edge, half a read clock sooner: for the way back to a console's clock (30 to
//      60 MHz), where half a period (8 ns or more) is still time enough for a metastable
//      flop to settle. A word is then seen one and a half to two and a half clocks later.
//      o_wused is the write side's view of the words held: never too low.
//      With QK7_CDC_SKEW defined (benches only) each bit of a pointer reaches the other
//      clock after a random delay of its own (hvl/qk7_cdc_skew.sv).
//      Constraints: a maximum delay of one fast period between the two clocks, both ways
//      (ddr3_port.xdc), which also bounds the skew between a Gray pointer's bits.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_async_fifo
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int         D = 8,                // Width in bits
    parameter int         A = 3,                // Depth, log 2 (2 or more)
    parameter bit         EARLY = 1'b0          // Synchronise from the falling read edge
)  (//------------------------------------------//---------------------------------------
    // Write side                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wclk,
    input  wire           i_wrst_n,             // Active-low synchronous reset
    input  wire           i_wr,                 // Write (ignored when full)
    input  wire  [D-1:0]  i_wdat,
    output wire           o_full,
    output wire  [A:0]    o_wused,              // Words held, as the write side sees it
    //------------------------------------------//---------------------------------------
    // Read side                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rclk,
    input  wire           i_rrst_n,             // Active-low synchronous reset
    input  wire           i_rd,                 // Take the word on o_rdat
    output wire  [D-1:0]  o_rdat,               // The head, while o_valid
    output wire           o_valid
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    (* ram_style = "distributed" *)
    logic [D-1:0]         r_mem [0:(1 << A)-1];
    logic [A:0]           r_wbin;               // Write pointer, binary and Gray
    logic [A:0]           r_wgray;
    logic [A:0]           r_rbin;               // Read pointer, binary and Gray
    logic [A:0]           r_rgray;
    (* ASYNC_REG = "TRUE" *)
    logic [A:0]           r_wgray_meta;         // r_wgray in the read clock
    (* ASYNC_REG = "TRUE" *)
    logic [A:0]           r_wgray_sync;
    (* ASYNC_REG = "TRUE" *)
    logic [A:0]           r_rgray_meta;         // r_rgray in the write clock
    (* ASYNC_REG = "TRUE" *)
    logic [A:0]           r_rgray_sync;

    // Combinational signals
    logic [A:0]           c_wbin_next;
    logic [A:0]           c_rbin_next;
    logic [A:0]           c_rbin_sync;          // r_rgray_sync, binary
    wire  [A:0]           c_wgray_seen;         // What the first synchroniser flops see
    wire  [A:0]           c_rgray_seen;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : GRAY_TO_BINARY
        c_rbin_sync[A] = r_rgray_sync[A];
        for (int i = A - 1; i >= 0; i--)
            c_rbin_sync[i] = c_rbin_sync[i+1] ^ r_rgray_sync[i];
    end : GRAY_TO_BINARY

    assign o_wused     = r_wbin - c_rbin_sync;
    assign o_full      = o_wused[A];
    assign o_valid     = (r_rgray != r_wgray_sync);
    assign o_rdat      = r_mem[r_rbin[A-1:0]];
`ifdef QK7_CDC_SKEW
    qk7_cdc_skew #(.W(A+1)) u_wskew (.i_d(r_wgray), .o_q(c_wgray_seen));
    qk7_cdc_skew #(.W(A+1)) u_rskew (.i_d(r_rgray), .o_q(c_rgray_seen));
`else
    assign c_wgray_seen = r_wgray;
    assign c_rgray_seen = r_rgray;
`endif
    assign c_wbin_next = r_wbin + (A+1)'(i_wr && !o_full);
    assign c_rbin_next = r_rbin + (A+1)'(i_rd && o_valid);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_wclk) if (i_wr && !o_full) r_mem[r_wbin[A-1:0]] <= i_wdat;

    always_ff @(posedge i_wclk) begin : WRITE_SIDE
        if (!i_wrst_n) begin
            r_wbin       <= '0;
            r_wgray      <= '0;
            r_rgray_meta <= '0;
            r_rgray_sync <= '0;
        end
        else begin
            r_wbin       <= c_wbin_next;
            r_wgray      <= c_wbin_next ^ (c_wbin_next >> 1);
            r_rgray_meta <= c_rgray_seen;
            r_rgray_sync <= r_rgray_meta;
        end
    end : WRITE_SIDE

    always_ff @(posedge i_rclk) begin : READ_SIDE
        if (!i_rrst_n) begin
            r_rbin       <= '0;
            r_rgray      <= '0;
            r_wgray_sync <= '0;
        end
        else begin
            r_rbin       <= c_rbin_next;
            r_rgray      <= c_rbin_next ^ (c_rbin_next >> 1);
            r_wgray_sync <= r_wgray_meta;
        end
    end : READ_SIDE

    // The first synchroniser flop needs no reset: r_wgray, which it follows, has one.
    generate
        if (EARLY) begin : GEN_EARLY
            always_ff @(negedge i_rclk) r_wgray_meta <= c_wgray_seen;
        end : GEN_EARLY
        else begin : GEN_USUAL
            always_ff @(posedge i_rclk) r_wgray_meta <= c_wgray_seen;
        end : GEN_USUAL
    endgenerate

endmodule : qk7_async_fifo
`default_nettype wire
