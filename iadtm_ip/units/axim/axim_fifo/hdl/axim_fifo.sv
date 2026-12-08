//---------------------------------------------------------------------------------------
//  Company:     It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_fifo.sv
//  Module:      axim_fifo
//  Description: AXI4 read master that moves one INCR burst into a FIFO write port.
//
//               A start pulse (sampled while idle) latches the address and length and
//               raises ARVALID, which holds until ARREADY. Each R beat is written to the
//               FIFO in the clock it is accepted: RREADY is high only while the FIFO has
//               room, so a full FIFO stalls the R channel instead of losing a beat. The
//               burst ends on beat ARLEN (counted; RLAST is not needed) and the unit
//               returns to idle. ARSIZE is the full data width. RRESP is captured: the
//               first error response of the burst is held on m_axim_read_resp until
//               the next start.
//
//               Until 2026-12-07 (BUG-075) this raised ARVALID only in a clock where
//               ARREADY was already high and dropped it a clock later whether or not
//               it had been accepted; kept RREADY high while the FIFO was full, so
//               beats were written into a full FIFO; could miss the RLAST beat while
//               the FIFO was full and hang; and drove ARSIZE as 8 bytes for any width.
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_fifo
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Descriptions
    //---------------------------------------//------------------------------------------
    parameter integer     AXI =  1,          // ID width (not used: single-ID master)
    parameter integer     AXA = 32,          // Address bus width in bits
    parameter integer     AXL =  8,          // Burst length bus width in bits
    parameter integer     AXS =  3,          // Burst size bus width in bits
    parameter integer     AXT =  2,          // Burst type bus width in bits
    parameter integer     AXP =  3,          // Protection flags width (not used)
    parameter integer     AXC =  3,          // Cache flags width (not used)
    parameter integer     AXD = 64,          // Data bus width in bits
    parameter integer     AXB = AXD/8,       // Byte strobe width (sets ARSIZE)
    parameter integer     AXR =  2           // Response width
)  (//---------------------------------------//------------------------------------------
    // Clock and reset                       // Descriptions
    //---------------------------------------//------------------------------------------
    input  wire           m_axim_clk,        // AXI clock
    input  wire           m_axim_rst_n,      // AXI reset, active low (asynchronous)
    //---------------------------------------//------------------------------------------
    // Control                               // Descriptions
    //---------------------------------------//------------------------------------------
    input  wire [AXA-1:0] m_axim_read_addr,  // Burst base address (aligned to AXD)
    input  wire [AXL-1:0] m_axim_read_length,// Burst length in beats minus one (ARLEN)
    input  wire           m_axim_read_start, // Start pulse, sampled while idle
    output wire           m_axim_read_busy,  // High from an accepted start to the last beat
    output wire           m_axim_read_done,  // Idle level (complement of busy)
    output reg  [AXR-1:0] m_axim_read_resp,  // First error RRESP of the last burst, else OKAY
    //---------------------------------------//------------------------------------------
    // AXI4 read channels                    // Descriptions
    //---------------------------------------//------------------------------------------
    output reg  [AXA-1:0] m_axim_araddr,     // Read address
    output reg  [AXL-1:0] m_axim_arlen,      // Read length
    output wire [AXS-1:0] m_axim_arsize,     // Read burst size (full width)
    output wire [AXT-1:0] m_axim_arburst,    // Read burst type (INCR)
    output reg            m_axim_arvalid,    // Read address valid
    input  wire           m_axim_arready,    // Read address ready
    input  wire [AXD-1:0] m_axim_rdata,      // Read data
    input  wire [AXR-1:0] m_axim_rresp,      // Read response
    input  wire           m_axim_rlast,      // Read last (not used; beats are counted)
    input  wire           m_axim_rvalid,     // Read data valid
    output wire           m_axim_rready,     // Read data ready
    //---------------------------------------//------------------------------------------
    // FIFO write port                       // Descriptions
    //---------------------------------------//------------------------------------------
    output wire           fifo_wena,         // FIFO write enable (one per accepted R beat)
    output wire [AXD-1:0] fifo_wdata,        // FIFO write data
    input  wire           fifo_full          // FIFO full
);
    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam [AXS-1:0] SIZE_FULL  = (AXB >= 128) ? 3'd7 : (AXB >= 64) ? 3'd6 :
                                      (AXB >=  32) ? 3'd5 : (AXB >= 16) ? 3'd4 :
                                      (AXB >=   8) ? 3'd3 : (AXB >=  4) ? 3'd2 :
                                      (AXB >=   2) ? 3'd1 : 3'd0;
    localparam [AXT-1:0] BURST_INCR = 2'b01;

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    reg           r_busy;                    // A burst is in progress (AR and/or R)
    reg [AXL-1:0] r_beat;                    // Index of the next R beat
    wire          w_r_hs;                    // R beat accepted this clock
    wire          w_last_beat;               // ... and it is beat ARLEN

    assign m_axim_arsize    = SIZE_FULL;
    assign m_axim_arburst   = BURST_INCR;
    assign m_axim_rready    = r_busy & ~fifo_full;
    assign w_r_hs           = m_axim_rvalid & m_axim_rready;
    assign w_last_beat      = w_r_hs & (r_beat == m_axim_arlen);
    assign fifo_wena        = w_r_hs;
    assign fifo_wdata       = m_axim_rdata;
    assign m_axim_read_busy = r_busy;
    assign m_axim_read_done = ~r_busy;

    always @(posedge m_axim_clk or negedge m_axim_rst_n) begin
        if (~m_axim_rst_n) begin
            r_busy           <= 1'b0;
            r_beat           <= {AXL{1'b0}};
            m_axim_araddr    <= {AXA{1'b0}};
            m_axim_arlen     <= {AXL{1'b0}};
            m_axim_arvalid   <= 1'b0;
            m_axim_read_resp <= {AXR{1'b0}};
        end
        else if (!r_busy) begin
            if (m_axim_read_start) begin
                r_busy           <= 1'b1;
                r_beat           <= {AXL{1'b0}};
                m_axim_araddr    <= m_axim_read_addr;
                m_axim_arlen     <= m_axim_read_length;
                m_axim_arvalid   <= 1'b1;        // does not wait for ARREADY
                m_axim_read_resp <= {AXR{1'b0}};
            end
        end
        else begin
            if (m_axim_arvalid & m_axim_arready)
                m_axim_arvalid <= 1'b0;          // held until accepted
            if (w_r_hs) begin
                r_beat <= r_beat + 1'b1;
                if (m_axim_rresp[1] & ~m_axim_read_resp[1])
                    m_axim_read_resp <= m_axim_rresp;   // first SLVERR/DECERR
                if (w_last_beat)
                    r_busy <= 1'b0;
            end
        end
    end

endmodule : axim_fifo
`default_nettype wire
