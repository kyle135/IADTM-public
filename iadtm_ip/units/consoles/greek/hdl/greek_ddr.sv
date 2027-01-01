//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_ddr.sv
//  Module:      greek_ddr
//  Description:
//      The way to the DDR, for the SH-2 and the sprite, triangle and sample engines. All see its first 64 MB at
//      H'4000000; on the AXI port they are at DDR_BASE. The sprite engine alone sees 192 MB more behind them, to
//      H'13FFFFFF: pictures, which nobody else has to read. DDR_BASE is a multiple of 256 MB.
//
//      The engine has one read port and no IDs, so its bursts have to come back in the order it
//      asked. Those from H'4000000 to H'13FFFFFF go to the DDR, all others to greek_ram; one for the
//      other side waits until all on their way are back. The engine reads its list, then its
//      textures, so that is rare.
//
//      The sample engine reads one beat at a time, from the DDR only: an address outside sets o_error.
//      It asks for 32 beats in 2048 clocks at most, and goes first.
//
//      The triangle engine reads rows of eight beats for its textures, from the DDR only, as the sample
//      engine. It goes after the sprite engine, whose lines have half as long at 320 x 240, and before the SH-2.
//
//      The SH-2 reads a line of its cache at a time, a burst of two beats, or one word, and writes one word, a burst of one beat. The sprite engine's reads have
//      ID 0, the SH-2's 1, the sample engine's 2 and the triangle engine's 3: those with different IDs may come back in any order.
//      Each of the two large readers has at most eight on their way, so the SH-2 gets its turn. A write is done when its answer is
//      there, so what the SH-2 has written the engine reads.
//
//      The AXI port has registers both ways, but for o_rready and the ready signals that come in.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module greek_ddr
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [31:0] DDR_BASE = 32'h1000_0000 // Where the 256 MB are on the AXI port: bits 27:0 are 0
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // SH-2                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_ena,               // Pulse: a word or a line; the rest stays until o_done
    input  wire            i_line,              // Read the 16 bytes around i_adr
    input  wire            i_we,
    input  wire  [25:2]    i_adr,
    input  wire  [3:0]     i_be,                // Bit 3: bits 31:24
    input  wire  [31:0]    i_wdat,
    output logic           o_done,              // Pulse: it is done
    output logic [127:0]   o_line,              // with o_done, until the next read: the line, word 0 lowest; or the 8 bytes around the word, at 127:64
    output logic           o_error,             // Stays 1: an error from the DDR, or a sound or texture outside it
    //------------------------------------------//---------------------------------------
    // Sprite engine, AXI read                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]    i_se_araddr,
    input  wire  [3:0]     i_se_arlen,
    input  wire            i_se_arvalid,
    output logic           o_se_arready,
    output logic [63:0]    o_se_rdata,
    output logic [1:0]     o_se_rresp,
    output logic           o_se_rlast,
    output logic           o_se_rvalid,
    input  wire            i_se_rready,
    //------------------------------------------//---------------------------------------
    // Sample engine, AXI read, single beats    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]    i_sm_araddr,
    input  wire            i_sm_arvalid,
    output logic           o_sm_arready,
    output logic [63:0]    o_sm_rdata,
    output logic [1:0]     o_sm_rresp,
    output logic           o_sm_rvalid,         // It takes them at once
    //------------------------------------------//---------------------------------------
    // Triangle engine, AXI read, 8 beats       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]    i_te_araddr,
    input  wire            i_te_arvalid,
    output logic           o_te_arready,
    output logic [63:0]    o_te_rdata,
    output logic [1:0]     o_te_rresp,
    output logic           o_te_rlast,
    output logic           o_te_rvalid,         // It takes them at once
    //------------------------------------------//---------------------------------------
    // greek_ram, AXI read                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_ram_arvalid,       // Its address and length are the engine's own
    input  wire            i_ram_arready,
    input  wire  [63:0]    i_ram_rdata,
    input  wire  [1:0]     i_ram_rresp,
    input  wire            i_ram_rlast,
    input  wire            i_ram_rvalid,
    output logic           o_ram_rready,
    //------------------------------------------//---------------------------------------
    // DDR, AXI3, 64 bits, INCR                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]    o_araddr,
    output logic [1:0]     o_arid,              // 0: the sprite engine's, 1: the SH-2's, 2: the sample engine's, 3: the triangle engine's
    output logic [3:0]     o_arlen,
    output logic           o_arvalid,
    input  wire            i_arready,
    input  wire  [63:0]    i_rdata,
    input  wire  [1:0]     i_rid,
    input  wire  [1:0]     i_rresp,
    input  wire            i_rlast,
    input  wire            i_rvalid,
    output logic           o_rready,
    output logic [31:0]    o_awaddr,            // One beat a burst, WLAST always 1
    output logic           o_awvalid,
    input  wire            i_awready,
    output logic [63:0]    o_wdata,
    output logic [7:0]     o_wstrb,
    output logic           o_wvalid,
    input  wire            i_wready,
    input  wire  [1:0]     i_bresp,
    input  wire            i_bvalid,
    output logic           o_bready
);
    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic            r_ddr;                     // The engine's bursts that are out went to the DDR
    logic [3:0]      r_out;                     // How many
    logic            r_ask;                     // A read of the SH-2 waits for the address channel
    logic            r_vld;                     // A beat from the DDR is in the registers
    logic [1:0]      r_id;
    logic            r_last;
    logic [1:0]      r_resp;
    logic [63:0]     r_dat;
    wire             w_ddr   = ((i_se_araddr[31:28] == 4'h0) && (i_se_araddr[27:26] != 2'd0)) || (i_se_araddr[31:26] == 6'h04);
    wire             w_free  = !o_arvalid || i_arready;
    wire             w_turn  = !r_out[3] && ((r_out == 4'd0) || (r_ddr == w_ddr));
    wire             w_took  = i_se_arvalid && o_se_arready;
    wire             w_back  = o_se_rvalid && i_se_rready && o_se_rlast;
    wire             w_taken = r_vld && ((r_id != 2'd0) || i_se_rready);
    wire             w_unused = &{1'b0, i_se_araddr[2:0], i_sm_araddr[2:0], i_te_araddr[2:0]};
    wire             w_se_asks = w_took && w_ddr;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_se_arready  = w_turn && (w_ddr ? (w_free && !i_sm_arvalid) : i_ram_arready);
    assign o_sm_arready  = w_free;
    assign o_sm_rvalid   = r_vld && (r_id == 2'd2);
    assign o_sm_rdata    = r_dat;
    assign o_sm_rresp    = r_resp;
    assign o_te_arready  = w_free && !i_sm_arvalid && !w_se_asks;
    assign o_te_rvalid   = r_vld && (r_id == 2'd3);
    assign o_te_rdata    = r_dat;
    assign o_te_rresp    = r_resp;
    assign o_te_rlast    = r_last;
    assign o_ram_arvalid = i_se_arvalid && w_turn && !w_ddr;
    assign o_ram_rready  = i_se_rready;
    assign o_se_rvalid   = r_ddr ? (r_vld && (r_id == 2'd0)) : i_ram_rvalid;
    assign o_se_rdata    = r_ddr ? r_dat  : i_ram_rdata;
    assign o_se_rresp    = r_ddr ? r_resp : i_ram_rresp;
    assign o_se_rlast    = r_ddr ? r_last : i_ram_rlast;
    assign o_rready      = !r_vld || w_taken;
    assign o_bready      = 1'b1;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : READ
        if (!i_rst_n) begin
            r_ddr     <= 1'b0;
            r_out     <= 4'd0;
            r_ask     <= 1'b0;
            r_vld     <= 1'b0;
            o_arvalid <= 1'b0;
        end
        else begin
            if (w_took) r_ddr <= w_ddr;
            r_out <= r_out + 4'(w_took) - 4'(w_back);
            if (i_ena && !i_we) r_ask <= 1'b1;
            else if (w_free && !i_sm_arvalid && !w_se_asks && !i_te_arvalid) r_ask <= 1'b0;
            if (w_free) o_arvalid <= i_sm_arvalid || w_se_asks || i_te_arvalid || r_ask;
            if (o_rready) r_vld <= i_rvalid;
        end
        if (w_free) begin
            if (i_sm_arvalid) begin
                o_araddr <= {DDR_BASE[31:26], i_sm_araddr[25:3], 3'd0};
                o_arlen  <= 4'd0;
                o_arid   <= 2'd2;
            end
            else if (w_se_asks) begin
                o_araddr <= {DDR_BASE[31:28], i_se_araddr[27:26] - 2'd1, i_se_araddr[25:3], 3'd0};
                o_arlen  <= i_se_arlen;
                o_arid   <= 2'd0;
            end
            else if (i_te_arvalid) begin
                o_araddr <= {DDR_BASE[31:26], i_te_araddr[25:3], 3'd0};
                o_arlen  <= 4'd7;
                o_arid   <= 2'd3;
            end
            else begin
                o_araddr <= {DDR_BASE[31:26], i_adr[25:4], i_adr[3] && !i_line, 3'd0};
                o_arlen  <= {3'd0, i_line};
                o_arid   <= 2'd1;
            end
        end
        if (o_rready) begin
            r_dat  <= i_rdata;
            r_id   <= i_rid;
            r_last <= i_rlast;
            r_resp <= i_rresp;
        end
    end : READ

    always_ff @(posedge i_clk) begin : WRITE
        if (!i_rst_n) begin
            o_awvalid <= 1'b0;
            o_wvalid  <= 1'b0;
        end
        else begin
            if (i_ena && i_we)  o_awvalid <= 1'b1;
            else if (i_awready) o_awvalid <= 1'b0;
            if (i_ena && i_we)  o_wvalid  <= 1'b1;
            else if (i_wready)  o_wvalid  <= 1'b0;
        end
        if (i_ena) begin
            o_awaddr <= {DDR_BASE[31:26], i_adr[25:3], 3'd0};
            o_wdata  <= {2{i_wdat}};
            o_wstrb  <= i_adr[2] ? {i_be, 4'd0} : {4'd0, i_be};
        end
    end : WRITE

    always_ff @(posedge i_clk) begin : ANSWER
        if (!i_rst_n) begin
            o_done  <= 1'b0;
            o_error <= 1'b0;
        end
        else begin
            o_done <= (r_vld && (r_id == 2'd1) && r_last) || i_bvalid;
            if ((r_vld && (r_resp != 2'b00)) || (i_bvalid && (i_bresp != 2'b00)) ||
                (i_sm_arvalid && (i_sm_araddr[31:26] != 6'h01)) || (i_te_arvalid && (i_te_araddr[31:26] != 6'h01))) o_error <= 1'b1;
        end
        if (r_vld && (r_id == 2'd1)) o_line <= {r_dat, o_line[127:64]};
    end : ANSWER

endmodule : greek_ddr
`default_nettype wire
