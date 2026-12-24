//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_sync_fifo.sv
//  Module:      qk7_sync_fifo
//  Description:
//      One-clock FIFO of 2^A words in distributed RAM for the memory port. The head is
//      on o_rdat while o_valid is high, from the clock after its write.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_sync_fifo
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int         D = 8,                // Width in bits
    parameter int         A = 4                 // Depth, log 2
)  (//------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Write and read                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write (never when full)
    input  wire  [D-1:0]  i_wdat,
    input  wire           i_rd,                 // Take the head (never when empty)
    output wire  [D-1:0]  o_rdat,
    output wire           o_valid,
    output wire  [A:0]    o_used                // Words held
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    (* ram_style = "distributed" *)
    logic [D-1:0]         r_mem [0:(1 << A)-1];
    logic [A:0]           r_wptr;
    logic [A:0]           r_rptr;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_rdat  = r_mem[r_rptr[A-1:0]];
    assign o_valid = (r_wptr != r_rptr);
    assign o_used  = r_wptr - r_rptr;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) if (i_wr) r_mem[r_wptr[A-1:0]] <= i_wdat;

    always_ff @(posedge i_clk) begin : POINTERS
        if (!i_rst_n) begin
            r_wptr <= '0;
            r_rptr <= '0;
        end
        else begin
            r_wptr <= r_wptr + (A+1)'(i_wr);
            r_rptr <= r_rptr + (A+1)'(i_rd);
        end
    end : POINTERS

    // synthesis translate_off
    always_ff @(posedge i_clk) if (i_rst_n) begin
        if (i_wr && o_used[A]) $error("qk7_sync_fifo %m: write when full");
        if (i_rd && !o_valid)  $error("qk7_sync_fifo %m: read when empty");
    end
    // synthesis translate_on

endmodule : qk7_sync_fifo
`default_nettype wire
