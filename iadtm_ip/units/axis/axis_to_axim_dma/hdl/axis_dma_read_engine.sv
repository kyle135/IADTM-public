//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axis_dma_read_engine.sv
//  Module:      axis_dma_read_engine
//  Description:
//      AXI4 read-burst engine for the read-back path of axis_to_axim_dma (USE_READ = 1).
//      One burst of (read_length + 1) beats is read from read_addr and written into a
//      FIFO, from which axis_dma_stream_out sends it on the AXI-Stream master.
//
//      AXI behavior: ARVALID is raised without waiting for ARREADY and held until it is
//      accepted. RREADY is high while the burst is running and the FIFO has room, so a
//      full FIFO (a slow stream consumer) stalls the R channel instead of losing a beat.
//      The burst ends when beat arlen has been accepted; the engine counts the beats and
//      does not depend on RLAST.
//
//      TLAST (USE_TLAST = 1): read_tlast is sampled with read_start; when set, the final
//      beat of the burst is marked as the end of the packet (fifo_wlast), so one packet
//      may span several bursts. With USE_TLAST = 0, fifo_wlast is held low.
//
//      Response: read_resp is OKAY (2'b00) when no beat of the burst carried an error, or
//      the RRESP of the first beat that did (SLVERR 2'b10, DECERR 2'b11; bit 1 set = an
//      error). EXOKAY is treated as OKAY. Every beat, including one with an error, is
//      still written to the FIFO and sent on the stream, so the stream keeps its length;
//      software checks read_resp before trusting the data.
//
//      read_busy is high from an accepted start until the last beat is in the FIFO;
//      read_done is its complement (high when idle), so its rising edge marks completion.
//      The stream side may still be sending the burst when read_done rises. A start while
//      busy is ignored. read_resp is valid while read_done is high and clears when the
//      next burst starts.
//---------------------------------------------------------------------------------------
`default_nettype none
module axis_dma_read_engine
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      AXA = 32,            // Address bus width in bits
    parameter integer      AXL =  8,            // Burst length bus width in bits
    parameter integer      AXS =  3,            // Burst size bus width in bits
    parameter integer      AXT =  2,            // Burst type bus width in bits
    parameter integer      AXD = 64,            // Data bus width in bits
    parameter integer      AXR =  2,            // Response bus width in bits
    parameter integer      USE_TLAST = 0        // 1 = mark the final beat of a packet
)  (//------------------------------------------//---------------------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            clk,                 // AXI Memory-Mapped clock
    input  wire            rst_n,               // Reset (active-low, asynchronous)
    //------------------------------------------//---------------------------------------
    // FIFO write interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            fifo_wena,           // FIFO write enable
    output wire [AXD-1:0]  fifo_wdata,          // FIFO write data
    output wire            fifo_wlast,          // TLAST flag of fifo_wdata (USE_TLAST)
    input  wire            fifo_full,           // FIFO full
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [AXA-1:0]  read_addr,           // Burst base address
    input  wire            read_start,          // Start a burst (ignored while busy)
    input  wire [AXL-1:0]  read_length,         // Burst length in beats minus one (ARLEN)
    input  wire            read_tlast,          // End the packet with this burst (USE_TLAST)
    output wire            read_busy,           // Burst in progress
    output wire            read_done,           // Idle; rising edge = burst complete
    output reg  [AXR-1:0]  read_resp,           // First error RRESP of the burst, else OKAY
    //------------------------------------------//---------------------------------------
    // AXI Read Address Channel                 // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [AXA-1:0]  m_axim_araddr,       // Read address
    output wire [AXL-1:0]  m_axim_arlen,        // Read burst length
    output wire [AXS-1:0]  m_axim_arsize,       // Read burst size
    output wire [AXT-1:0]  m_axim_arburst,      // Read burst type
    output wire            m_axim_arvalid,      // Read address valid
    input  wire            m_axim_arready,      // Read address ready
    //------------------------------------------//---------------------------------------
    // AXI Read Data Channel                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [AXD-1:0]  m_axim_rdata,        // Read data
    input  wire [AXR-1:0]  m_axim_rresp,        // Read response
    input  wire            m_axim_rlast,        // Last beat of the burst (not used)
    input  wire            m_axim_rvalid,       // Read data valid
    output wire            m_axim_rready        // Read data ready
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam [AXT-1:0] AXI_BURST_TYPE_INCR = 2'b01;
    localparam [AXS-1:0] AXI_BURST_SIZE      = AXS'($clog2(AXD/8));

    typedef enum logic {
        S_IDLE,                                 // Waiting for read_start
        S_DATA                                  // Address and data phase
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t         r_state;
    reg  [AXA-1:0]  r_araddr;                   // Latched burst address
    reg  [AXL-1:0]  r_arlen;                    // Latched burst length
    reg             r_ar_pend;                  // AR not yet accepted
    reg  [AXL-1:0]  r_beat_cnt;                 // Beats accepted on R
    reg             r_tlast;                    // This burst ends the packet

    wire            w_rready    = (r_state == S_DATA) && !fifo_full;
    wire            w_accept    = m_axim_rvalid && w_rready;
    wire            w_last_beat = (r_beat_cnt == r_arlen);

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign fifo_wena      = w_accept;
    assign fifo_wdata     = m_axim_rdata;
    assign fifo_wlast     = (USE_TLAST != 0) && r_tlast && w_last_beat;
    assign read_busy      = (r_state != S_IDLE);
    assign read_done      = (r_state == S_IDLE);

    assign m_axim_araddr  = r_araddr;
    assign m_axim_arlen   = r_arlen;
    assign m_axim_arsize  = AXI_BURST_SIZE;
    assign m_axim_arburst = AXI_BURST_TYPE_INCR;
    assign m_axim_arvalid = r_ar_pend;
    assign m_axim_rready  = w_rready;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : ENGINE
        if (!rst_n) begin
            r_state    <= S_IDLE;
            r_araddr   <= '0;
            r_arlen    <= '0;
            r_ar_pend  <= 1'b0;
            r_beat_cnt <= '0;
            r_tlast    <= 1'b0;
            read_resp  <= '0;
        end else begin
            if (m_axim_arready) r_ar_pend <= 1'b0;

            case (r_state)
                S_IDLE: begin
                    if (read_start) begin
                        r_araddr   <= read_addr;
                        r_arlen    <= read_length;
                        r_ar_pend  <= 1'b1;
                        r_beat_cnt <= '0;
                        r_tlast    <= read_tlast;
                        read_resp  <= '0;
                        r_state    <= S_DATA;
                    end
                end

                S_DATA: begin
                    if (w_accept) begin
                        r_beat_cnt <= r_beat_cnt + 1'b1;
                        if (m_axim_rresp[AXR-1] && !read_resp[AXR-1]) read_resp <= m_axim_rresp;
                        if (w_last_beat) r_state <= S_IDLE;
                    end
                end

                default: r_state <= S_IDLE;
            endcase
        end
    end : ENGINE

    // m_axim_rlast is not needed: the beat count ends the burst.
    wire unused_r = &{1'b0, m_axim_rlast};

endmodule : axis_dma_read_engine
`default_nettype wire
