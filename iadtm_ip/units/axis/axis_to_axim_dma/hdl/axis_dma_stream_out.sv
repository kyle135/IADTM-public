//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axis_dma_stream_out.sv
//  Module:      axis_dma_stream_out
//  Description:
//      AXI-Stream master for the read-back path of axis_to_axim_dma (USE_READ = 1). Sends
//      the words of a FIFO whose read data is registered (the data of a read appears the
//      clock after fifo_rena and holds until the next read, as the asynchronous FIFO
//      delivers it).
//
//      The word on fifo_rdata is the stream beat: TVALID is high while a fetched word has
//      not been accepted, and TDATA and TLAST hold until TREADY. The next word is fetched
//      while the current one is accepted, so the stream runs at one beat per clock while
//      the FIFO has data and the consumer is ready. No output depends combinationally on
//      TREADY.
//
//      With USE_TLAST = 0, fifo_rlast is ignored and TLAST is held low.
//---------------------------------------------------------------------------------------
`default_nettype none
module axis_dma_stream_out
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      AXD = 64,            // Data bus width in bits
    parameter integer      USE_TLAST = 0        // 1 = pass the FIFO's TLAST flag to TLAST
)  (//------------------------------------------//---------------------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            clk,                 // AXI Stream clock
    input  wire            rst_n,               // Reset (active-low, asynchronous)
    //------------------------------------------//---------------------------------------
    // FIFO read interface (registered read data) // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            fifo_rena,           // FIFO read enable
    input  wire [AXD-1:0]  fifo_rdata,          // FIFO read data (valid the clock after fifo_rena)
    input  wire            fifo_rlast,          // TLAST flag of fifo_rdata (USE_TLAST)
    input  wire            fifo_empty,          // FIFO empty
    //------------------------------------------//---------------------------------------
    // AXI Stream Master Interface              // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [AXD-1:0]  m_axis_tdata,        // Stream data
    output wire            m_axis_tlast,        // Last beat of a packet (USE_TLAST)
    output wire            m_axis_tvalid,       // Stream valid
    input  wire            m_axis_tready        // Stream ready
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg             r_word_v;                   // fifo_rdata holds a word not yet sent

    wire            w_accept    = r_word_v && m_axis_tready;
    // Read the next word when none is held or the held one is leaving
    wire            w_can_fetch = !fifo_empty && (!r_word_v || w_accept);

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign fifo_rena     = w_can_fetch;
    assign m_axis_tvalid = r_word_v;
    assign m_axis_tdata  = fifo_rdata;
    assign m_axis_tlast  = (USE_TLAST != 0) && r_word_v && fifo_rlast;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : STREAM
        if (!rst_n) begin
            r_word_v <= 1'b0;
        end else begin
            if (w_can_fetch)   r_word_v <= 1'b1;
            else if (w_accept) r_word_v <= 1'b0;
        end
    end : STREAM

endmodule : axis_dma_stream_out
`default_nettype wire
