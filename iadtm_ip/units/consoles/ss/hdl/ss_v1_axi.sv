//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_v1_axi.sv
//  Module:      ss_v1_axi
//  Description:
//      VDP1's memory port onto an AXI3 master of 64 bits such as the Zynq's S_AXI_HP1
//      (Saturn Gate 6 step 2, doc/SS_GATE6.md). VDP1's 1 MB (VRAM, then both framebuffers)
//      is at BASE, each byte at its own address.
//
//      The port: a command is taken on the clock where i_req and o_gnt are both high.
//        read    i_len + 1 beats from i_adr, back in order on o_rvalid, the last with
//                o_rlast. They cannot be held off.
//        write   i_len + 1 beats, all of the same i_wdat and i_wstrb. Posted: no answer.
//      i_wdat[63:56] and i_wstrb[7] are the byte at the lowest address, as o_rdat[63:56].
//      A command stays inside a 128-byte block, so inside AXI's 4 KB.
//
//      Order: AXI keeps none between reads and writes, so a read waits here until every
//      write taken before it to any of the same 8-byte words has been answered. As a
//      command stays in its 128-byte block, that is the same block with word ranges that
//      meet. Writes never wait for reads: a client that writes what it has asked to read
//      waits for the data first.
//
//      o_err is sticky until reset: an answer other than OKAY, or TIMEOUT clocks with
//      something outstanding and no answer (the DDR is not up).
//  Date:        2026-12-20 (step 5: a read waits only for writes to its own words)
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_v1_axi
#(  parameter logic [31:0] BASE    = 32'h0250_0000,
    parameter int          TIMEOUT = 1 << 16
)
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock, also the AXI clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    output logic          o_err,                // AXI error or timeout (sticky)
    //------------------------------------------//---------------------------------------
    // VDP1's memory port                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Command
    input  wire           i_we,                 // Write
    input  wire  [19:3]   i_adr,                // Byte address of the first beat
    input  wire  [3:0]    i_len,                // Beats - 1
    input  wire  [63:0]   i_wdat,               // Write data, of every beat
    input  wire  [7:0]    i_wstrb,              // Byte strobes, of every beat
    output logic          o_gnt,                // Command taken
    output logic          o_rvalid,             // Read beat
    output logic          o_rlast,              // Last beat of its read
    output logic [63:0]   o_rdat,               // Read data
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64 bits                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic [5:0]    o_arid,
    output logic [3:0]    o_arlen,
    output logic [1:0]    o_arsize,
    output logic [1:0]    o_arburst,
    output logic          o_arvalid,
    input  wire           i_arready,
    input  wire  [63:0]   i_rdata,
    input  wire  [5:0]    i_rid,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic [5:0]    o_awid,
    output logic [3:0]    o_awlen,
    output logic [1:0]    o_awsize,
    output logic [1:0]    o_awburst,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic [5:0]    o_wid,
    output logic [7:0]    o_wstrb,
    output logic          o_wlast,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [5:0]    i_bid,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);
    // D63-D56 is the lowest address here, lane 0 in AXI
    function automatic logic [63:0] f_swap(input logic [63:0] d);
        for (int k = 0; k < 8; k++) f_swap[8*k +: 8] = d[8*(7-k) +: 8];
    endfunction
    function automatic logic [7:0] f_rev(input logic [7:0] s);
        for (int k = 0; k < 8; k++) f_rev[k] = s[7-k];
    endfunction

    assign o_arid    = '0;
    assign o_arsize  = 2'b11;
    assign o_arburst = 2'b01;
    assign o_rready  = 1'b1;
    assign o_awid    = '0;
    assign o_awsize  = 2'b11;
    assign o_awburst = 2'b01;
    assign o_wid     = '0;
    assign o_bready  = 1'b1;

    //-----------------------------------------------------------------------------------
    // Writes not yet answered: how many for each half, and which half each was for
    //-----------------------------------------------------------------------------------
    logic [15:0][19:7] r_wblk;                  // [0] the oldest: its block,
    logic [15:0][3:0]  r_wlo, r_whi;            // and its first and last word there
    logic [4:0]  r_nw;                          // writes outstanding
    logic [3:0]  r_beats;                       // W beats after this one
    logic [2:0]  r_nr;                          // reads outstanding (4 at most)

    wire w_ar_free = !o_arvalid || i_arready;
    wire w_wr_free = (!o_awvalid || i_awready) &&
                     (!o_wvalid || (i_wready && r_beats == 4'd0)) && r_nw != 5'd16;
    logic        w_clash;                       // a write outstanding to the words read
    wire  [4:0]  w_rhi = {1'b0, i_adr[6:3]} + {1'b0, i_len};
    always_comb begin
        w_clash = 1'b0;
        for (int k = 0; k < 16; k++)
            if (5'(k) < r_nw && r_wblk[k] == i_adr[19:7] &&
                r_wlo[k] <= w_rhi[3:0] && i_adr[6:3] <= r_whi[k]) w_clash = 1'b1;
    end
    assign o_gnt   = i_req && (i_we ? w_wr_free : (w_ar_free && !w_clash && !r_nr[2]));

    wire w_push = o_gnt && i_we;
    wire w_pop  = i_bvalid && r_nw != 5'd0;
    wire w_rpush = o_gnt && !i_we;
    wire w_rpop  = i_rvalid && i_rlast && r_nr != 3'd0;

    logic [15:0][19:7] w_wblk;
    logic [15:0][3:0]  w_wlo, w_whi;
    logic [4:0]  w_at;
    always_comb begin
        w_wblk = w_pop ? {13'd0, r_wblk[15:1]} : r_wblk;
        w_wlo  = w_pop ? {4'd0, r_wlo[15:1]} : r_wlo;
        w_whi  = w_pop ? {4'd0, r_whi[15:1]} : r_whi;
        w_at   = r_nw - {4'd0, w_pop};
        if (w_push) begin
            w_wblk[w_at[3:0]] = i_adr[19:7];
            w_wlo[w_at[3:0]]  = i_adr[6:3];
            w_whi[w_at[3:0]]  = i_adr[6:3] + i_len;
        end
    end

    logic [31:0] r_tmo;
    assign o_wlast = (r_beats == 4'd0);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_arvalid <= 1'b0; o_araddr <= '0; o_arlen <= '0;
            o_awvalid <= 1'b0; o_awaddr <= '0; o_awlen <= '0;
            o_wvalid <= 1'b0; o_wdata <= '0; o_wstrb <= '0; r_beats <= '0;
            r_wblk <= '0; r_wlo <= '0; r_whi <= '0; r_nw <= '0; r_nr <= '0;
            r_tmo <= '0; o_err <= 1'b0;
            o_rvalid <= 1'b0; o_rlast <= 1'b0; o_rdat <= '0;
        end else begin
            if (i_arready) o_arvalid <= 1'b0;
            if (i_awready) o_awvalid <= 1'b0;
            if (o_wvalid && i_wready) begin
                if (o_wlast) o_wvalid <= 1'b0;
                else         r_beats  <= r_beats - 4'd1;
            end
            if (w_rpush) begin
                o_arvalid <= 1'b1;
                o_araddr  <= BASE + {12'd0, i_adr, 3'b000};
                o_arlen   <= i_len;
            end
            if (w_push) begin
                o_awvalid <= 1'b1;
                o_awaddr  <= BASE + {12'd0, i_adr, 3'b000};
                o_awlen   <= i_len;
                o_wvalid  <= 1'b1;
                o_wdata   <= f_swap(i_wdat);
                o_wstrb   <= f_rev(i_wstrb);
                r_beats   <= i_len;
            end
            r_wblk <= w_wblk;
            r_wlo  <= w_wlo;
            r_whi  <= w_whi;
            r_nw   <= r_nw + {4'd0, w_push} - {4'd0, w_pop};
            r_nr   <= r_nr + {2'd0, w_rpush} - {2'd0, w_rpop};

            o_rvalid <= i_rvalid;
            o_rlast  <= i_rlast;
            o_rdat   <= f_swap(i_rdata);

            r_tmo <= (i_rvalid || i_bvalid || (r_nw == '0 && r_nr == '0)) ? '0 : r_tmo + 32'd1;
            if ((i_rvalid && i_rresp != 2'b00) || (i_bvalid && i_bresp != 2'b00) ||
                r_tmo == TIMEOUT[31:0]) o_err <= 1'b1;
        end
    end

    wire unused = &{1'b0, i_rid, i_bid, w_at[4], w_rhi[4]};
endmodule
`default_nettype wire
