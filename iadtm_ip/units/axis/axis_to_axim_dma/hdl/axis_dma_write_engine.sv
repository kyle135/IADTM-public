//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axis_dma_write_engine.sv
//  Module:      axis_dma_write_engine
//  Description:
//      AXI4 write-burst engine for axis_to_axim_dma. One burst of (write_length + 1) beats
//      is written to write_addr from a FIFO whose read data is registered (the data of a
//      read appears the clock after fifo_rena, as the asynchronous FIFO delivers it).
//
//      AXI behavior: AWVALID is raised without waiting for AWREADY and held until it is
//      accepted; write data may be offered before the address is accepted; WLAST marks
//      beat awlen. The burst ends when BVALID arrives.
//
//      TLAST (USE_TLAST = 1): the FIFO carries a last flag with each word (fifo_rlast).
//        - Completion: a TLAST word on the final beat ends the burst normally and sets
//          write_tlast.
//        - Early termination: a TLAST word before the final beat ends the packet. The
//          AXI burst length cannot shrink once AW is issued, so the remaining beats are
//          sent with WSTRB = 0 (memory is not modified) and WLAST on the final beat.
//          write_beats reports the number of data beats actually transferred.
//        - No TLAST within the burst: the burst completes at write_length with
//          write_tlast = 0 and the packet continues in the next burst.
//      With USE_TLAST = 0, fifo_rlast is ignored and every burst moves write_length + 1
//      words.
//
//      TKEEP: fifo_rkeep is the TKEEP of the word in fifo_rdata and drives WSTRB on data
//      beats, so only the bytes the stream kept are written (a partial last beat leaves
//      the rest of its memory word unchanged). Padding beats have WSTRB = 0. The top
//      level ties fifo_rkeep to all ones when TKEEP is not carried (USE_TKEEP = 0).
//
//      Response: write_resp is the BRESP of the burst (OKAY 2'b00, EXOKAY 2'b01, SLVERR
//      2'b10, DECERR 2'b11; bit 1 set = the slave reported an error). The burst
//      completes on any response; an error is reported, not retried.
//
//      write_busy is high from an accepted start until the response; write_done is its
//      complement (high when idle), so its rising edge marks completion. A start while
//      busy is ignored. write_beats, write_tlast and write_resp are valid while
//      write_done is high and clear when the next burst starts.
//---------------------------------------------------------------------------------------
`default_nettype none
module axis_dma_write_engine
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      AXA = 32,            // Address bus width in bits
    parameter integer      AXL =  8,            // Burst length bus width in bits
    parameter integer      AXS =  3,            // Burst size bus width in bits
    parameter integer      AXT =  2,            // Burst type bus width in bits
    parameter integer      AXD = 64,            // Data bus width in bits
    parameter integer      AXB = AXD/8,         // Byte strobe bus width in bits
    parameter integer      AXR =  2,            // Response bus width in bits
    parameter integer      USE_TLAST = 0        // 1 = TLAST-aware completion and early termination
)  (//------------------------------------------//---------------------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            clk,                 // AXI Memory-Mapped clock
    input  wire            rst_n,               // Reset (active-low, asynchronous)
    //------------------------------------------//---------------------------------------
    // FIFO read interface (registered read data) // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            fifo_rena,           // FIFO read enable
    input  wire [AXD-1:0]  fifo_rdata,          // FIFO read data (valid the clock after fifo_rena)
    input  wire            fifo_rlast,          // TLAST flag of fifo_rdata (USE_TLAST)
    input  wire [AXB-1:0]  fifo_rkeep,          // TKEEP of fifo_rdata (all ones without TKEEP)
    input  wire            fifo_empty,          // FIFO empty
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [AXA-1:0]  write_addr,          // Burst base address
    input  wire            write_start,         // Start a burst (ignored while busy)
    input  wire [AXL-1:0]  write_length,        // Burst length in beats minus one (AWLEN)
    output wire            write_busy,          // Burst in progress
    output wire            write_done,          // Idle; rising edge = burst complete
    output reg  [AXL:0]    write_beats,         // Data beats transferred (excludes padding)
    output reg             write_tlast,         // Burst ended on a TLAST beat
    output reg  [AXR-1:0]  write_resp,          // BRESP of the burst (bit 1 = error)
    //------------------------------------------//---------------------------------------
    // AXI Write Address Channel                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [AXA-1:0]  m_axim_awaddr,       // Write address
    output wire [AXL-1:0]  m_axim_awlen,        // Write burst length
    output wire [AXS-1:0]  m_axim_awsize,       // Write burst size
    output wire [AXT-1:0]  m_axim_awburst,      // Write burst type
    output wire            m_axim_awvalid,      // Write address valid
    input  wire            m_axim_awready,      // Write address ready
    //------------------------------------------//---------------------------------------
    // AXI Write Data Channel                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            m_axim_wready,       // Write data ready
    output wire            m_axim_wvalid,       // Write data valid
    output wire            m_axim_wlast,        // Last beat of the burst
    output wire [AXD-1:0]  m_axim_wdata,        // Write data
    output wire [AXB-1:0]  m_axim_wstrb,        // Write byte strobes
    //------------------------------------------//---------------------------------------
    // AXI Write Response Channel               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [AXR-1:0]  m_axim_bresp,        // Write response
    input  wire            m_axim_bvalid,       // Write response valid
    output wire            m_axim_bready        // Write response ready
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam [AXT-1:0] AXI_BURST_TYPE_INCR = 2'b01;
    localparam [AXS-1:0] AXI_BURST_SIZE      = AXS'($clog2(AXB));

    typedef enum logic [1:0] {
        S_IDLE,                                 // Waiting for write_start
        S_DATA,                                 // Address and data phase
        S_RESP                                  // Waiting for the write response
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t         r_state;
    reg  [AXA-1:0]  r_awaddr;                   // Latched burst address
    reg  [AXL-1:0]  r_awlen;                    // Latched burst length
    reg             r_aw_pend;                  // AW not yet accepted
    reg  [AXL-1:0]  r_beat_cnt;                 // Beats sent on W
    reg  [AXL:0]    r_fetch_cnt;                // Words read from the FIFO
    reg             r_word_v;                   // fifo_rdata holds a word not yet sent
    reg             r_padding;                  // TLAST seen: send zero-strobe beats

    wire            w_pad_beat = r_padding;
    wire            w_wvalid   = (r_state == S_DATA) && (r_word_v || r_padding);
    wire            w_accept   = w_wvalid && m_axim_wready;
    wire            w_last_beat = (r_beat_cnt == r_awlen);
    wire            w_word_last = (USE_TLAST != 0) && r_word_v && fifo_rlast;
    // Read the next word only when none is held (or the held one is leaving), more words
    // are due, and the held word is not the end of the packet.
    wire            w_can_fetch = (r_state == S_DATA) && !r_padding && !fifo_empty &&
                                  (r_fetch_cnt <= {1'b0, r_awlen}) &&
                                  (!r_word_v || w_accept) && !w_word_last;

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign fifo_rena      = w_can_fetch;
    assign write_busy     = (r_state != S_IDLE);
    assign write_done     = (r_state == S_IDLE);

    assign m_axim_awaddr  = r_awaddr;
    assign m_axim_awlen   = r_awlen;
    assign m_axim_awsize  = AXI_BURST_SIZE;
    assign m_axim_awburst = AXI_BURST_TYPE_INCR;
    assign m_axim_awvalid = r_aw_pend;

    assign m_axim_wvalid  = w_wvalid;
    assign m_axim_wlast   = w_wvalid && w_last_beat;
    assign m_axim_wdata   = w_pad_beat ? {AXD{1'b0}} : fifo_rdata;
    assign m_axim_wstrb   = w_pad_beat ? {AXB{1'b0}} : fifo_rkeep;
    assign m_axim_bready  = (r_state == S_RESP);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : ENGINE
        if (!rst_n) begin
            r_state     <= S_IDLE;
            r_awaddr    <= '0;
            r_awlen     <= '0;
            r_aw_pend   <= 1'b0;
            r_beat_cnt  <= '0;
            r_fetch_cnt <= '0;
            r_word_v    <= 1'b0;
            r_padding   <= 1'b0;
            write_beats <= '0;
            write_tlast <= 1'b0;
            write_resp  <= '0;
        end else begin
            if (m_axim_awready) r_aw_pend <= 1'b0;

            case (r_state)
                S_IDLE: begin
                    if (write_start) begin
                        r_awaddr    <= write_addr;
                        r_awlen     <= write_length;
                        r_aw_pend   <= 1'b1;
                        r_beat_cnt  <= '0;
                        r_fetch_cnt <= '0;
                        r_word_v    <= 1'b0;
                        r_padding   <= 1'b0;
                        write_beats <= '0;
                        write_tlast <= 1'b0;
                        write_resp  <= '0;
                        r_state     <= S_DATA;
                    end
                end

                S_DATA: begin
                    // Word fetch: the data shows up next clock
                    if (w_can_fetch) begin
                        r_fetch_cnt <= r_fetch_cnt + 1'b1;
                        r_word_v    <= 1'b1;
                    end else if (w_accept && !r_padding) begin
                        r_word_v    <= 1'b0;
                    end
                    // Beat accepted on W
                    if (w_accept) begin
                        r_beat_cnt <= r_beat_cnt + 1'b1;
                        if (!r_padding) begin
                            write_beats <= write_beats + 1'b1;
                            if (w_word_last) begin
                                write_tlast <= 1'b1;
                                if (!w_last_beat) r_padding <= 1'b1;
                            end
                        end
                        if (w_last_beat) r_state <= S_RESP;
                    end
                end

                S_RESP: begin
                    if (m_axim_bvalid) begin
                        write_resp <= m_axim_bresp;
                        r_state    <= S_IDLE;
                    end
                end

                default: r_state <= S_IDLE;
            endcase
        end
    end : ENGINE


endmodule : axis_dma_write_engine
`default_nettype wire
