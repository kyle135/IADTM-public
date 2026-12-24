//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_hp_port.sv
//  Module:      qk7_hp_port
//  Description:
//      One of the memory port's two AXI3 slaves (64 bits, on the console's clock, i_aclk),
//      standing in for a Zynq S_AXI_HP port, and its crossing to the DDR3 controller's
//      user clock (i_clk). Towards qk7_hp_bridge it speaks in the controller's bursts of
//      16 bytes.
//
//      Reads: an address is cut into one to nine 16-byte commands. A command goes out
//      only when its data has a place in the read FIFO (32 words), as the controller
//      cannot be held off. The console's side sends a word's two halves as beats, a beat
//      a clock.
//      Writes: address and data cross on their own, in any order. The beats are gathered
//      into 16-byte words with a byte mask, and a write is offered only when it is all
//      there, so the controller never waits for a console's data. The answer goes back
//      when the controller has taken the write's last command (i_wr_done): the controller
//      keeps commands to one bank in order (UG586, "Reordering"), so any later read, from
//      either port, sees the write.
//      Order is AXI's: reads in order, writes in order, none between the two. IDs come
//      back as given, whatever they are. Up to 8 read and 8 write addresses and 64 write
//      beats wait in the crossing before a READY drops; behind it up to 16 writes wait for
//      their answers.
//
//      Bursts are INCR with 8-byte beats, all that the consoles use; a single beat may be
//      of any size (the lanes and strobes say which bytes). Anything else is answered with
//      SLVERR, writes nothing and sets o_err, as does a WLAST in the wrong place.
//      Address bits 31 to 28 are dropped: the DDR3 has 256 MB.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_hp_port
(   //------------------------------------------//---------------------------------------
    // AXI3 slave, 64 bits (i_aclk)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_aclk,               // [CLK] The console's clock
    input  wire           i_arst_n,             // Active-low reset, synchronous to i_aclk
    input  wire  [31:0]   i_araddr,
    input  wire  [5:0]    i_arid,
    input  wire  [3:0]    i_arlen,              // Beats - 1
    input  wire  [1:0]    i_arsize,             // 2'b11: 8 bytes a beat
    input  wire  [1:0]    i_arburst,            // 2'b01: INCR
    input  wire           i_arvalid,
    output wire           o_arready,
    output wire  [63:0]   o_rdata,
    output wire  [5:0]    o_rid,
    output wire  [1:0]    o_rresp,
    output wire           o_rlast,
    output wire           o_rvalid,
    input  wire           i_rready,
    input  wire  [31:0]   i_awaddr,
    input  wire  [5:0]    i_awid,
    input  wire  [3:0]    i_awlen,
    input  wire  [1:0]    i_awsize,
    input  wire  [1:0]    i_awburst,
    input  wire           i_awvalid,
    output wire           o_awready,
    input  wire  [63:0]   i_wdata,
    input  wire  [7:0]    i_wstrb,
    input  wire           i_wlast,
    input  wire           i_wvalid,
    output wire           o_wready,
    output wire  [5:0]    o_bid,
    output wire  [1:0]    o_bresp,
    output wire           o_bvalid,
    input  wire           i_bready,
    //------------------------------------------//---------------------------------------
    // The controller's user clock              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] ui_clk
    input  wire           i_rst_n,              // Active-low synchronous reset
    output logic          o_err,                // An access AXI or this port doesn't allow (sticky)
    //------------------------------------------//---------------------------------------
    // Read commands and their data             // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_rd_valid,
    output wire  [23:0]   o_rd_adr,             // 16-byte word
    output wire           o_rd_last,            // Last of an AXI burst
    input  wire           i_rd_ready,
    input  wire           i_rsp_valid,          // A command's data, in order; never held off
    input  wire  [127:0]  i_rsp_data,
    //------------------------------------------//---------------------------------------
    // Write words                              // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_wr_valid,           // The whole AXI burst is there
    output wire  [23:0]   o_wr_adr,
    output wire  [127:0]  o_wr_data,
    output wire  [15:0]   o_wr_mask,            // 1: leave the byte (the controller's sense)
    output wire           o_wr_last,            // Last of an AXI burst
    input  wire           i_wr_ready,
    input  wire           i_wr_done             // The controller took a burst's last command
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int CA = 3;                      // Address FIFOs: 8
    localparam int WA = 6;                      // Write-beat FIFO: 64
    localparam int RA = 5;                      // Read-word FIFO: 32
    localparam int PA = 5;                      // Gathered write words: 32
    localparam int BA = 4;                      // Write answers: 16
    localparam logic [1:0] INCR   = 2'b01;
    localparam logic [1:0] SLVERR = 2'b10;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {                     // An address, either channel
        logic             bad;                  // Not INCR of 8-byte beats
        logic [5:0]       id;
        logic [3:0]       len;
        logic [27:3]      adr;
    } adr_t;
    typedef struct packed {                     // What a read word needs to become beats
        logic             bad;
        logic [5:0]       id;
        logic             last;
        logic             hi;                   // Bits 127:64 are a beat
        logic             lo;                   // Bits 63:0 are a beat
    } tag_t;
    typedef struct packed {
        logic [23:0]      adr;
        logic             last;
        logic [15:0]      mask;
        logic [127:0]     data;
    } word_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic                 r_half;               // The head word's low beat has gone (i_aclk)
    logic [3:0]           r_rd_word;            // Word of the burst being read
    logic [RA:0]          r_rd_out;             // Read commands without data yet
    logic                 r_rd_ok;              // Room for the data of two more
    logic [3:0]           r_beat;               // Beat of the burst being gathered
    logic [63:0]          r_lo_data;            // Its low half, waiting for the high one
    logic [7:0]           r_lo_mask;
    logic [BA:0]          r_b_out;              // Writes begun and not answered
    logic                 r_b_ok;               // Room for the answers of two more
    logic [BA:0]          r_whole;              // Whole writes gathered

    // Combinational signals
    logic [4:0]           c_rd_end;             // The burst's last beat, from its word 0
    logic                 c_rd_first;
    logic                 c_rd_fin;
    logic                 c_rd_take;
    logic                 c_show_hi;            // The beat shown is the high one
    logic                 c_word_done;
    logic [4:0]           c_wr_pos;             // This beat, from its burst's word 0
    logic                 c_wr_take;
    logic                 c_wr_fin;             // The burst's last beat
    logic                 c_wr_push;
    word_t                c_word;

    // Wire / connectivity signals
    adr_t                 w_ar_in, w_ar, w_aw_in, w_aw;
    wire                  w_ar_full, w_ar_valid;
    wire                  w_aw_full, w_aw_valid;
    tag_t                 w_tag_in, w_tag, w_r_tag;
    wire  [127:0]         w_r_data;
    wire                  w_r_valid;
    wire  [RA:0]          w_r_used;
    wire                  w_w_full, w_w_valid, w_w_last;
    wire  [63:0]          w_w_data;
    wire  [7:0]           w_w_strb;
    word_t                w_word;
    wire  [PA:0]          w_p_used;
    wire  [6:0]           w_done;               // {bad, id} of the write answered
    wire  [6:0]           w_b;
    wire  [BA:0]          w_b_used;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // The console's side
    assign w_ar_in   = '{ (i_arlen != '0) && (i_arsize != 2'b11 || i_arburst != INCR),
                          i_arid, i_arlen, i_araddr[27:3] };
    assign w_aw_in   = '{ (i_awlen != '0) && (i_awsize != 2'b11 || i_awburst != INCR),
                          i_awid, i_awlen, i_awaddr[27:3] };
    assign o_arready = i_arst_n & ~w_ar_full;
    assign o_awready = i_arst_n & ~w_aw_full;
    assign o_wready  = i_arst_n & ~w_w_full;

    assign c_show_hi   = r_half | ~w_r_tag.lo;
    assign c_word_done = c_show_hi | ~w_r_tag.hi;
    assign o_rvalid    = w_r_valid;
    assign o_rdata     = c_show_hi ? w_r_data[127:64] : w_r_data[63:0];
    assign o_rid       = w_r_tag.id;
    assign o_rresp     = w_r_tag.bad ? SLVERR : 2'b00;
    assign o_rlast     = w_r_tag.last & c_word_done;
    assign o_bid       = w_b[5:0];
    assign o_bresp     = w_b[6] ? SLVERR : 2'b00;

    // Read commands
    assign c_rd_end   = 5'(w_ar.adr[3]) + 5'(w_ar.len);
    assign c_rd_first = (r_rd_word == '0);
    assign c_rd_fin   = (r_rd_word == c_rd_end[4:1]);
    assign o_rd_valid = w_ar_valid & r_rd_ok;
    assign o_rd_adr   = w_ar.adr[27:4] + 24'(r_rd_word);
    assign o_rd_last  = c_rd_fin;
    assign c_rd_take  = o_rd_valid & i_rd_ready;
    assign w_tag_in   = '{ w_ar.bad, w_ar.id, c_rd_fin, ~c_rd_fin | c_rd_end[0],
                           ~c_rd_first | ~w_ar.adr[3] };

    // Gathering a write
    assign c_wr_pos  = 5'(w_aw.adr[3]) + 5'(r_beat);
    assign c_wr_fin  = (r_beat == w_aw.len);
    assign c_wr_take = w_aw_valid & w_w_valid & ~w_p_used[PA] & (r_b_ok | (r_beat != '0));
    assign c_wr_push = c_wr_take & (c_wr_pos[0] | c_wr_fin);
    always_comb begin : GATHER
        c_word.adr  = w_aw.adr[27:4] + 24'(c_wr_pos[4:1]);
        c_word.last = c_wr_fin;
        if (c_wr_pos[0]) begin
            c_word.data = {w_w_data, r_lo_data};
            c_word.mask = {~w_w_strb, r_lo_mask};
        end
        else begin
            c_word.data = {w_w_data, w_w_data};
            c_word.mask = {8'hFF, ~w_w_strb};
        end
        if (w_aw.bad) c_word.mask = '1;
    end : GATHER

    assign o_wr_valid = (r_whole != '0);
    assign o_wr_adr   = w_word.adr;
    assign o_wr_data  = w_word.data;
    assign o_wr_mask  = w_word.mask;
    assign o_wr_last  = w_word.last;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_aclk) begin : BEATS
        if (!i_arst_n) r_half <= 1'b0;
        else if (o_rvalid && i_rready) r_half <= ~c_word_done;
    end : BEATS

    always_ff @(posedge i_clk) begin : READS
        if (!i_rst_n) begin
            r_rd_word <= '0;
            r_rd_out  <= '0;
            r_rd_ok   <= 1'b0;
        end
        else begin
            if (c_rd_take) r_rd_word <= c_rd_fin ? '0 : r_rd_word + 4'd1;
            r_rd_out <= r_rd_out + (RA+1)'(c_rd_take) - (RA+1)'(i_rsp_valid);
            // Counts everything up to the last clock; this clock and the next may each
            // add one more.
            r_rd_ok  <= (r_rd_out + w_r_used) <= (RA+1)'((1 << RA) - 2);
        end
    end : READS

    always_ff @(posedge i_clk) begin : WRITES
        if (!i_rst_n) begin
            r_beat    <= '0;
            r_lo_data <= '0;
            r_lo_mask <= '1;
            r_b_out   <= '0;
            r_b_ok    <= 1'b0;
            r_whole   <= '0;
        end
        else begin
            if (c_wr_take) begin
                r_beat <= c_wr_fin ? '0 : r_beat + 4'd1;
                if (c_wr_push) r_lo_mask <= '1;
                else begin
                    r_lo_data <= w_w_data;
                    r_lo_mask <= ~w_w_strb;
                end
            end
            r_b_out <= r_b_out + (BA+1)'(c_wr_take && r_beat == '0) - (BA+1)'(i_wr_done);
            r_b_ok  <= (r_b_out + w_b_used) <= (BA+1)'((1 << BA) - 2);
            r_whole <= r_whole + (BA+1)'(c_wr_take && c_wr_fin)
                               - (BA+1)'(o_wr_valid && i_wr_ready && w_word.last);
        end
    end : WRITES

    always_ff @(posedge i_clk) begin : ERRORS
        if (!i_rst_n) o_err <= 1'b0;
        else if ((c_rd_take && w_ar.bad) || (c_wr_take && (w_aw.bad || w_w_last != c_wr_fin)))
            o_err <= 1'b1;
    end : ERRORS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // The console's clock to the controller's
    qk7_async_fifo #(.D($bits(adr_t)), .A(CA)) u_ar_fifo
    (   .i_wclk(i_aclk), .i_wrst_n(i_arst_n), .i_wr(i_arvalid & i_arst_n), .i_wdat(w_ar_in),
        .o_full(w_ar_full), .o_wused(),
        .i_rclk(i_clk), .i_rrst_n(i_rst_n), .i_rd(c_rd_take & c_rd_fin), .o_rdat(w_ar),
        .o_valid(w_ar_valid));

    qk7_async_fifo #(.D($bits(adr_t)), .A(CA)) u_aw_fifo
    (   .i_wclk(i_aclk), .i_wrst_n(i_arst_n), .i_wr(i_awvalid & i_arst_n), .i_wdat(w_aw_in),
        .o_full(w_aw_full), .o_wused(),
        .i_rclk(i_clk), .i_rrst_n(i_rst_n), .i_rd(c_wr_take & c_wr_fin), .o_rdat(w_aw),
        .o_valid(w_aw_valid));

    qk7_async_fifo #(.D(73), .A(WA)) u_w_fifo
    (   .i_wclk(i_aclk), .i_wrst_n(i_arst_n), .i_wr(i_wvalid & i_arst_n),
        .i_wdat({i_wlast, i_wstrb, i_wdata}), .o_full(w_w_full), .o_wused(),
        .i_rclk(i_clk), .i_rrst_n(i_rst_n), .i_rd(c_wr_take),
        .o_rdat({w_w_last, w_w_strb, w_w_data}), .o_valid(w_w_valid));

    // And back
    qk7_async_fifo #(.D(128 + $bits(tag_t)), .A(RA), .EARLY(1'b1)) u_r_fifo
    (   .i_wclk(i_clk), .i_wrst_n(i_rst_n), .i_wr(i_rsp_valid), .i_wdat({w_tag, i_rsp_data}),
        .o_full(), .o_wused(w_r_used),
        .i_rclk(i_aclk), .i_rrst_n(i_arst_n), .i_rd(i_rready & c_word_done),
        .o_rdat({w_r_tag, w_r_data}), .o_valid(w_r_valid));

    qk7_async_fifo #(.D(7), .A(BA), .EARLY(1'b1)) u_b_fifo
    (   .i_wclk(i_clk), .i_wrst_n(i_rst_n), .i_wr(i_wr_done), .i_wdat(w_done),
        .o_full(), .o_wused(w_b_used),
        .i_rclk(i_aclk), .i_rrst_n(i_arst_n), .i_rd(i_bready), .o_rdat(w_b),
        .o_valid(o_bvalid));

    // In the controller's clock
    qk7_sync_fifo #(.D($bits(tag_t)), .A(RA)) u_tag_fifo
    (   .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wr(c_rd_take), .i_wdat(w_tag_in),
        .i_rd(i_rsp_valid), .o_rdat(w_tag), .o_valid(), .o_used());

    qk7_sync_fifo #(.D($bits(word_t)), .A(PA)) u_word_fifo
    (   .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wr(c_wr_push), .i_wdat(c_word),
        .i_rd(o_wr_valid & i_wr_ready), .o_rdat(w_word), .o_valid(), .o_used(w_p_used));

    qk7_sync_fifo #(.D(7), .A(BA)) u_id_fifo
    (   .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wr(c_wr_take & c_wr_fin),
        .i_wdat({w_aw.bad, w_aw.id}), .i_rd(i_wr_done), .o_rdat(w_done), .o_valid(),
        .o_used());

endmodule : qk7_hp_port
`default_nettype wire
