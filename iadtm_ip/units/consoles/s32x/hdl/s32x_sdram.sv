//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_sdram.sv
//  Module:      s32x_sdram
//  Description:
//      The 32X's 256 KB of SDRAM, kept in an external DDR behind one AXI3 master of 64
//      bits such as the Zynq's S_AXI_HP ports. It is a device on s32x_bus.
//
//      Time (Sega's 32X Hardware Manual, section 7): a read takes 12 SH-2 clocks, whether
//      it wants eight words or one, and a write 2 clocks a word. This module is never
//      faster. A read is slower when the DDR's first beat takes more than about 6 SH-2
//      clocks (260 ns).
//
//      Writes go into a buffer of four 64-bit entries; a write to the newest entry's
//      eight bytes joins it, unless that entry is already on its way. The SH-2 waits only
//      when the buffer is full. Entries leave in order, one at a time.
//
//      Reads pass the writes in the buffer, except that a read of a line with a write
//      still in the buffer waits until that write is in the DDR (its B response). Both
//      SH-2s come through here, so each sees the other's writes.
//
//      Byte order: the SDRAM's byte at offset n is the DDR's byte at BASE + n, so a memory
//      dump is in the SH-2's (big-endian) order.
//
//      Reset: i_rst_n is the DDR port's, not the console's. A console reset takes i_req
//      away; a read in progress then runs to its end unseen and the buffer empties, so no
//      beat of an old burst lands in the new state. The memory keeps its contents.
//
//      o_err (sticky until reset): a response other than OKAY, or no handshake for
//      TIMEOUT clocks. A read that timed out gives 0.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_sdram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [31:0] BASE    = 32'h0180_0000, // Byte 0 in the DDR (256 KB aligned)
    parameter int          TIMEOUT = 1 << 16    // Clocks without a handshake: an error
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock, also the AXI clock
    input  wire           i_ce,                 // SH-2 clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset (DDR port's)
    //------------------------------------------//---------------------------------------
    // s32x_bus                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Cycle request
    input  wire  [17:2]   i_adr,                // Longword address
    input  wire           i_we,                 // Write
    input  wire  [ 3:0]   i_be,                 // Byte enables, bit 3 = D31-D24
    input  wire  [31:0]   i_wdat,               // Write data
    input  wire           i_burst,              // Line fill
    output logic          o_ready,              // A longword read, or the write taken
    output logic [31:0]   o_rdat,               // Read data
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_err,                // AXI error or timeout (sticky)
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64 bits (ID 0, INCR,        // Descriptions
    // 8-byte beats)                            //
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic          o_arvalid,
    input  wire           i_arready,
    output logic [ 3:0]   o_arlen,
    input  wire  [63:0]   i_rdata,
    input  wire  [ 1:0]   i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic [ 7:0]   o_wstrb,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [ 1:0]   i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);

    //-----------------------------------------------------------------------------------
    // Local parameters and types
    //-----------------------------------------------------------------------------------
    // The SH-2 clocks of a cycle count from the one that sets the address to the one that
    // takes the last longword. s32x_bus adds two: it shows a longword on the enabled clock
    // after i_ready, and the SH-2 takes it on the next.
    localparam logic [3:0] T_LINE   = 4'd12 - 4'd5;     // Line fill: three more longwords
    localparam logic [3:0] T_SINGLE = 4'd12 - 4'd2;
    localparam logic [3:0] T_WRITE2 = 4'd4  - 4'd2;     // Both halves of a longword

    typedef enum logic [1:0] { S_IDLE, S_ADR, S_DATA, S_OUT } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    state_t       r_st;
    logic [ 3:0]  r_age;                        // SH-2 clocks of the cycle, up to 15
    logic [31:0]  r_line [4];                   // The line, or a pair of longwords
    logic [ 1:0]  r_beats;                      // Beats in (bit per beat)
    logic         r_beat;                       // The next beat
    logic         r_fill;                       // Reading a whole line
    logic [ 1:0]  r_word;                       // Longword to give next
    logic [ 1:0]  r_left;                       // Longwords after it
    logic         r_dead;                       // The request went away
    logic [31:0]  r_rtmo, r_wtmo;

    logic [17:3]  r_wadr [4];                   // Write buffer
    logic [63:0]  r_wdat [4];
    logic [ 7:0]  r_wbe  [4];
    logic [ 1:0]  r_head;                       // Oldest entry
    logic [ 2:0]  r_cnt;                        // Entries in use
    logic         r_send;                       // The oldest is on its way

    // Combinational signals
    logic [ 1:0]  c_new;                        // Newest entry
    logic [ 1:0]  c_free;                       // Where a new one goes
    logic         c_join;                       // The write joins the newest
    logic         c_put;                        // The write is taken
    logic         c_done;                       // The oldest is in the DDR
    logic         c_hit;                        // A write to this line waits
    logic         c_out;                        // A longword goes out
    logic         c_rtmo, c_wtmo;

    // Big-endian longword <-> four AXI byte lanes
    function automatic logic [31:0] swap(input logic [31:0] d);
        return {d[7:0], d[15:8], d[23:16], d[31:24]};
    endfunction

    //-----------------------------------------------------------------------------------
    // Age of the cycle
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : AGE
        if (!i_rst_n || !i_req)
            r_age <= 4'd0;
        else if (i_ce && (r_age != 4'd15))
            r_age <= r_age + 4'd1;
    end : AGE

    //-----------------------------------------------------------------------------------
    // Write buffer
    //-----------------------------------------------------------------------------------
    assign c_new  = r_head + r_cnt[1:0] - 2'd1;
    assign c_free = r_head + r_cnt[1:0];
    assign c_join = (r_cnt != 3'd0) && (r_wadr[c_new] == i_adr[17:3]) && !(r_send && (r_cnt == 3'd1));
    assign c_put  = i_req && i_we && (c_join || !r_cnt[2]) &&
                    (((i_be[3:2] == 2'b00) || (i_be[1:0] == 2'b00)) || (r_age >= T_WRITE2));
    assign c_done = r_send && !o_awvalid && !o_wvalid && (i_bvalid || c_wtmo);

    always_comb begin : HAZARD
        c_hit = 1'b0;
        for (int e = 0; e < 4; e++)
            if (({1'b0, 2'(e) - r_head} < r_cnt) && (r_wadr[e][17:4] == i_adr[17:4])) c_hit = 1'b1;
    end : HAZARD

    always_ff @(posedge i_clk) begin : WRITES
        logic [1:0] e;
        logic [7:0] be;
        e  = c_join ? c_new : c_free;
        be = i_adr[2] ? {i_be[0], i_be[1], i_be[2], i_be[3], 4'd0} : {4'd0, i_be[0], i_be[1], i_be[2], i_be[3]};
        if (!i_rst_n) begin
            r_head    <= 2'd0;
            r_cnt     <= 3'd0;
            r_send    <= 1'b0;
            o_awvalid <= 1'b0;
            o_wvalid  <= 1'b0;
            r_wtmo    <= 32'd0;
        end
        else begin
            if (c_put) begin
                r_wadr[e] <= i_adr[17:3];
                r_wbe[e]  <= c_join ? (r_wbe[e] | be) : be;
                for (int b = 0; b < 8; b++)
                    if (be[b]) r_wdat[e][8*b +: 8] <= i_wdat[8*(3 - (b % 4)) +: 8];
            end
            r_cnt <= r_cnt + {2'd0, c_put && !c_join} - {2'd0, c_done};
            if (i_awready || c_wtmo) o_awvalid <= 1'b0;
            if (i_wready || c_wtmo)  o_wvalid  <= 1'b0;
            if (!r_send && (r_cnt != 3'd0)) begin
                r_send    <= 1'b1;
                o_awvalid <= 1'b1;
                o_wvalid  <= 1'b1;
            end
            if (c_done) begin
                r_send <= 1'b0;
                r_head <= r_head + 2'd1;
            end
            r_wtmo <= (!r_send || c_done || c_wtmo) ? 32'd0 : r_wtmo + 32'd1;
        end
    end : WRITES

    assign o_awaddr = {BASE[31:18], r_wadr[r_head], 3'b000};
    assign o_wdata  = r_wdat[r_head];
    assign o_wstrb  = r_wbe[r_head];
    assign o_bready = r_send;
    assign c_wtmo   = (r_wtmo == TIMEOUT[31:0]);

    //-----------------------------------------------------------------------------------
    // Reads
    //-----------------------------------------------------------------------------------
    assign c_out  = (r_st == S_OUT || r_st == S_DATA) && !r_dead && i_req && r_beats[r_word[1]] &&
                    (r_age >= (r_fill ? T_LINE : T_SINGLE));
    assign c_rtmo = (r_rtmo == TIMEOUT[31:0]);

    always_ff @(posedge i_clk) begin : READS
        if (!i_rst_n) begin
            r_st      <= S_IDLE;
            o_arvalid <= 1'b0;
            r_beats   <= 2'b00;
            r_dead    <= 1'b0;
            r_rtmo    <= 32'd0;
        end
        else begin
            r_rtmo <= (r_st == S_IDLE || r_st == S_OUT || c_rtmo) ? 32'd0 : r_rtmo + 32'd1;
            if (!i_req) r_dead <= 1'b1;
            if (c_out) begin
                r_word <= r_word + 2'd1;
                r_left <= r_left - 2'd1;
            end
            case (r_st)
                S_IDLE: begin
                    r_beats <= 2'b00;
                    r_dead  <= 1'b0;
                    r_fill  <= i_burst;
                    r_beat  <= !i_burst && i_adr[3];
                    r_word  <= i_adr[3:2];
                    r_left  <= i_burst ? 2'd3 : 2'd0;
                    o_araddr <= {BASE[31:18], i_adr[17:4], !i_burst && i_adr[3], 3'b000};
                    o_arlen  <= {3'd0, i_burst};
                    if (i_req && !i_we && !c_hit) begin
                        o_arvalid <= 1'b1;
                        r_st      <= S_ADR;
                    end
                end
                S_ADR: if (i_arready) begin
                    o_arvalid <= 1'b0;
                    r_st      <= S_DATA;
                end
                S_DATA: if (i_rvalid) begin
                    r_line[{r_beat, 1'b0}] <= swap(i_rdata[31:0]);
                    r_line[{r_beat, 1'b1}] <= swap(i_rdata[63:32]);
                    r_beats[r_beat] <= 1'b1;
                    r_beat          <= !r_beat;
                    if (i_rlast) r_st <= S_OUT;
                end
                S_OUT: if (r_dead || !i_req || (c_out && (r_left == 2'd0)))
                    r_st <= S_IDLE;
            endcase
            if (c_rtmo) begin                   // Give the read up
                o_arvalid <= 1'b0;
                r_beats   <= 2'b11;
                for (int l = 0; l < 4; l++) r_line[l] <= 32'd0;
                r_st      <= S_OUT;
            end
        end
    end : READS

    assign o_rready = (r_st == S_DATA);

    //-----------------------------------------------------------------------------------
    // Outputs
    //-----------------------------------------------------------------------------------
    assign o_ready = c_put || c_out;
    assign o_rdat  = r_line[r_word];

    always_ff @(posedge i_clk) begin : ERRORS
        if (!i_rst_n)
            o_err <= 1'b0;
        else if (c_rtmo || c_wtmo || (o_rready && i_rvalid && (i_rresp != 2'b00)) ||
                 (o_bready && i_bvalid && (i_bresp != 2'b00)))
            o_err <= 1'b1;
    end : ERRORS

endmodule : s32x_sdram
`default_nettype wire
